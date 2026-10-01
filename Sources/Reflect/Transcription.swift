import Foundation

public enum TranscriptionError: Error, Equatable {
    case unauthorized
    case rateLimited
    case httpStatus(Int)
    case badResponse
}

public struct TranscriptionClient: Sendable {
    public let apiKey: String
    public let model: String
    public let baseURL: URL
    public let language: String?
    public let prompt: String?
    public let omitPrompt: Bool
    private let session: URLSession

    public init(
        apiKey: String,
        model: String,
        baseURL: URL,
        language: String?,
        prompt: String?,
        session: URLSession? = nil,
        omitPrompt: Bool = false
    ) {
        self.apiKey = apiKey
        self.model = model
        self.baseURL = baseURL
        self.language = language
        self.prompt = prompt
        self.omitPrompt = omitPrompt
        if let session {
            self.session = session
        } else {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.timeoutIntervalForRequest = 300
            self.session = URLSession(configuration: configuration)
        }
    }

    public func transcribe(audioURL: URL) async throws -> String {
        let endpoint = baseURL.appendingPathComponent("v1/audio/transcriptions")
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")

        let boundary = "ReflectBoundary-\(UUID().uuidString)"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")

        var body = Data()
        func addField(_ name: String, _ value: String) {
            body.append("--\(boundary)\r\n".data(using: .utf8)!)
            body.append("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n".data(using: .utf8)!)
            body.append("\(value)\r\n".data(using: .utf8)!)
        }
        addField("model", model)
        if let language, !language.isEmpty {
            addField("language", language)
        }
        if let prompt, !prompt.isEmpty, !omitPrompt {
            addField("prompt", prompt)
        }
        let audioData = try Data(contentsOf: audioURL)
        let fileName = audioURL.lastPathComponent
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"file\"; filename=\"\(fileName)\"\r\n".data(using: .utf8)!)
        body.append("Content-Type: audio/m4a\r\n\r\n".data(using: .utf8)!)
        body.append(audioData)
        body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)
        request.httpBody = body

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw TranscriptionError.badResponse }
        switch http.statusCode {
        case 200: break
        case 401: throw TranscriptionError.unauthorized
        case 429: throw TranscriptionError.rateLimited
        default: throw TranscriptionError.httpStatus(http.statusCode)
        }
        guard let payload = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let text = payload["text"] as? String else {
            throw TranscriptionError.badResponse
        }
        return text
    }
}

public enum AudioMemo {
    public static func memoURL(in graphFolder: URL, at date: Date = Date()) -> URL {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd-HHmm"
        let name = "\(formatter.string(from: date))-\(Int(date.timeIntervalSince1970) % 60).m4a"
        let directory = graphFolder.appendingPathComponent(GraphPaths.audioMemosDir, isDirectory: true)
        return directory.appendingPathComponent(name)
    }

    @MainActor
    public static func insertTranscript(
        _ text: String,
        memoName: String,
        into daily: GraphNote,
        store: GraphStore
    ) throws {
        let split = Frontmatter.split(daily.source)
        var body = split.body
        let section = "\n## Voice memo — \(memoName)\n\n\(text.trimmingCharacters(in: .whitespacesAndNewlines))\n\n> audio-memos/\(memoName)\n"
        body += section
        let source = split.raw == nil ? body : "---\n\(split.raw!)\n---\n\n\(body)"
        try store.save(path: daily.path, source: source)
    }
}

public struct TranscriptionSettings: Codable, Sendable, Equatable {
    public var model: String
    public var language: String?

    public init(model: String = "whisper-1", language: String? = nil) {
        self.model = model
        self.language = language
    }
}

public final class TranscriptionSettingsStore: @unchecked Sendable {
    private static let key = "transcriptionSettings"

    public init() {}

    public var settings: TranscriptionSettings {
        get {
            guard let data = UserDefaults.standard.data(forKey: Self.key),
                  let decoded = try? JSONDecoder().decode(TranscriptionSettings.self, from: data) else {
                return TranscriptionSettings()
            }
            return decoded
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                UserDefaults.standard.set(data, forKey: Self.key)
            }
        }
    }
}
