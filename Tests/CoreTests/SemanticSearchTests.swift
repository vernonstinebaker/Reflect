import Testing
import Foundation
@testable import Reflect

struct MockEmbeddingProvider: EmbeddingProvider {
    var dimension: Int { 128 }

    func embed(text: String) async throws -> [Float] {
        var vector = [Float](repeating: 0, count: dimension)
        let words = text.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
        for word in words {
            var hash: UInt64 = 5381
            for byte in word.utf8 { hash = hash &* 31 &+ UInt64(byte) }
            vector[Int(hash % UInt64(dimension))] += 1
        }
        let magnitude = (vector.map { $0 * $0 }.reduce(0, +)).squareRoot()
        if magnitude > 0 {
            vector = vector.map { $0 / magnitude }
        }
        return vector
    }
}

@Suite("EmbeddingProvider")
struct EmbeddingProviderTests {
    @Test("Mock provider returns correct dimension")
    func dimension() async throws {
        let provider = MockEmbeddingProvider()
        #expect(provider.dimension == 128)
        let vec = try await provider.embed(text: "hello")
        #expect(vec.count == 128)
    }

    @Test("Mock provider returns deterministic embeddings")
    func deterministic() async throws {
        let provider = MockEmbeddingProvider()
        let v1 = try await provider.embed(text: "test")
        let v2 = try await provider.embed(text: "test")
        #expect(v1 == v2)
    }

    @Test("Different texts produce different embeddings")
    func differentTexts() async throws {
        let provider = MockEmbeddingProvider()
        let v1 = try await provider.embed(text: "swift")
        let v2 = try await provider.embed(text: "python")
        #expect(v1 != v2)
    }
}

@Suite("SemanticSearch")
struct SemanticSearchTests {
    private var tempDir: URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("ReflectSemanticTests-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test("Semantic search ranks similar notes higher")
    @MainActor
    func ranksSimilar() async throws {
        let store = try GraphStore(folder: tempDir)
        let provider = MockEmbeddingProvider()
        let searcher = SemanticSearch(indexDirectory: tempDir, provider: provider)

        let n1 = try store.createNote(title: "Swift Programming", body: "Swift is a fast, safe, modern language for Apple platforms")
        let n2 = try store.createNote(title: "Cooking Recipes", body: "How to make pasta carbonara with eggs and pancetta")
        let n3 = try store.createNote(title: "Swift Concurrency", body: "async/await and actors in Swift for concurrent programming")
        try await searcher.index(note: n1)
        try await searcher.index(note: n2)
        try await searcher.index(note: n3)

        let results = try await searcher.search("swift programming language", notes: store.notes)
        #expect(results.count >= 1)
        let topID = results[0].note.id
        #expect(topID == n1.id || topID == n3.id)
    }

    @Test("Semantic search with no notes returns empty")
    @MainActor
    func emptyStore() async throws {
        let store = try GraphStore(folder: tempDir)
        let provider = MockEmbeddingProvider()
        let searcher = SemanticSearch(indexDirectory: tempDir, provider: provider)

        let results = try await searcher.search("anything", notes: store.notes)
        #expect(results.isEmpty)
    }

    @Test("Semantic search delete removes note from index")
    @MainActor
    func deleteFromIndex() async throws {
        let store = try GraphStore(folder: tempDir)
        let provider = MockEmbeddingProvider()
        let searcher = SemanticSearch(indexDirectory: tempDir, provider: provider)

        let note = try store.createNote(title: "Removable", body: "temporary note")
        try await searcher.index(note: note)

        var results = try await searcher.search("removable", notes: store.notes)
        #expect(results.count == 1)

        try await searcher.removeNote(id: note.id)
        results = try await searcher.search("removable", notes: store.notes)
        #expect(results.isEmpty)
    }
}
