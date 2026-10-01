import Testing
import Foundation
@testable import Reflect

@Suite("LegacyJSONImporter")
@MainActor
struct LegacyJSONImporterTests {
    private struct LegacyNote: Codable {
        let id: String
        let title: String
        let content: String
        let createdAt: Date
        let modifiedAt: Date
    }

    private func writeLegacyNote(_ dir: URL, _ note: LegacyNote) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(note)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        _ = decoder
        try data.write(to: dir.appendingPathComponent("\(note.id).json"), options: .atomic)
    }

    private func makeLegacyDir() -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("reflect-legacy-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test("imports regular notes to notes/<slug>.md with fresh ids")
    func importRegular() throws {
        let legacyDir = makeLegacyDir()
        let graphDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("reflect-graph-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: graphDir, withIntermediateDirectories: true)
        let now = Date()
        try writeLegacyNote(legacyDir, LegacyNote(
            id: "AAAA1111-2222-3333-4444-555566667777",
            title: "Project Ideas",
            content: "# Project Ideas\n\nSomething\n",
            createdAt: now, modifiedAt: now))

        let report = try LegacyJSONImporter.importStore(at: legacyDir, into: graphDir)
        #expect(report.imported == 1)
        let file = graphDir.appendingPathComponent("notes/project-ideas.md")
        let source = try String(contentsOf: file, encoding: .utf8)
        #expect(source.contains("id:"))
        #expect(source.contains("# Project Ideas"))
        #expect(source.contains("Something"))

        try FileManager.default.removeItem(at: legacyDir)
        try FileManager.default.removeItem(at: graphDir)
    }

    @Test("date-titled notes become daily notes")
    func importDaily() throws {
        let legacyDir = makeLegacyDir()
        let graphDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("reflect-graph-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: graphDir, withIntermediateDirectories: true)
        let now = Date()
        try writeLegacyNote(legacyDir, LegacyNote(
            id: "B2223333-4444-5555-6666-777788889999",
            title: "2026-06-12",
            content: "Daily thoughts\n",
            createdAt: now, modifiedAt: now))

        _ = try LegacyJSONImporter.importStore(at: legacyDir, into: graphDir)
        let daily = graphDir.appendingPathComponent("daily/2026-06-12.md")
        let source = try String(contentsOf: daily, encoding: .utf8)
        #expect(source.contains("Daily thoughts"))
        #expect(!source.contains("# 2026-06-12"))

        try FileManager.default.removeItem(at: legacyDir)
        try FileManager.default.removeItem(at: graphDir)
    }

    @Test("second run is idempotent")
    func idempotent() throws {
        let legacyDir = makeLegacyDir()
        let graphDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("reflect-graph-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: graphDir, withIntermediateDirectories: true)
        let now = Date()
        try writeLegacyNote(legacyDir, LegacyNote(
            id: "C3334444-5555-6666-7777-888899990000",
            title: "Once Only",
            content: "body",
            createdAt: now, modifiedAt: now))

        let first = try LegacyJSONImporter.importStore(at: legacyDir, into: graphDir)
        #expect(first.imported == 1)
        let second = try LegacyJSONImporter.importStore(at: legacyDir, into: graphDir)
        #expect(second.imported == 0)

        let store = try GraphStore(folder: graphDir)
        #expect(store.notes.count == 1)

        try FileManager.default.removeItem(at: legacyDir)
        try FileManager.default.removeItem(at: graphDir)
    }
}
