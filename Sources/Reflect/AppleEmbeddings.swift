import Foundation
import NaturalLanguage

/// On-device embeddings via Apple's Natural Language framework: word vectors
/// averaged per text. Offline, private, no key, no region lock — the default
/// embedding source. When the NL embedding model is unavailable, a
/// deterministic bag-of-words hashing vector keeps the feature alive.
public struct AppleNLEmbeddingProvider: EmbeddingProvider {
    public let dimension: Int

    private static let fallbackDimension = 512

    private final class NLBox: @unchecked Sendable {
        let embedding: NLEmbedding
        let dimension: Int
        init(_ embedding: NLEmbedding) {
            self.embedding = embedding
            self.dimension = embedding.dimension
        }
    }

    private enum Backend {
        case nl(NLBox)
        case hash(dimension: Int)
    }

    private let backend: Backend

    public init() {
        if let nl = NLEmbedding.wordEmbedding(for: .english) {
            self.backend = .nl(NLBox(nl))
            self.dimension = nl.dimension
        } else {
            self.backend = .hash(dimension: Self.fallbackDimension)
            self.dimension = Self.fallbackDimension
        }
    }

    public func embed(text: String) async throws -> [Float] {
        let lowered = text.lowercased()
        let words = lowered
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }

        switch backend {
        case .nl(let box):
            let dim = box.dimension
            var sum = [Double](repeating: 0, count: dim)
            var used = 0
            for word in words {
                guard let vector = box.embedding.vector(for: word) else { continue }
                for i in 0..<dim { sum[i] += vector[i] }
                used += 1
            }
            guard used > 0 else { return [Float](repeating: 0, count: dim) }
            return sum.map { Float($0 / Double(used)) }
        case .hash(let dim):
            var vector = [Double](repeating: 0, count: dim)
            for word in words {
                var hash: UInt64 = 5381
                for byte in word.utf8 { hash = hash &* 31 &+ UInt64(byte) }
                vector[Int(hash % UInt64(dim))] += word.utf8.count > 3 ? 1.0 : 0.5
            }
            return vector.map { Float($0) }
        }
    }

    /// True when real NaturalLanguage word vectors are in use (vs the
    /// deterministic hash fallback). Used by the -uitest-embeddings-check
    /// launch-arg diagnostic.
    public var usesNaturalLanguage: Bool {
        if case .nl = backend { return true }
        return false
    }
}
