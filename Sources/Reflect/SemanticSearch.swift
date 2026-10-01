import Foundation

public protocol EmbeddingProvider: Sendable {
    var dimension: Int { get }
    func embed(text: String) async throws -> [Float]
}

public struct EmbeddingRecord: Codable, Sendable, Identifiable {
    public let id: String
    public var vector: [Float]

    public init(id: String, vector: [Float]) {
        self.id = id
        self.vector = vector
    }
}

public final class SemanticSearch: @unchecked Sendable {
    private let indexFile: URL
    private let provider: any EmbeddingProvider
    private let state = LockedState([String: [Float]]())

    public init(indexDirectory: URL, provider: any EmbeddingProvider) {
        self.indexFile = indexDirectory.appendingPathComponent("embeddings.json")
        self.provider = provider
        state.withLock { $0 = Self.load(from: indexFile) }
    }

    public func index(note: GraphNote) async throws {
        let body = Frontmatter.split(note.source).body
        let text = "\(note.title)\n\(body)"
        let vector = try await provider.embed(text: text)
        state.mutate { $0[note.id] = vector }
        save()
    }

    public func removeNote(id: String) async throws {
        state.mutate { $0.removeValue(forKey: id) }
        save()
    }

    public func search(_ query: String, notes: [GraphNote]) async throws -> [SearchResult] {
        let queryVector = try await provider.embed(text: query)
        let indexed = state.withLock { $0 }
        guard !indexed.isEmpty else { return [] }

        let scored = notes.compactMap { note -> (GraphNote, Float)? in
            guard let vector = indexed[note.id] else { return nil }
            let similarity = cosineSimilarity(queryVector, vector)
            return (note, similarity)
        }
        .sorted { $0.1 > $1.1 }
        .prefix(20)

        return scored.map { (note, _) in
            SearchResult(id: UUID().uuidString, note: note, snippet: note.source.prefix(100).description)
        }
    }

    private func save() {
        let records = state.withLock { $0.map { EmbeddingRecord(id: $0.key, vector: $0.value) } }
        guard let data = try? JSONEncoder().encode(records) else { return }
        try? data.write(to: indexFile, options: .atomic)
    }

    private static func load(from url: URL) -> [String: [Float]] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [:] }
        do {
            let data = try Data(contentsOf: url)
            let records = try JSONDecoder().decode([EmbeddingRecord].self, from: data)
            var dict: [String: [Float]] = [:]
            for record in records { dict[record.id] = record.vector }
            return dict
        } catch {
            return [:]
        }
    }

    private func cosineSimilarity(_ a: [Float], _ b: [Float]) -> Float {
        guard a.count == b.count, a.count > 0 else { return 0 }
        var dot: Float = 0, magA: Float = 0, magB: Float = 0
        for i in 0..<a.count {
            dot += a[i] * b[i]
            magA += a[i] * a[i]
            magB += b[i] * b[i]
        }
        let denom = (magA * magB).squareRoot()
        guard denom > 0 else { return 0 }
        return dot / denom
    }
}

final class LockedState<T>: @unchecked Sendable {
    private var value: T
    private let lock = NSLock()

    init(_ value: T) {
        self.value = value
    }

    func withLock<R>(_ body: (inout T) -> R) -> R {
        lock.lock()
        defer { lock.unlock() }
        return body(&value)
    }

    func mutate(_ body: (inout T) -> Void) {
        lock.lock()
        defer { lock.unlock() }
        body(&value)
    }
}
