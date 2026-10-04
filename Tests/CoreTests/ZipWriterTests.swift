import Foundation
import Testing
@testable import Reflect

@Suite("ZipWriter")
struct ZipWriterTests {
    private func littleEndian(_ bytes: [UInt8]) -> UInt32 {
        UInt32(bytes[0]) | UInt32(bytes[1]) << 8 | UInt32(bytes[2]) << 16 | UInt32(bytes[3]) << 24
    }

    @Test("writes a structurally valid ZIP with stored entries")
    func structure() throws {
        let destination = FileManager.default.temporaryDirectory
            .appendingPathComponent("reflect-zip-\(UUID().uuidString).zip")
        let files: [(path: String, data: Data)] = [
            ("ReflectGraph/notes/a.md", Data("# A\n\nalpha body\n".utf8)),
            ("ReflectGraph/daily/2026-10-03.md", Data("daily text".utf8)),
        ]
        try ZipWriter.write(containing: files, to: destination)
        let zip = try Data(contentsOf: destination)

        // EOCD: last 22 bytes — signature, then entry count at offset 10.
        let eocd = zip.suffix(22)
        #expect(littleEndian(Array(eocd.prefix(4))) == 0x0605_4b50)
        let entryCount = Int(zip[zip.count - 22 + 10]) | (Int(zip[zip.count - 22 + 11]) << 8)
        #expect(entryCount == 2)

        // Each local header starts with the local-file signature and its
        // stored size equals the source size.
        var cursor = 0
        for file in files {
            #expect(littleEndian(Array(zip[cursor..<cursor + 4])) == 0x0403_4b50)
            let nameLength = Int(zip[cursor + 26]) | (Int(zip[cursor + 27]) << 8)
            let size = Int(zip[cursor + 22]) | (Int(zip[cursor + 23]) << 8)
                | (Int(zip[cursor + 24]) << 16) | (Int(zip[cursor + 25]) << 24)
            let name = String(data: zip[(cursor + 30)..<(cursor + 30 + nameLength)], encoding: .utf8)
            #expect(name == file.path)
            #expect(size == file.data.count)
            cursor += 30 + nameLength + size
        }
        try? FileManager.default.removeItem(at: destination)
    }

    @Test("exportZip round-trips through ditto extraction")
    @MainActor
    func exportRoundTrip() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("reflect-ziprt-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let store = try GraphStore(folder: dir)
        _ = try store.createNote(title: "Round Trip", body: "zip me\n")

        let destination = dir.appendingPathComponent("export.zip")
        try ExportService.exportZip(store: store, to: destination)

        let staging = dir.appendingPathComponent("staging")
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = ["-x", "-k", destination.path, staging.path]
        try process.run()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)

        let note = staging.appendingPathComponent("ReflectGraph/notes/round-trip.md")
        let text = try String(contentsOf: note, encoding: .utf8)
        #expect(text.contains("zip me"))
        try? FileManager.default.removeItem(at: dir)
    }
}

@Suite("ZipReader")
struct ZipReaderTests {
    private func makeStaging() throws -> URL {
        let staging = FileManager.default.temporaryDirectory
            .appendingPathComponent("zipread-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        return staging
    }

    @Test("extracts a stored archive written by ZipWriter")
    func storedArchive() throws {
        let zip = FileManager.default.temporaryDirectory
            .appendingPathComponent("stored-\(UUID().uuidString).zip")
        try ZipWriter.write(containing: [
            ("ReflectGraph/notes/a.md", Data("# A\n".utf8)),
            ("ReflectGraph/daily/2026-10-04.md", Data("daily".utf8)),
        ], to: zip)
        let staging = try makeStaging()
        let count = try ZipReader.extract(archive: zip, into: staging)
        #expect(count == 2)
        #expect(try String(contentsOf: staging.appendingPathComponent("ReflectGraph/notes/a.md"),
                           encoding: .utf8) == "# A\n")
        try? FileManager.default.removeItem(at: zip)
        try? FileManager.default.removeItem(at: staging)
    }

    @Test("extracts a deflate archive produced by ditto")
    func deflateArchive() throws {
        let source = try makeStaging()
        try FileManager.default.createDirectory(
            at: source.appendingPathComponent("Graph/notes"), withIntermediateDirectories: true)
        let body = String(repeating: "compressible text line\n", count: 40)
        try body.write(to: source.appendingPathComponent("Graph/notes/big.md"),
                       atomically: true, encoding: .utf8)
        let zip = FileManager.default.temporaryDirectory
            .appendingPathComponent("deflate-\(UUID().uuidString).zip")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = ["-c", "-k", source.appendingPathComponent("Graph").path, zip.path]
        try process.run()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)

        // ditto places the folder's CONTENTS at the archive root; AppleDouble
        // metadata entries are skipped.
        let staging = try makeStaging()
        let count = try ZipReader.extract(archive: zip, into: staging)
        #expect(count == 1)
        let extracted = try String(contentsOf: staging.appendingPathComponent("notes/big.md"),
                                   encoding: .utf8)
        #expect(extracted == body)
        try? FileManager.default.removeItem(at: zip)
        try? FileManager.default.removeItem(at: staging)
        try? FileManager.default.removeItem(at: source)
    }

    @Test("rejects path-traversal entry names")
    func traversalRejected() throws {
        let zip = FileManager.default.temporaryDirectory
            .appendingPathComponent("evil-\(UUID().uuidString).zip")
        try ZipWriter.write(containing: [
            ("../evil.txt", Data("pwned".utf8)),
            ("ok.md", Data("fine".utf8)),
        ], to: zip)
        let staging = try makeStaging()
        #expect(throws: (any Error).self) {
            _ = try ZipReader.extract(archive: zip, into: staging)
        }
        #expect(!FileManager.default.fileExists(
            atPath: staging.deletingLastPathComponent().appendingPathComponent("evil.txt").path))
        try? FileManager.default.removeItem(at: zip)
        try? FileManager.default.removeItem(at: staging)
    }

    @Test("importZip round-trips a whole graph without ditto")
    @MainActor
    func importRoundTrip() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("zipimp-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let source = try GraphStore(folder: dir)
        _ = try source.createNote(title: "Restore Me", body: "precious content\n")

        let zip = dir.appendingPathComponent("backup.zip")
        try ExportService.exportZip(store: source, to: zip)

        let destDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("zipimp2-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: destDir, withIntermediateDirectories: true)
        let dest = try GraphStore(folder: destDir)
        let report = try ImportService.importZip(at: zip, into: dest)
        #expect(report.imported == 1)
        #expect(dest.resolve(title: "Restore Me") != nil)
        try? FileManager.default.removeItem(at: dir)
        try? FileManager.default.removeItem(at: destDir)
    }
}
