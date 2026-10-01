import Testing
import Foundation
@testable import Reflect

final class MockURLProtocol: URLProtocol {
    struct Response {
        let status: Int
        let body: Data
    }

    nonisolated(unsafe) static var handlers: [String: (URLRequest) -> Response] = [:]
    nonisolated(unsafe) static var lastRequests: [String: URLRequest] = [:]
    nonisolated(unsafe) static var lastBodies: [String: Data] = [:]

    static func setHandler(path: String, handler: @escaping (URLRequest) -> Response) {
        handlers[path] = handler
    }

    static func lastRequest(path: String) -> URLRequest? {
        lastRequests[path]
    }

    static func lastBody(path: String) -> Data? {
        lastBodies[path]
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let path = request.url?.path ?? "/"
        if let stream = request.httpBodyStream {
            stream.open()
            var data = Data()
            let bufferSize = 64 * 1024
            let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
            defer { buffer.deallocate() }
            while stream.hasBytesAvailable {
                let read = stream.read(buffer, maxLength: bufferSize)
                if read <= 0 { break }
                data.append(buffer, count: read)
            }
            stream.close()
            Self.lastBodies[path] = data
        } else {
            Self.lastBodies[path] = request.httpBody
        }
        Self.lastRequests[path] = request
        guard let handler = Self.handlers[path] else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        let response = handler(request)
        let http = HTTPURLResponse(
            url: request.url!,
            statusCode: response.status,
            httpVersion: nil,
            headerFields: ["Content-Type": "application/json"]
        )!
        client?.urlProtocol(self, didReceive: http, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: response.body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

@Suite("OpenAI Embedding Provider", .serialized)
struct OpenAIEmbeddingProviderTests {
    private func makeProvider(path: String) -> OpenAIEmbeddingProvider {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MockURLProtocol.self]
        return OpenAIEmbeddingProvider(
            model: "text-embedding-3-small",
            apiKey: "sk-test",
            baseURL: URL(string: "https://api.example.com/v1")!.appendingPathComponent(String(path.dropFirst())),
            dimension: 4,
            session: URLSession(configuration: configuration)
        )
    }

    @Test("encodes request with auth header, model, and input; decodes embeddings")
    func requestAndDecode() async throws {
        let path = "/embeddings-decode"
        let body = #"{"data":[{"index":0,"embedding":[0.1,0.2,0.3,0.4]}]}"#.data(using: .utf8)!
        MockURLProtocol.setHandler(path: "/v1" + path + "/embeddings") { _ in .init(status: 200, body: body) }
        let vector = try await makeProvider(path: path).embed(text: "hello world")

        #expect(vector == [0.1, 0.2, 0.3, 0.4])
        let request = try #require(MockURLProtocol.lastRequest(path: "/v1" + path + "/embeddings"))
        #expect(request.url?.path == "/v1" + path + "/embeddings")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer sk-test")
        let sent = try #require(MockURLProtocol.lastBody(path: "/v1" + path + "/embeddings"))
        let json = try #require(try JSONSerialization.jsonObject(with: sent) as? [String: Any])
        #expect(json["model"] as? String == "text-embedding-3-small")
        #expect(json["input"] as? [String] == ["hello world"])
    }

    @Test("401 surfaces an unauthorized error")
    func unauthorized() async throws {
        let path = "/embeddings-401"
        MockURLProtocol.setHandler(path: "/v1" + path + "/embeddings") { _ in
            .init(status: 401, body: Data(#"{"error":{"message":"bad key"}}"#.utf8))
        }
        do {
            _ = try await makeProvider(path: path).embed(text: "x")
            Issue.record("expected an error")
        } catch let error as EmbeddingError {
            #expect(error == .unauthorized)
        }
    }

    @Test("429 surfaces a rate-limit error")
    func rateLimited() async throws {
        let path = "/embeddings-429"
        MockURLProtocol.setHandler(path: "/v1" + path + "/embeddings") { _ in .init(status: 429, body: Data()) }
        do {
            _ = try await makeProvider(path: path).embed(text: "x")
            Issue.record("expected an error")
        } catch let error as EmbeddingError {
            #expect(error == .rateLimited)
        }
    }

    @Test("dimension mismatch is rejected")
    func dimensionMismatch() async throws {
        let path = "/embeddings-dim"
        let body = #"{"data":[{"index":0,"embedding":[0.1,0.2]}]}"#.data(using: .utf8)!
        MockURLProtocol.setHandler(path: "/v1" + path + "/embeddings") { _ in .init(status: 200, body: body) }
        do {
            _ = try await makeProvider(path: path).embed(text: "x")
            Issue.record("expected an error")
        } catch let error as EmbeddingError {
            #expect(error == .dimensionMismatch)
        }
    }
}
