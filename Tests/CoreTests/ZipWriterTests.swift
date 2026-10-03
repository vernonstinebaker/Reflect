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
