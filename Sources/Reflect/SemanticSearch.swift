import Foundation

public protocol EmbeddingProvider: Sendable {
    var dimension: Int { get }
    func embed(text: String) async throws -> [Float]
}

public struct SemanticChunk: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let noteID: String
    public var vector: [Float]

    public init(id: String, noteID: String, vector: [Float]) {
        self.id = id
        self.noteID = noteID
        self.vector = vector
    }
}

public final class SemanticSearch: @unchecked Sendable {
    private let indexFile: URL
    private let provider: any EmbeddingProvider
    private let state = LockedState([String: [SemanticChunk]]())
    private let saveLock = NSLock()

    public init(indexDirectory: URL, provider: any EmbeddingProvider) {
        self.provider = provider
        self.indexFile = indexDirectory.appendingPathComponent("embeddings.json")
        let chunks = Self.loadChunks(from: indexFile)
        state.mutate { $0 = chunks }
    }

    public func chunkCount(noteID: String) -> Int {
        state.withLock { $0[noteID]?.count ?? 0 }
    }

    public func index(note: GraphNote) async throws {
        guard !note.isPrivate else { return }
        let body = Frontmatter.split(note.source).body
        let paragraphs = body
            .components(separatedBy: "\n\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }
        let texts = paragraphs.isEmpty ? [note.title] : [note.title] + paragraphs

        var chunks: [SemanticChunk] = []
        for (index, text) in texts.enumerated() {
            let vector = try await provider.embed(text: text)
            chunks.append(SemanticChunk(
                id: "\(note.id):\(index)",
                noteID: note.id,
                vector: vector
            ))
        }
        state.mutate { $0[note.id] = chunks }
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

        let privateIDs = Set(notes.filter(\.isPrivate).map(\.id))
        var best: [String: (note: GraphNote, score: Float)] = [:]
        for (noteID, chunks) in indexed where !privateIDs.contains(noteID) {
            guard let note = notes.first(where: { $0.id == noteID }) else { continue }
            var topScore: Float = -1
            for chunk in chunks {
                let score = cosineSimilarity(queryVector, chunk.vector)
                if score > topScore {
                    topScore = score
                }
            }
            if topScore >= 0 {
                best[noteID] = (note, topScore)
            }
        }

        return best.values
            .sorted { $0.score > $1.score }
            .prefix(20)
            .map { value in
                SearchResult(
                    id: "semantic-\(value.note.id)",
                    note: value.note,
                    snippet: String(value.note.source.prefix(120))
                )
            }
    }

    private func save() {
        saveLock.lock()
        defer { saveLock.unlock() }
        let all = state.withLock { $0.values.flatMap { $0 } }
        guard let data = try? JSONEncoder().encode(all) else { return }
        try? data.write(to: indexFile, options: .atomic)
    }

    private static func loadChunks(from url: URL) -> [String: [SemanticChunk]] {
        guard FileManager.default.fileExists(atPath: url.path),
              let data = try? Data(contentsOf: url),
              let records = try? JSONDecoder().decode([SemanticChunk].self, from: data) else {
            return [:]
        }
        var grouped: [String: [SemanticChunk]] = [:]
        for record in records {
            grouped[record.noteID, default: []].append(record)
        }
        return grouped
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
