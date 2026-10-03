import Foundation
import Testing
@testable import Reflect

/// Deterministic stub: a tiny bag-of-words vector over a fixed vocabulary,
/// so notes sharing the query's words rank above notes that don't.
private struct StubEmbeddings: EmbeddingProvider {
    let dimension = 8
    private let vocabulary = ["weather", "rain", "task", "project", "note", "engine", "design", "calendar"]

    func embed(text: String) async throws -> [Float] {
        var vector = [Float](repeating: 0, count: dimension)
        let lowered = text.lowercased()
        for (index, word) in vocabulary.enumerated() where lowered.contains(word) {
            vector[index] = 1
        }
        return vector
    }
}

@Suite("ChatContext retrieval")
@MainActor
struct ChatContextRetrievalTests {
    private func makeGraph() throws -> (notes: [GraphNote], folder: URL) {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("reflect-chatretrieval-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let store = try GraphStore(folder: folder)
        _ = try store.createNote(title: "Weather Log", body: "Rain all week. The weather has been wet.")
        _ = try store.createNote(title: "Project Ideas", body: "Engine design project calendar planning.")
        _ = try store.createNote(title: "Groceries", body: "milk eggs bread")
        return (store.notes, folder)
    }

    @Test("retrieval ranks graph-wide matches above unrelated notes")
    func ranksAcrossGraph() async throws {
        let (notes, folder) = try makeGraph()
        let results = await ChatContext.retrieve(
            query: "What has the weather been like?",
            notes: notes,
            provider: StubEmbeddings(),
            embeddingsDirectory: folder,
            limit: 3)
        #expect(!results.isEmpty)
        #expect(results.first?.note.title == "Weather Log")
    }

    @Test("the active note is pinned when retrieval misses it")
    func pinsActiveNote() async throws {
        let (notes, folder) = try makeGraph()
        let active = notes.first { $0.title == "Groceries" }!
        // "project" only matches Project Ideas; the tight limit keeps
        // Groceries (a zero-similarity tie) out of the retrieved results.
        let results = await ChatContext.retrieve(
            query: "project planning",
            notes: notes,
            activeNote: active,
            provider: StubEmbeddings(),
            embeddingsDirectory: folder,
            limit: 1)
        #expect(results.first?.note.title == "Groceries")
        #expect(results.count == 2)
        #expect(results.dropFirst().first?.note.title == "Project Ideas")
    }

    @Test("private notes never enter the context")
    func excludesPrivate() async throws {
        let (notes, folder) = try makeGraph()
        let secret = folder.appendingPathComponent("notes/secret.md")
        try "---\nid: 01SECRET00000000000000000X\nprivate: true\n---\n\nweather rain secret weather\n"
            .write(to: secret, atomically: true, encoding: .utf8)
        let store = try GraphStore(folder: folder)
        let all = store.notes
        let results = await ChatContext.retrieve(
            query: "weather rain",
            notes: all,
            provider: StubEmbeddings(),
            embeddingsDirectory: folder,
            limit: 5)
        #expect(!results.contains { $0.note.isPrivate })
    }
}
