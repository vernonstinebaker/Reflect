import Testing
import Foundation
@testable import Reflect

@Suite("CLI")
@MainActor
struct CLITests {
    private func makeGraph() throws -> (GraphStore, URL) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("reflect-cli-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return (try GraphStore(folder: dir), dir)
    }

    @Test("today prints and creates today's daily path")
    func today() async throws {
        let (store, dir) = try makeGraph()
        let output = try await ReflectCLI.run(["today"], graphOverride: dir)
        let iso = Self.iso(Date())
        #expect(output.contains("daily/\(iso).md"))
        #expect(FileManager.default.fileExists(atPath: dir.appendingPathComponent("daily/\(iso).md").path))
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("search prints ranked results")
    func search() async throws {
        let (store, dir) = try makeGraph()
        try store.createNote(title: "Physics", body: "quantum entanglement explained")
        let index = SearchIndex(directory: dir)
        try index.reindexAll(notes: store.notes)

        let output = try await ReflectCLI.run(["search", "entanglement"], graphOverride: dir)
        #expect(output.contains("Physics"))
        #expect(output.contains("notes/physics.md"))
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("search with no matches exits with a message")
    func searchNoMatches() async throws {
        let (store, dir) = try makeGraph()
        let output = try await ReflectCLI.run(["search", "zzznothing"], graphOverride: dir)
        #expect(output.contains("No results"))
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("show prints note content by title")
    func show() async throws {
        let (store, dir) = try makeGraph()
        try store.createNote(title: "Recipe", body: "boil water")
        let output = try await ReflectCLI.run(["show", "recipe"], graphOverride: dir)
        #expect(output.contains("boil water"))
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("show missing note errors")
    func showMissing() async {
        await #expect(throws: (any Error).self) {
            let dir = FileManager.default.temporaryDirectory
                .appendingPathComponent("reflect-cli-missing-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            _ = try await ReflectCLI.run(["show", "ghost"], graphOverride: dir)
        }
    }

    @Test("unknown command errors")
    func unknownCommand() async {
        await #expect(throws: (any Error).self) {
            let dir = FileManager.default.temporaryDirectory
                .appendingPathComponent("reflect-cli-unknown-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            _ = try await ReflectCLI.run(["frobnicate"], graphOverride: dir)
        }
    }

    private static func iso(_ date: Date) -> String {
        let components = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", components.year!, components.month!, components.day!)
    }
}
