import Foundation

public enum EmbeddingError: Error, Equatable {
    case unauthorized
    case rateLimited
    case httpStatus(Int)
    case dimensionMismatch
    case badResponse
}

public struct OpenAIEmbeddingProvider: EmbeddingProvider {
    public let model: String
    public let apiKey: String
    public let baseURL: URL
    public let dimension: Int
    private let session: URLSession

    public init(model: String, apiKey: String, baseURL: URL, dimension: Int = 1536, session: URLSession? = nil) {
        self.model = model
        self.apiKey = apiKey
        self.baseURL = baseURL
        self.dimension = dimension
        if let session {
            self.session = session
        } else {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.timeoutIntervalForRequest = 30
            self.session = URLSession(configuration: configuration)
        }
    }

    public func embed(text: String) async throws -> [Float] {
        let endpoint = baseURL.appendingPathComponent("embeddings")
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "model": model,
            "input": [text],
        ])

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw EmbeddingError.badResponse
        }
        switch http.statusCode {
        case 200: break
        case 401: throw EmbeddingError.unauthorized
        case 429: throw EmbeddingError.rateLimited
        default: throw EmbeddingError.httpStatus(http.statusCode)
        }

        guard let payload = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let dataArray = payload["data"] as? [[String: Any]],
              let first = dataArray.first,
              let embedding = first["embedding"] as? [Double] else {
            throw EmbeddingError.badResponse
        }
        let vector = embedding.map { Float($0) }
        guard vector.count == dimension else {
            throw EmbeddingError.dimensionMismatch
        }
        return vector
    }
}
