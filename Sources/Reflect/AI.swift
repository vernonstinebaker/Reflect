import Foundation

// MARK: - Single-provider configuration (OpenAI-compatible)

public enum EmbeddingsSource: String, Codable, Sendable, Equatable {
    case apple
    case provider
}

public struct AIProviderConfig: Sendable, Equatable, Codable {
    public var name: String
    public var baseURL: String
    public var apiKey: String
    public var chatModel: String
    public var embeddingsModel: String
    /// Directory holding the embeddings cache (`embeddings.json`). Empty means
    /// the graph folder.
    public var embeddingsCachePath: String
    public var semanticSearchEnabled: Bool
    public var systemPrompt: String
    public var embeddingsSource: EmbeddingsSource

    public init(
        name: String = "My AI Provider",
        baseURL: String = "https://api.openai.com/v1",
        apiKey: String = "",
        chatModel: String = "",
        embeddingsModel: String = "text-embedding-3-small",
        embeddingsCachePath: String = "",
        semanticSearchEnabled: Bool = false,
        systemPrompt: String = "Answer the user's question using only the numbered context. Cite sources inline as [1], [2]. If the context is insufficient, say so.",
        embeddingsSource: EmbeddingsSource = .apple
    ) {
        self.name = name
        self.baseURL = baseURL
        self.apiKey = apiKey
        self.chatModel = chatModel
        self.embeddingsModel = embeddingsModel
        self.embeddingsCachePath = embeddingsCachePath
        self.semanticSearchEnabled = semanticSearchEnabled
        self.systemPrompt = systemPrompt
        self.embeddingsSource = embeddingsSource
    }

    public init(from decoder: Decoder) throws {
        // Tolerant: config payloads written before a field existed decode with
        // defaults instead of failing the whole config.
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "My AI Provider"
        baseURL = try c.decodeIfPresent(String.self, forKey: .baseURL) ?? "https://api.openai.com/v1"
        apiKey = try c.decodeIfPresent(String.self, forKey: .apiKey) ?? ""
        chatModel = try c.decodeIfPresent(String.self, forKey: .chatModel) ?? ""
        embeddingsModel = try c.decodeIfPresent(String.self, forKey: .embeddingsModel) ?? "text-embedding-3-small"
        embeddingsCachePath = try c.decodeIfPresent(String.self, forKey: .embeddingsCachePath) ?? ""
        semanticSearchEnabled = try c.decodeIfPresent(Bool.self, forKey: .semanticSearchEnabled) ?? false
        systemPrompt = try c.decodeIfPresent(String.self, forKey: .systemPrompt)
            ?? "Answer the user's question using only the numbered context. Cite sources inline as [1], [2]. If the context is insufficient, say so."
        embeddingsSource = try c.decodeIfPresent(EmbeddingsSource.self, forKey: .embeddingsSource) ?? .apple
    }

    enum CodingKeys: String, CodingKey {
        case name, baseURL, apiKey, chatModel, embeddingsModel
        case embeddingsCachePath, semanticSearchEnabled, systemPrompt, embeddingsSource
    }

    /// The chat client expects the API root and appends `/v1/...` itself, so a
    /// user-entered URL that already ends in `/v1` is trimmed exactly once.
    public var chatEndpointBase: URL {
        var trimmed = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasSuffix("/") { trimmed.removeLast() }
        if trimmed.lowercased().hasSuffix("/v1") {
            trimmed = String(trimmed.dropLast(3))
        }
        return URL(string: trimmed.isEmpty ? "https://api.openai.com" : trimmed)
            ?? URL(string: "https://api.openai.com")!
    }

    /// Directory the embeddings cache lives in, defaulting to the graph folder.
    public func embeddingsCacheDirectory(fallback: URL) -> URL {
        embeddingsCachePath.isEmpty
            ? fallback
            : URL(fileURLWithPath: embeddingsCachePath, isDirectory: true)
    }

    /// Pastes from terminals/clipboards often carry stray whitespace that
    /// servers reject with 401; every consumer reads through this.
    public var sanitized: AIProviderConfig {
        var copy = self
        copy.baseURL = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        copy.apiKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        copy.chatModel = chatModel.trimmingCharacters(in: .whitespacesAndNewlines)
        return copy
    }
}

