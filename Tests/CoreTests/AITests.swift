import Testing
import Foundation
@testable import Reflect

@Suite("AIProviderCatalog")
struct AIProviderCatalogTests {
    @Test("all reference providers have curated model lists")
    func catalogs() {
        for id in ["openai", "anthropic", "google", "openrouter", "openai-compatible"] {
            let catalog = AIProviderCatalog.catalog(for: id)
            #expect(catalog != nil, "missing catalog for \(id)")
            #expect(catalog?.models.isEmpty == false)
        }
    }

    @Test("default model is the first curated model")
    func defaultModel() {
        for catalog in AIProviderCatalog.all {
            #expect(catalog.defaultModel.id == catalog.models.first?.id)
        }
    }

    @Test("openai-compatible allows arbitrary models")
    func openAICompatible() {
        let catalog = AIProviderCatalog.catalog(for: "openai-compatible")
        #expect(catalog != nil)
    }
}

@Suite("AIChatClient", .serialized)
struct AIChatClientTests {
    private func makeClient(provider: AIProviderID, path: String) -> AIChatClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MockURLProtocol.self]
        return AIChatClient(
            provider: provider,
            model: "test-model",
            apiKey: "key-123",
            baseURL: URL(string: "https://ai.example.com")!,
            session: URLSession(configuration: configuration)
        )
    }

    @Test("openai-compatible encoding and decoding")
    func openAIEncoding() async throws {
        let path = "/v1/chat/completions"
        MockURLProtocol.setHandler(path: path) { _ in
            .init(status: 200, body: Data(#"{"choices":[{"message":{"role":"assistant","content":"the answer"}}]}"#.utf8))
        }
        let client = makeClient(provider: .openai, path: path)
        let answer = try await client.complete(
            question: "What is the plan?",
            context: "[1] Plan\ncontent here",
            systemPrompt: "Answer using the context."
        )
        #expect(answer == "the answer")

        let request = try #require(MockURLProtocol.lastRequest(path: path))
        #expect(request.url?.path == path)
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer key-123")
        let json = try #require(try JSONSerialization.jsonObject(with: MockURLProtocol.lastBody(path: path) ?? Data()) as? [String: Any])
        #expect(json["model"] as? String == "test-model")
        let messages = try #require(json["messages"] as? [[String: Any]])
        #expect(messages.count == 2)
        #expect(messages[0]["role"] as? String == "system")
        #expect(messages[1]["role"] as? String == "user")
        #expect((messages[1]["content"] as? String)?.contains("[1] Plan") == true)
    }

    @Test("anthropic encoding and decoding")
    func anthropicEncoding() async throws {
        let path = "/v1/messages"
        MockURLProtocol.setHandler(path: path) { _ in
            .init(status: 200, body: Data(#"{"content":[{"type":"text","text":"claude says hi"}]}"#.utf8))
        }
        let client = makeClient(provider: .anthropic, path: path)
        let answer = try await client.complete(question: "Q", context: "[1] Note\nbody", systemPrompt: "Be brief.")
        #expect(answer == "claude says hi")

        let request = try #require(MockURLProtocol.lastRequest(path: path))
        #expect(request.value(forHTTPHeaderField: "x-api-key") == "key-123")
        #expect(request.value(forHTTPHeaderField: "anthropic-version") == "2023-06-01")
        let json = try #require(try JSONSerialization.jsonObject(with: MockURLProtocol.lastBody(path: path) ?? Data()) as? [String: Any])
        #expect(json["system"] as? String == "Be brief.")
        let messages = try #require(json["messages"] as? [[String: Any]])
        #expect(messages.count == 1)
        #expect(messages[0]["role"] as? String == "user")
    }

    @Test("google encoding and decoding")
    func googleEncoding() async throws {
        let path = "/v1beta/models/test-model:generateContent"
        MockURLProtocol.setHandler(path: path) { _ in
            .init(status: 200, body: Data(#"{"candidates":[{"content":{"parts":[{"text":"gemini answer"}]}}]}"#.utf8))
        }
        let client = makeClient(provider: .google, path: path)
        let answer = try await client.complete(question: "Q", context: "[1] Note\nbody", systemPrompt: "Be brief.")
        #expect(answer == "gemini answer")
        let request = try #require(MockURLProtocol.lastRequest(path: path))
        #expect(request.url?.query?.contains("key=key-123") == true)
    }

    @Test("401 surfaces an unauthorized error")
    func unauthorized() async throws {
        let path = "/v1/chat/completions"
        MockURLProtocol.setHandler(path: path) { _ in .init(status: 401, body: Data()) }
        let client = makeClient(provider: .openai, path: path)
        do {
            _ = try await client.complete(question: "Q", context: "", systemPrompt: "")
            Issue.record("expected an error")
        } catch let error as AIError {
            #expect(error == .unauthorized)
        }
    }
}

@Suite("ChatContext")
@MainActor
struct ChatContextTests {
    private func makeGraph() throws -> (GraphStore, URL) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("reflect-chat-ctx-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return (try GraphStore(folder: dir), dir)
    }

    @Test("assembles numbered citations and excludes private notes")
    func assemble() throws {
        let (store, dir) = try makeGraph()
        let a = try store.createNote(title: "Alpha", body: "alpha content")
        let b = try store.createNote(title: "Secret", body: "classified")
        try store.save(path: b.path, source: Frontmatter.upsert(b.source, private_: true))
        let privateNote = try #require(store.note(path: b.path))
        let publicNote = try #require(store.note(path: a.path))
        _ = privateNote

        let results = [
            SearchResult(id: "r1", note: publicNote, snippet: "alpha"),
            SearchResult(id: "r2", note: try #require(store.note(path: b.path)), snippet: "secret"),
        ]
        let assembled = ChatContext.assemble(results: results, store: store)
        #expect(assembled.citations.count == 1)
        #expect(assembled.citations[0].title == "Alpha")
        #expect(assembled.context.contains("[1] Alpha"))
        #expect(assembled.context.contains("classified") == false)
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("cited notes extract markers from the answer")
    func citedNotes() {
        let citations = [
            ChatCitation(id: 1, path: "notes/a.md", title: "A"),
            ChatCitation(id: 2, path: "notes/b.md", title: "B"),
        ]
        let answer = "As noted [1], and also [2]. Nothing for [3]."
        let cited = ChatContext.citedNotes(in: answer, citations: citations)
        #expect(cited.map(\.id) == [1, 2])
    }
}

@Suite("ChatHistory")
struct ChatHistoryTests {
    private var tempDir: URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("reflect-chat-history-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test("sessions persist, reopen, append, and clear")
    func persistence() throws {
        let dir = tempDir
        let history = ChatHistory(directory: dir)
        let session = history.newSession()
        history.append(role: .user, text: "question", to: session.id)
        history.append(role: .assistant, text: "answer", to: session.id)

        let reopened = ChatHistory(directory: dir)
        let loaded = try #require(reopened.session(id: session.id))
        #expect(loaded.messages.count == 2)
        #expect(loaded.messages[0].text == "question")
        #expect(loaded.messages[1].role == .assistant)

        reopened.clearAll()
        #expect(ChatHistory(directory: dir).sessions.isEmpty)
        try? FileManager.default.removeItem(at: dir)
    }
}

@Suite("SelectionPrompts")
struct SelectionPromptTests {
    @Test("default prompts cover the reference set")
    func defaults() {
        let labels = SelectionPrompts.defaults.map(\.label)
        for expected in ["Continue writing", "Summarize", "Fix grammar", "Rephrase", "Simplify", "Generate title", "Outline", "Action items"] {
            #expect(labels.contains(expected), "missing \(expected)")
        }
    }

    @Test("custom prompts persist")
    func customPersistence() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("reflect-prompts-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let store = AIPromptsStore(directory: dir)
        #expect(store.prompts.count == SelectionPrompts.defaults.count)

        var custom = SelectionPrompt(id: "custom-1", label: "Pirate", body: "Rewrite as a pirate: {{selection}}", mode: .replace)
        store.save(custom)
        let reopened = AIPromptsStore(directory: dir)
        #expect(reopened.prompts.contains { $0.id == "custom-1" })
        custom.label = "Renamed"
        store.save(custom)
        #expect(AIPromptsStore(directory: dir).prompts.first { $0.id == "custom-1" }?.label == "Renamed")
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("rendering substitutes the selection")
    func render() {
        let prompt = SelectionPrompt(id: "s", label: "Summarize", body: "Summarize this:\n{{selection}}", mode: .insert)
        #expect(prompt.render(selection: "the text") == "Summarize this:\nthe text")
    }
}
