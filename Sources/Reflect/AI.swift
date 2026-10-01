import Foundation

// MARK: - Catalog

public struct AIModelOption: Sendable, Equatable, Identifiable {
    public let id: String
    public let label: String
    public let contextWindow: Int

    public init(id: String, label: String, contextWindow: Int) {
        self.id = id
        self.label = label
        self.contextWindow = contextWindow
    }
}

public struct AICatalog: Sendable, Equatable, Identifiable {
    public let id: String
    public let label: String
    public let models: [AIModelOption]
    public var defaultModel: AIModelOption { models[0] }
}

public enum AIProviderID: String, Sendable, CaseIterable {
    case openai
    case anthropic
    case google
    case openrouter
    case openaiCompatible = "openai-compatible"
}

public enum AIProviderCatalog {
    public static let openai = AICatalog(id: "openai", label: "OpenAI", models: [
        AIModelOption(id: "gpt-6-astra", label: "GPT-6 Astra", contextWindow: 1_000_000),
        AIModelOption(id: "gpt-6.1-sol", label: "GPT-6.1 Sol", contextWindow: 1_000_000),
        AIModelOption(id: "gpt-6-luna", label: "GPT-6 Luna", contextWindow: 1_000_000),
        AIModelOption(id: "gpt-5.6-sol", label: "GPT-5.6 Sol", contextWindow: 1_000_000),
        AIModelOption(id: "gpt-5.4", label: "GPT-5.4", contextWindow: 1_000_000),
        AIModelOption(id: "gpt-5.4-mini", label: "GPT-5.4 mini", contextWindow: 400_000),
    ])

    public static let anthropic = AICatalog(id: "anthropic", label: "Anthropic", models: [
        AIModelOption(id: "claude-fable-5-1", label: "Claude Fable 5.1", contextWindow: 1_000_000),
        AIModelOption(id: "claude-opus-5-5", label: "Claude Opus 5.5", contextWindow: 1_000_000),
        AIModelOption(id: "claude-fable-5", label: "Claude Fable 5", contextWindow: 1_000_000),
        AIModelOption(id: "claude-sonnet-5-5", label: "Claude Sonnet 5.5", contextWindow: 1_000_000),
        AIModelOption(id: "claude-haiku-4-5", label: "Claude Haiku 4.5", contextWindow: 200_000),
    ])

    public static let google = AICatalog(id: "google", label: "Google", models: [
        AIModelOption(id: "gemini-pro-latest", label: "Gemini Pro Latest", contextWindow: 1_000_000),
        AIModelOption(id: "gemini-flash-latest", label: "Gemini Flash Latest", contextWindow: 1_000_000),
        AIModelOption(id: "gemini-2.5-pro", label: "Gemini 2.5 Pro", contextWindow: 1_000_000),
    ])

    public static let openrouter = AICatalog(id: "openrouter", label: "OpenRouter", models: [
        AIModelOption(id: "openai/gpt-5.6-sol", label: "GPT-5.6 Sol", contextWindow: 1_000_000),
        AIModelOption(id: "anthropic/claude-sonnet-5-5", label: "Claude Sonnet 5.5", contextWindow: 1_000_000),
        AIModelOption(id: "google/gemini-pro-latest", label: "Gemini Pro Latest", contextWindow: 1_000_000),
    ])

    public static let openaiCompatible = AICatalog(id: "openai-compatible", label: "OpenAI-compatible", models: [
        AIModelOption(id: "custom", label: "Custom model", contextWindow: 128_000),
    ])

    public static let all: [AICatalog] = [openai, anthropic, google, openrouter, openaiCompatible]

    public static func catalog(for id: String) -> AICatalog? {
        all.first { $0.id == id }
    }
}

// MARK: - Chat client

public enum AIError: Error, Equatable {
    case unauthorized
    case rateLimited
    case httpStatus(Int)
    case badResponse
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

public struct ChatCitation: Sendable, Equatable, Identifiable {
    public let id: Int
    public let path: String
    public let title: String
}

public enum ChatContext {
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