public final class AIProviderConfigStore: @unchecked Sendable {
    public enum Backing {
        case keychain
        case inMemory
    }

    private static let keychainService = "Reflect.Settings"
    private static let keychainAccount = "ai-provider-config"

    private let backing: Backing
    private let lock = NSLock()
    private static let inMemoryBox = InMemoryBox()

    private final class InMemoryBox: @unchecked Sendable {
        private let boxLock = NSLock()
        private var value: AIProviderConfig?
        func get() -> AIProviderConfig? { boxLock.lock(); defer { boxLock.unlock() }; return value }
        func set(_ newValue: AIProviderConfig?) { boxLock.lock(); value = newValue; boxLock.unlock() }
    }

    public init(backing: Backing = .keychain) {
        self.backing = backing
    }

    public var config: AIProviderConfig {
        get { load() }
        set { save(newValue) }
    }

    public static func resetInMemory() {
        inMemoryBox.set(nil)
    }

    private func load() -> AIProviderConfig {
        lock.lock()
        defer { lock.unlock() }
        switch backing {
        case .inMemory:
            return Self.inMemoryBox.get() ?? AIProviderConfig()
        case .keychain:
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: Self.keychainService,
                kSecAttrAccount as String: Self.keychainAccount,
                kSecReturnData as String: true,
                kSecMatchLimit as String: kSecMatchLimitOne
            ]
            var result: AnyObject?
            let status = SecItemCopyMatching(query as CFDictionary, &result)
            guard status == errSecSuccess, let data = result as? Data else {
                return AIProviderConfig()
            }
            return (try? JSONDecoder().decode(AIProviderConfig.self, from: data)) ?? AIProviderConfig()
        }
    }

    public func save(_ config: AIProviderConfig) {
        guard let data = try? JSONEncoder().encode(config) else { return }
        switch backing {
        case .inMemory:
            Self.inMemoryBox.set(config)
        case .keychain:
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: Self.keychainService,
                kSecAttrAccount as String: Self.keychainAccount
            ]
            let attributes: [String: Any] = [kSecValueData as String: data]
            let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
            if status == errSecItemNotFound {
                var addQuery = query
                addQuery[kSecValueData as String] = data
                SecItemAdd(addQuery as CFDictionary, nil)
            }
        }
    }
}

/// Lists model IDs from an OpenAI-compatible provider (`GET /models`).
public enum AIModelList {
    public static func fetchModelIDs(
        baseURL: URL,
        apiKey: String,
        session: URLSession? = nil
    ) async throws -> [String] {
        // Normalize like the chat client: the endpoint is always /v1/models,
        // whether or not the user's URL already carries /v1.
        var root = baseURL.absoluteString
        while root.hasSuffix("/") { root.removeLast() }
        if root.lowercased().hasSuffix("/v1") { root = String(root.dropLast(3)) }
        let endpoint = URL(string: root)!.appendingPathComponent("v1/models")
        var request = URLRequest(url: endpoint)
        request.httpMethod = "GET"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")

        let clientSession = session ?? URLSession(configuration: .ephemeral)
        let (data, response) = try await clientSession.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw AIError.badResponse }
        switch http.statusCode {
        case 200: break
        case 401: throw AIError.unauthorized
        case 429: throw AIError.rateLimited
        default: throw AIError.httpStatus(http.statusCode)
        }
        guard let payload = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let dataArray = payload["data"] as? [[String: Any]] else {
            throw AIError.badResponse
        }
        return dataArray.compactMap { $0["id"] as? String }
    }
}

// MARK: - Chat client
// MARK: - Chat client

/// Wire protocols the chat client can speak. The Settings UI configures one
/// OpenAI-compatible endpoint, but the client retains the other dialects
/// (used by tests and available to the CLI).
public enum AIProviderID: String, Sendable, CaseIterable {
    case openai
    case anthropic
    case google
    case openrouter
    case openaiCompatible = "openai-compatible"
}

public enum AIError: Error, Equatable, LocalizedError {
    case unauthorized
    case rateLimited
    case httpStatus(Int)
    case badResponse

