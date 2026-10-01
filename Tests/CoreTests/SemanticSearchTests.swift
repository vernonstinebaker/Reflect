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

@Suite("SemanticSearch Chunking")
@MainActor
struct SemanticChunkTests {
    private var tempDir: URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("ReflectChunkTests-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func makeNote(_ title: String, body: String, private_: Bool = false) throws -> (GraphStore, GraphNote, URL) {
        let dir = tempDir
        let store = try GraphStore(folder: dir)
        let note = try store.createNote(title: title, body: body)
        if private_ {
            try store.save(path: note.path, source: Frontmatter.upsert(note.source, private_: true))
        }
        let refreshed = try #require(store.note(path: note.path))
        return (store, refreshed, dir)
    }

    @Test("notes are embedded per paragraph chunk")
    func chunking() async throws {
        let (store, note, dir) = try makeNote("Multi", body: "alpha paragraph\n\nbeta paragraph\n\ngamma paragraph")
        let searcher = SemanticSearch(indexDirectory: dir, provider: MockEmbeddingProvider())
        try await searcher.index(note: note)
        #expect(searcher.chunkCount(noteID: note.id) == 4)
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("query ranks the note sharing chunk content first")
    func ranking() async throws {
        let (store, _, dir) = try makeNote("Sailing", body: "sailing boats and harbors\n\nweekly log entry")
        let physics = try store.createNote(title: "Physics", body: "quantum entanglement explained")
        let searcher = SemanticSearch(indexDirectory: dir, provider: MockEmbeddingProvider())
        for note in store.notes { try await searcher.index(note: note) }

        let results = try await searcher.search("quantum entanglement", notes: store.notes)
        #expect(results.first?.note.path == physics.path)
    }

    @Test("private notes are excluded from the semantic index")
    func privateExcluded() async throws {
        let (_, note, dir) = try makeNote("Secret", body: "classified material", private_: true)
        let searcher = SemanticSearch(indexDirectory: dir, provider: MockEmbeddingProvider())
        try await searcher.index(note: note)
        #expect(searcher.chunkCount(noteID: note.id) == 0)
        _ = note
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("reindexing replaces stale chunks")
    func reindex() async throws {
        let (store, note, dir) = try makeNote("Draft", body: "one\n\ntwo")
        let searcher = SemanticSearch(indexDirectory: dir, provider: MockEmbeddingProvider())
        try await searcher.index(note: note)
        try store.saveBody(path: note.path, body: "# Draft\n\nonly one now")
        let updated = try #require(store.note(path: note.path))
        try await searcher.index(note: updated)
        #expect(searcher.chunkCount(noteID: note.id) == 2)
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("chunk cache persists across instances")
    func persistence() async throws {
        let (store, note, dir) = try makeNote("Durable", body: "semantic content")
        let first = SemanticSearch(indexDirectory: dir, provider: MockEmbeddingProvider())
        try await first.index(note: note)

        let second = SemanticSearch(indexDirectory: dir, provider: MockEmbeddingProvider())
        let results = try await second.search("semantic content", notes: store.notes)
        #expect(results.count == 1)
        try? FileManager.default.removeItem(at: dir)
    }
}
