import Foundation
import Compression

/// Pure-Swift ZIP archive reader (the counterpart to ZipWriter) so backup
/// import works on iOS. Handles STORED (method 0) and DEFLATE (method 8)
/// entries — i.e. both our own exports and archives from ditto/Finder —
/// and rejects path-traversal entry names.
public enum ZipReader {
    public enum ZipError: Error, Equatable {
        case notAZip
        case unsupportedMethod(UInt16)
        case pathTraversal(String)
        case corrupt(String)
    }

    /// Extracts every file entry into `destination` (creating intermediate
    /// directories). Directories and metadata entries are skipped. Returns
    /// the number of files written.
    @discardableResult
    public static func extract(archive: URL, into destination: URL) throws -> Int {
        let data = try Data(contentsOf: archive)
        let entries = try centralDirectoryEntries(of: data)
        let fm = FileManager.default
        var written = 0
        for entry in entries {
            let name = entry.name
            let parts = name.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
            guard !parts.isEmpty else { continue } // bare directory or root
            guard !parts.contains("..") else {
                throw ZipError.pathTraversal(name)
            }
            // macOS resource-fork junk ("._name", "__MACOSX/…") is not data.
            guard !parts.contains(where: { $0.hasPrefix("._") || $0.hasPrefix("__MACOSX") }) else {
                continue
            }
            let fileURL = destination.appendingPathComponent(parts.joined(separator: "/"))
            try fm.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true)
            let payload = try entryData(for: entry, in: data)
            switch entry.method {
            case 0:
                try CoordinatedFile.write(fileURL, data: payload)
            case 8:
                let inflated = try inflate(payload, expectedSize: entry.uncompressedSize)
                try CoordinatedFile.write(fileURL, data: inflated)
            default:
                throw ZipError.unsupportedMethod(entry.method)
            }
            written += 1
        }
        return written
    }

    // MARK: - Central directory

    struct Entry {
        let name: String
        let method: UInt16
        let compressedSize: Int
        let uncompressedSize: Int
        let localHeaderOffset: Int
    }

    private static func centralDirectoryEntries(of data: Data) throws -> [Entry] {
        // Locate the End Of Central Directory record (scan backwards; the
        // comment may be up to 64KB).
        guard data.count >= 22 else { throw ZipError.notAZip }
        var eocdOffset = -1
        let scanFloor = max(0, data.count - 22 - 65_536)
        var cursor = data.count - 22
        while cursor >= scanFloor {
            if readU32(data, cursor) == 0x0605_4b50 {
                eocdOffset = cursor
                break
            }
            cursor -= 1
        }
        guard eocdOffset >= 0 else { throw ZipError.notAZip }
        let entryCount = Int(readU16(data, eocdOffset + 10))
        var offset = Int(readU32(data, eocdOffset + 16))

        var entries: [Entry] = []
        for _ in 0..<entryCount {
            guard readU32(data, offset) == 0x0201_4b50 else {
                throw ZipError.corrupt("central directory signature")
            }
            let method = readU16(data, offset + 10)
            let compressedSize = Int(readU32(data, offset + 20))
            let uncompressedSize = Int(readU32(data, offset + 24))
            let nameLength = Int(readU16(data, offset + 28))
            let extraLength = Int(readU16(data, offset + 30))
            let commentLength = Int(readU16(data, offset + 32))
            let localOffset = Int(readU32(data, offset + 42))
            let nameData = data.subdata(in: (offset + 46)..<(offset + 46 + nameLength))
            let name = String(data: nameData, encoding: .utf8) ?? ""
            if !name.hasSuffix("/") { // skip directory entries
                entries.append(Entry(
                    name: name,
                    method: method,
                    compressedSize: compressedSize,
                    uncompressedSize: uncompressedSize,
                    localHeaderOffset: localOffset))
            }
            offset += 46 + nameLength + extraLength + commentLength
        }
        return entries
    }

    private static func entryData(for entry: Entry, in data: Data) throws -> Data {
        let header = entry.localHeaderOffset
        guard readU32(data, header) == 0x0403_4b50 else {
            throw ZipError.corrupt("local header signature for \(entry.name)")
        }
        let nameLength = Int(readU16(data, header + 26))
        let extraLength = Int(readU16(data, header + 28))
        let start = header + 30 + nameLength + extraLength
        let end = start + entry.compressedSize
        guard end <= data.count else {
            throw ZipError.corrupt("payload bounds for \(entry.name)")
        }
        return data.subdata(in: start..<end)
    }

    // MARK: - Primitives

    private static func readU16(_ data: Data, _ offset: Int) -> UInt16 {
        UInt16(data[offset]) | UInt16(data[offset + 1]) << 8
    }

    private static func readU32(_ data: Data, _ offset: Int) -> UInt32 {
        UInt32(data[offset])
            | UInt32(data[offset + 1]) << 8
            | UInt32(data[offset + 2]) << 16
            | UInt32(data[offset + 3]) << 24
    }

    /// Raw DEFLATE decompression (ZIP method 8 == Compression's ZLIB).
    private static func inflate(_ payload: Data, expectedSize: Int) throws -> Data {
        guard expectedSize > 0 else { return Data() }
        var destination = Data(count: expectedSize)
        let decoded = destination.withUnsafeMutableBytes { destBuffer in
            payload.withUnsafeBytes { srcBuffer in
                compression_decode_buffer(
                    destBuffer.bindMemory(to: UInt8.self).baseAddress!, expectedSize,
                    srcBuffer.bindMemory(to: UInt8.self).baseAddress!, payload.count,
                    nil, COMPRESSION_ZLIB)
            }
        }
        guard decoded == expectedSize else {
            throw ZipError.corrupt("deflate produced \(decoded) of \(expectedSize) bytes")
        }
        return destination
    }
}