    public var errorDescription: String? {
        switch self {
        case .unauthorized:
            return "The provider rejected the API key (401 Unauthorized)."
        case .rateLimited:
            return "The provider rate limited the request (429)."
        case .httpStatus(let code):
            return "The provider returned HTTP \(code) for this request."
        case .badResponse:
            return "The provider's response was not valid OpenAI-compatible JSON."
        }
    }
}

public struct AIChatClient: Sendable {
    public let provider: AIProviderID
    public let model: String
    public let apiKey: String
    public let baseURL: URL
    private let session: URLSession

    public init(
        provider: AIProviderID,
        model: String,
        apiKey: String,
        baseURL: URL = URL(string: "https://api.openai.com")!,
        session: URLSession? = nil
    ) {
        self.provider = provider
        self.model = model
        self.apiKey = apiKey
        self.baseURL = baseURL
        if let session {
            self.session = session
        } else {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.timeoutIntervalForRequest = 120
            self.session = URLSession(configuration: configuration)
        }
    }

    public func complete(question: String, context: String, systemPrompt: String) async throws -> String {
        let userContent = context.isEmpty ? question : """
        Context:
        \(context)

        Question: \(question)
        """
        switch provider {
        case .openai, .openrouter, .openaiCompatible:
            return try await openAIComplete(system: systemPrompt, user: userContent)
        case .anthropic:
            return try await anthropicComplete(system: systemPrompt, user: userContent)
        case .google:
            return try await googleComplete(system: systemPrompt, user: userContent)
        }
    }

    private func openAIComplete(system: String, user: String) async throws -> String {
        let endpoint = baseURL.appendingPathComponent("v1/chat/completions")
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "model": model,
            "messages": [
                ["role": "system", "content": system],
                ["role": "user", "content": user],
            ],
        ])
        let data = try await execute(request)
        guard let payload = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = payload["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any],
              let content = message["content"] as? String else {
            throw AIError.badResponse
        }
        return content
    }

    private func anthropicComplete(system: String, user: String) async throws -> String {
        let endpoint = baseURL.appendingPathComponent("v1/messages")
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "model": model,
            "max_tokens": 4096,
            "system": system,
            "messages": [["role": "user", "content": user]],
        ])
        let data = try await execute(request)
        guard let payload = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let content = payload["content"] as? [[String: Any]],
              let text = content.first?["text"] as? String else {
            throw AIError.badResponse
        }
        return text
    }

    private func googleComplete(system: String, user: String) async throws -> String {
        var components = URLComponents(
            url: baseURL.appendingPathComponent("v1beta/models/\(model):generateContent"),
            resolvingAgainstBaseURL: false
        )!
        components.queryItems = [URLQueryItem(name: "key", value: apiKey)]
        var request = URLRequest(url: components.url!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "systemInstruction": ["parts": [["text": system]]],
            "contents": [["parts": [["text": user]]]],
        ])
        let data = try await execute(request)
        guard let payload = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let candidates = payload["candidates"] as? [[String: Any]],
              let content = candidates.first?["content"] as? [String: Any],
              let parts = content["parts"] as? [[String: Any]],
              let text = parts.first?["text"] as? String else {
            throw AIError.badResponse
        }
        return text
    }

    private func execute(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw AIError.badResponse }
        switch http.statusCode {
        case 200: return data
        case 401: throw AIError.unauthorized
        case 429: throw AIError.rateLimited
        default: throw AIError.httpStatus(http.statusCode)
        }
    }
}

// MARK: - Context assembly with citations

/// Maps the user's embeddings configuration to a concrete provider: their
/// OpenAI-compatible endpoint when selected and keyed, Apple on-device
/// otherwise (works offline with no key).
public enum EmbeddingsResolver {
    public static func provider(for config: AIProviderConfig) -> EmbeddingProvider {
        if config.embeddingsSource == .provider, !config.apiKey.isEmpty {
            let base = config.baseURL.hasSuffix("/v1")
                ? String(config.baseURL.dropLast(3))
                : config.baseURL
            return OpenAIEmbeddingProvider(
                model: config.embeddingsModel,
                apiKey: config.apiKey,
                baseURL: URL(string: base)!)
        }
        return AppleNLEmbeddingProvider()
    }
}

