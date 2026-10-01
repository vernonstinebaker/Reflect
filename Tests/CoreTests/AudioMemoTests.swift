import Testing
import Foundation
@testable import Reflect

@Suite("Transcription", .serialized)
struct TranscriptionTests {
    @Test("multipart request carries model, language, and audio file")
    func multipartRequest() async throws {
        let path = "/v1/audio/transcriptions"
        MockURLProtocol.setHandler(path: path) { _ in
            .init(status: 200, body: Data(#"{"text":"the meeting note text"}"#.utf8))
        }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MockURLProtocol.self]

        let audioFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("memo-\(UUID().uuidString).m4a")
        try Data([0x00, 0x01, 0x02]).write(to: audioFile)

        let client = TranscriptionClient(
            apiKey: "sk-t",
            model: "whisper-1",
            baseURL: URL(string: "https://api.example.com")!,
            language: "en",
            prompt: "Names: Ada",
            session: URLSession(configuration: configuration)
        )
        let text = try await client.transcribe(audioURL: audioFile)
        #expect(text == "the meeting note text")

        let request = try #require(MockURLProtocol.lastRequest(path: path))
        #expect(request.url?.path == path)
        let body = String(data: MockURLProtocol.lastBody(path: path) ?? Data(), encoding: .utf8) ?? ""
        #expect(body.contains("name=\"model\""))
        #expect(body.contains("whisper-1"))
        #expect(body.contains("name=\"language\""))
        #expect(body.contains("en"))
        #expect(body.contains("name=\"prompt\""))
        #expect(body.contains("Names: Ada"))
        #expect(body.contains("name=\"file\""))
        #expect(body.contains("filename=\""))
    }

    @Test("prompt hint is omitted when the daily note is private")
    func privateGuardOmitsPrompt() async throws {
        let path = "/v1/audio/transcriptions-private"
        MockURLProtocol.setHandler(path: path) { _ in
            .init(status: 200, body: Data(#"{"text":"ok"}"#.utf8))
        }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MockURLProtocol.self]
        let audioFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("memo-\(UUID().uuidString).m4a")
        try Data().write(to: audioFile)

        let client = TranscriptionClient(
            apiKey: "sk-t",
            model: "whisper-1",
            baseURL: URL(string: "https://api.example.com")!,
            language: nil,
            prompt: "hint derived from note content",
            session: URLSession(configuration: configuration),
            omitPrompt: true
        )
        _ = try await client.transcribe(audioURL: audioFile)
        let body = String(data: MockURLProtocol.lastBody(path: path) ?? Data(), encoding: .utf8) ?? ""
        #expect(body.contains("name=\"prompt\"") == false)
        #expect(body.contains("hint derived") == false)
    }

    @Test("401 surfaces an unauthorized error")
    func unauthorized() async throws {
        let path = "/401/v1/audio/transcriptions"
        MockURLProtocol.setHandler(path: path) { _ in .init(status: 401, body: Data()) }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MockURLProtocol.self]
        let client = TranscriptionClient(
            apiKey: "sk-t",
            model: "whisper-1",
            baseURL: URL(string: "https://api.example.com/401")!,
            language: nil,
            prompt: nil,
            session: URLSession(configuration: configuration)
        )
        let audioFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("memo-401-\(UUID().uuidString).m4a")
        try Data([0x00]).write(to: audioFile)
        do {
            _ = try await client.transcribe(audioURL: audioFile)
            Issue.record("expected an error")
        } catch let error as TranscriptionError {
            #expect(error == .unauthorized)
        }
        try? FileManager.default.removeItem(at: audioFile)
    }
}

@Suite("AudioMemo")
@MainActor
struct AudioMemoTests {
    private func makeGraph() throws -> (GraphStore, URL) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("reflect-audio-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return (try GraphStore(folder: dir), dir)
    }

    @Test("memo paths land in audio-memos with timestamped names")
    func memoPath() throws {
        let (store, dir) = try makeGraph()
        var day = DateComponents()
        day.year = 2026; day.month = 6; day.day = 12; day.hour = 14; day.minute = 30
        let date = Calendar.current.date(from: day)!
        let url = AudioMemo.memoURL(in: dir, at: date)
        #expect(url.path.hasPrefix(dir.appendingPathComponent("audio-memos/").path))
        #expect(url.pathExtension == "m4a")
        #expect(url.deletingPathExtension().lastPathComponent.hasPrefix("2026-06-12-1430"))
        _ = store
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("transcript is appended to the daily note with a heading and memo link")
    func insertTranscript() throws {
        let (store, dir) = try makeGraph()
        let daily = try store.ensureDaily(date: Date())
        try AudioMemo.insertTranscript(
            "Discussed the roadmap.",
            memoName: "2026-06-12-1430.m4a",
            into: daily,
            store: store
        )
        let updated = try #require(store.note(path: daily.path))
        #expect(updated.source.contains("## Voice memo"))
        #expect(updated.source.contains("Discussed the roadmap."))
        #expect(updated.source.contains("audio-memos/2026-06-12-1430.m4a"))
        try? FileManager.default.removeItem(at: dir)
    }
}
