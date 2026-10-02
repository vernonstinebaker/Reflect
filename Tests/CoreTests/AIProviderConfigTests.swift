import Testing
import Foundation
@testable import Reflect

@Suite("AIProviderConfig")
struct AIProviderConfigTests {
    @Test("roundtrip through the store with in-memory backing")
    func roundtrip() {
        AIProviderConfigStore.resetInMemory()
        let store = AIProviderConfigStore(backing: .inMemory)
        #expect(store.config.name == "My AI Provider") // default

        var config = store.config
        config.name = "LLMBox"
        config.baseURL = "https://llm.local/v1"
        config.apiKey = "sk-local"
        config.chatModel = "qwen3-6-27b"
        config.embeddingsModel = "text-embedding-3-small"
        config.embeddingsCachePath = "/tmp/embeddings"
        config.semanticSearchEnabled = true
        store.save(config)

        let reopened = AIProviderConfigStore(backing: .inMemory)
        #expect(reopened.config == config)
    }

    @Test("sanitized trims whitespace from pasted URL and key")
    func sanitized() {
        var config = AIProviderConfig()
        config.baseURL = "  https://api.example.com/v1\n"
        config.apiKey = " sk-123 "
        let clean = config.sanitized
        #expect(clean.baseURL == "https://api.example.com/v1")
        #expect(clean.apiKey == "sk-123")
    }

    @Test("chat endpoint base strips a trailing /v1 so it is appended exactly once")
    func endpointNormalization() {
        var config = AIProviderConfig()
        config.baseURL = "https://api.example.com/v1"
        #expect(config.chatEndpointBase.absoluteString == "https://api.example.com")

        config.baseURL = "https://api.example.com"
        #expect(config.chatEndpointBase.absoluteString == "https://api.example.com")

        config.baseURL = "https://api.example.com/v1/"
        #expect(config.chatEndpointBase.absoluteString == "https://api.example.com")
    }
}

@Suite("AIModelList", .serialized)
struct AIModelListTests {
    @Test("fetchModelIDs requests /v1/models with bearer auth and decodes ids")
    func fetchWithV1() async throws {
        let path = "/v1/models"
        let body = #"{"data":[{"id":"qwen3-6-27b"},{"id":"gpt-4o"},{"id":"llama-3"}]}"#.data(using: .utf8)!
        MockURLProtocol.setHandler(path: path) { _ in .init(status: 200, body: body) }

        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MockURLProtocol.self]
        let ids = try await AIModelList.fetchModelIDs(
            baseURL: URL(string: "https://ai.example.com/v1")!,
            apiKey: "sk-local",
            session: URLSession(configuration: configuration)
        )
        #expect(ids == ["qwen3-6-27b", "gpt-4o", "llama-3"])

        let request = try #require(MockURLProtocol.lastRequest(path: path))
        #expect(request.url?.path == path)
        #expect(request.httpMethod == "GET")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer sk-local")
    }

    @Test("fetchModelIDs normalizes a base URL that lacks /v1")
    func fetchWithoutV1() async throws {
        let path = "/v1/models"
        let body = #"{"data":[{"id":"m1"}]}"#.data(using: .utf8)!
        MockURLProtocol.setHandler(path: path) { _ in .init(status: 200, body: body) }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MockURLProtocol.self]
        let ids = try await AIModelList.fetchModelIDs(
            baseURL: URL(string: "https://ai.example.com")!,
            apiKey: "sk-local",
            session: URLSession(configuration: configuration)
        )
        #expect(ids == ["m1"])
        #expect(try #require(MockURLProtocol.lastRequest(path: path)).url?.path == path)
    }

    @Test("401 surfaces an unauthorized error with a readable message")
    func unauthorized() async throws {
        let path = "/v1/models"
        MockURLProtocol.setHandler(path: path) { _ in .init(status: 401, body: Data()) }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MockURLProtocol.self]
        do {
            _ = try await AIModelList.fetchModelIDs(
                baseURL: URL(string: "https://unauthorized.example.com/v1")!,
                apiKey: "bad",
                session: URLSession(configuration: configuration)
            )
            Issue.record("expected an error")
        } catch let error as AIError {
            #expect(error == .unauthorized)
            #expect(error.localizedDescription.contains("401"))
        }
    }

    @Test("malformed payload surfaces a bad-response error")
    func malformed() async throws {
        let path = "/v1/models"
        MockURLProtocol.setHandler(path: path) { _ in .init(status: 200, body: Data(#"{"nope":true}"#.utf8)) }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MockURLProtocol.self]
        do {
            _ = try await AIModelList.fetchModelIDs(
                baseURL: URL(string: "https://malformed.example.com/v1")!,
                apiKey: "k",
                session: URLSession(configuration: configuration)
            )
            Issue.record("expected an error")
        } catch let error as AIError {
            #expect(error == .badResponse)
        }
    }
}