public struct ChatCitation: Sendable, Equatable, Identifiable {
    public let id: Int
    public let path: String
    public let title: String
}

public enum ChatContext {
    /// Whole-graph retrieval for chat: embed the question and rank every
    /// candidate note (templates and private notes excluded), lazily indexing
    /// notes that aren't embedded yet. Falls back to an empty result set when
    /// embeddings fail — the caller can use text search instead. When
    /// `activeNote` is set and retrieval missed it, it is pinned to the front
    /// so "this note" questions keep working.
    public static func retrieve(
        query: String,
        notes: [GraphNote],
        activeNote: GraphNote? = nil,
        provider: EmbeddingProvider,
        embeddingsDirectory: URL,
        limit: Int = 6
    ) async -> [SearchResult] {
        let candidates = notes.filter { !$0.isTemplate && !$0.isPrivate }
        let searcher = SemanticSearch(indexDirectory: embeddingsDirectory, provider: provider)
        for candidate in candidates where searcher.chunkCount(noteID: candidate.id) == 0 {
            try? await searcher.index(note: candidate)
        }
        // Cap the retrieved list BEFORE the active-note pin, so "missed"
        // means missed the final set, not merely ranked below the cutoff.
        var results = Array(((try? await searcher.search(query, notes: candidates)) ?? [])
            .prefix(limit))

        if let activeNote, !activeNote.isPrivate,
           !results.contains(where: { $0.note.path == activeNote.path }) {
            results.insert(
                SearchResult(id: "active", note: activeNote, snippet: ""),
                at: 0)
        }
        return results
    }

    public static func assemble(results: [SearchResult], store: GraphStore, maxChars: Int = 8000) -> (context: String, citations: [ChatCitation]) {
        var blocks: [String] = []
        var citations: [ChatCitation] = []
        var used = 0
        for result in results where !result.note.isPrivate {
            let number = citations.count + 1
            let title = result.note.title.isEmpty ? "Untitled" : result.note.title
            let body = Frontmatter.split(result.note.source).body
            if used + body.count > maxChars { break }
            citations.append(ChatCitation(id: number, path: result.note.path, title: title))
            blocks.append("[\(number)] \(title)\n\(body)")
            used += body.count
        }
        return (blocks.joined(separator: "\n\n"), citations)
    }

    public static func citedNotes(in answer: String, citations: [ChatCitation]) -> [ChatCitation] {
        guard let regex = try? NSRegularExpression(pattern: #"\[(\d+)\]"#) else { return [] }
        let ns = answer as NSString
        var seen = Set<Int>()
        var cited: [ChatCitation] = []
        for match in regex.matches(in: answer, range: NSRange(location: 0, length: ns.length)) {
            guard let range = Range(match.range(at: 1), in: answer),
                  let number = Int(answer[range]),
                  let citation = citations.first(where: { $0.id == number }),
                  !seen.contains(number) else { continue }
            seen.insert(number)
            cited.append(citation)
        }
        return cited
    }
}

// MARK: - Chat history

public struct ChatMessage: Codable, Sendable, Equatable, Identifiable {
    public enum Role: String, Codable, Sendable {
        case user
        case assistant
    }

    public let id: String
    public let role: Role
    public let text: String
}

public struct ChatSession: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public var title: String
    public let createdAt: Date
    public var messages: [ChatMessage]
}

public final class ChatHistory: @unchecked Sendable {
    private let file: URL
    private let lock = NSLock()

    public init(directory: URL) {
        self.file = directory.appendingPathComponent(".reflect-chats.json")
    }

    public var sessions: [ChatSession] {
        load()
    }

    public func newSession() -> ChatSession {
        let session = ChatSession(
            id: ULID.generate(),
            title: "Chat",
            createdAt: Date(),
            messages: []
        )
        lock.lock()
        var all = load()
        all.insert(session, at: 0)
        persist(all)
        lock.unlock()
        return session
    }

    public func session(id: String) -> ChatSession? {
        load().first { $0.id == id }
    }

