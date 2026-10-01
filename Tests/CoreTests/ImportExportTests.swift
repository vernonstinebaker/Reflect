import Testing
import Foundation
@testable import Reflect

@Suite("ImportExportBackup")
@MainActor
struct ImportExportTests {
    private func makeGraph() throws -> (GraphStore, URL) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("reflect-io-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return (try GraphStore(folder: dir), dir)
    }

    @Test("JSON export round-trips through import with ids preserved")
    func jsonRoundtrip() throws {
        let (store, dir) = try makeGraph()
        let note = try store.createNote(title: "Round Trip", body: "bodies survive")
        try store.save(path: note.path, source: note.source + "\nextra\n")

        let data = try ExportService.exportJSON(store: store)
        let fresh = try makeGraph().0
        let report = try ImportService.importJSON(data, into: fresh)
        #expect(report.imported == 1)

        let imported = try #require(fresh.notes.first)
        #expect(imported.id == note.id)
        #expect(imported.title == "Round Trip")
        #expect(imported.source.contains("extra"))
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("importing a markdown folder preserves ids and generates missing ones")
    func importFolder() throws {
        let (store, dir) = try makeGraph()
        let incoming = FileManager.default.temporaryDirectory
            .appendingPathComponent("reflect-incoming-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: incoming, withIntermediateDirectories: true)
        try "---\nid: existingid000000000000000001\n---\n\n# With ID\n".write(
            to: incoming.appendingPathComponent("with-id.md"), atomically: true, encoding: .utf8)
        try "# Needs ID\n\nbody here\n".write(
            to: incoming.appendingPathComponent("needs-id.md"), atomically: true, encoding: .utf8)

        let report = try ImportService.importFolder(at: incoming, into: store)
        #expect(report.imported == 2)

        let withID = try #require(store.note(id: "existingid000000000000000001"))
        #expect(withID.title == "With ID")
        let needsID = try #require(store.resolve(title: "Needs ID"))
        #expect(needsID.id != "existingid000000000000000001")
        #expect(needsID.managed)

        let second = try ImportService.importFolder(at: incoming, into: store)
        #expect(second.imported == 0)
        try? FileManager.default.removeItem(at: dir)
        try? FileManager.default.removeItem(at: incoming)
    }

    @Test("zip export and import round-trip through ditto")
    func zipRoundtrip() throws {
        let (store, dir) = try makeGraph()
        try store.createNote(title: "Zipped", body: "inside the archive")

        let zipURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("reflect-export-\(UUID().uuidString).zip")
        try ExportService.exportZip(store: store, to: zipURL)
        #expect(FileManager.default.fileExists(atPath: zipURL.path))

        let (fresh, freshDir) = try makeGraph()
        let report = try ImportService.importZip(at: zipURL, into: fresh)
        #expect(report.imported >= 1)
        #expect(fresh.resolve(title: "Zipped") != nil)

        try? FileManager.default.removeItem(at: dir)
        try? FileManager.default.removeItem(at: freshDir)
        try? FileManager.default.removeItem(at: zipURL)
    }

    @Test("backup snapshot lands under .reflect-backups")
    func backup() throws {
        let (store, dir) = try makeGraph()
        try store.createNote(title: "Backed Up", body: "safe copy")

        let snapshot = try BackupService.backup(store: store)
        #expect(snapshot.path.contains(".reflect-backups"))
        #expect(FileManager.default.fileExists(
            atPath: snapshot.appendingPathComponent("notes/backed-up.md").path))
        try? FileManager.default.removeItem(at: dir)
    }
}