    public func append(role: ChatMessage.Role, text: String, to sessionID: String) {
        lock.lock()
        var all = load()
        guard let index = all.firstIndex(where: { $0.id == sessionID }) else {
            lock.unlock()
            return
        }
        let message = ChatMessage(id: ULID.generate(), role: role, text: text)
        all[index].messages.append(message)
        if all[index].title == "Chat", role == .user {
            all[index].title = String(text.prefix(40))
        }
        persist(all)
        lock.unlock()
    }

    public func clearAll() {
        lock.lock()
        persist([])
        lock.unlock()
    }

    private func load() -> [ChatSession] {
        guard FileManager.default.fileExists(atPath: file.path),
              let data = try? Data(contentsOf: file),
              let sessions = try? JSONDecoder().decode([ChatSession].self, from: data) else {
            return []
        }
        return sessions
    }

    private func persist(_ sessions: [ChatSession]) {
        guard let data = try? JSONEncoder().encode(sessions) else { return }
        try? data.write(to: file, options: .atomic)
    }
}

// MARK: - Selection prompts

public struct SelectionPrompt: Codable, Sendable, Equatable, Identifiable {
    public enum Mode: String, Codable, Sendable {
        case replace
        case insert
    }

    public let id: String
    public var label: String
    public var body: String
    public var mode: Mode

    public init(id: String, label: String, body: String, mode: Mode) {
        self.id = id
        self.label = label
        self.body = body
        self.mode = mode
    }

    public func render(selection: String) -> String {
        body.replacingOccurrences(of: "{{selection}}", with: selection)
    }
}

public enum SelectionPrompts {
    public static let defaults: [SelectionPrompt] = [
        SelectionPrompt(id: "continue", label: "Continue writing", body: "Continue writing the following text in the same voice and style. Output only the continuation.\n\n{{selection}}", mode: .insert),
        SelectionPrompt(id: "summarize", label: "Summarize", body: "Summarize the following text.\n\n{{selection}}", mode: .insert),
        SelectionPrompt(id: "grammar", label: "Fix grammar", body: "Fix the grammar and spelling of the following text. Output only the corrected text.\n\n{{selection}}", mode: .replace),
        SelectionPrompt(id: "rephrase", label: "Rephrase", body: "Rephrase the following text, keeping the meaning. Output only the rephrased text.\n\n{{selection}}", mode: .replace),
        SelectionPrompt(id: "simplify", label: "Simplify", body: "Simplify the following text so a busy reader gets it fast. Output only the simplified text.\n\n{{selection}}", mode: .replace),
        SelectionPrompt(id: "title", label: "Generate title", body: "Generate a short title (max 6 words) for the following text. Output only the title.\n\n{{selection}}", mode: .insert),
        SelectionPrompt(id: "outline", label: "Outline", body: "Turn the following text into a markdown outline.\n\n{{selection}}", mode: .insert),
        SelectionPrompt(id: "actions", label: "Action items", body: "Extract action items from the following text as markdown checkboxes.\n\n{{selection}}", mode: .insert),
    ]
}

public final class AIPromptsStore: @unchecked Sendable {
    private let file: URL
    private let lock = NSLock()

    public init(directory: URL) {
        self.file = directory.appendingPathComponent("ai-prompts.json")
    }

    public var prompts: [SelectionPrompt] {
        guard FileManager.default.fileExists(atPath: file.path),
              let data = try? Data(contentsOf: file),
              let stored = try? JSONDecoder().decode([SelectionPrompt].self, from: data),
              !stored.isEmpty else {
            return SelectionPrompts.defaults
        }
        return stored
    }

    public func save(_ prompt: SelectionPrompt) {
        lock.lock()
        defer { lock.unlock() }
        var all = prompts
        if let index = all.firstIndex(where: { $0.id == prompt.id }) {
            all[index] = prompt
        } else {
            all.append(prompt)
        }
        if let data = try? JSONEncoder().encode(all) {
            try? data.write(to: file, options: .atomic)
        }
    }

    public func remove(id: String) {
        lock.lock()
        defer { lock.unlock() }
        var all = prompts.filter { $0.id != id }
        if all.isEmpty { all = SelectionPrompts.defaults }
        if let data = try? JSONEncoder().encode(all) {
            try? data.write(to: file, options: .atomic)
        }
    }
}
