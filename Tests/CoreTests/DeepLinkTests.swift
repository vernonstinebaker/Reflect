import Testing
import Foundation
@testable import Reflect

@Suite("DeepLinkRouter")
struct DeepLinkRouterTests {
    @Test("parses all supported reflect:// URLs")
    func parsing() {
        #expect(DeepLinkRouter.parse(URL(string: "reflect://note?title=Roadmap")!) == .openNote(title: "Roadmap"))
        #expect(DeepLinkRouter.parse(URL(string: "reflect://today")!) == .openToday)
        #expect(DeepLinkRouter.parse(URL(string: "reflect://daily?append=hello%20world")!) == .appendToDaily(text: "hello world"))
        #expect(DeepLinkRouter.parse(URL(string: "reflect://new?title=Fresh&body=Line1%0ALine2")!) == .createNote(title: "Fresh", body: "Line1\nLine2"))
        #expect(DeepLinkRouter.parse(URL(string: "reflect://capture?url=https%3A%2F%2Fexample.com%2Fa&title=Page&text=snippet")!)
            == .capture(url: "https://example.com/a", title: "Page", selection: "snippet"))
    }

    @Test("non-reflect schemes are rejected")
    func foreignSchemes() {
        #expect(DeepLinkRouter.parse(URL(string: "https://example.com/note?title=x")!) == nil)
        #expect(DeepLinkRouter.parse(URL(string: "reflect://unknown")!) == nil)
    }

    @Test("inputs are trimmed and length-capped")
    func sanitization() {
        let long = String(repeating: "x", count: 10_000)
        guard case .openNote(let title)? = DeepLinkRouter.parse(URL(string: "reflect://note?title=\(long)")!) else {
            Issue.record("expected openNote")
            return
        }
        #expect(title.count <= 300)

        guard case .appendToDaily(let text)? = DeepLinkRouter.parse(URL(string: "reflect://daily?append=%20%20padded%20")!) else {
            Issue.record("expected appendToDaily")
            return
        }
        #expect(text == "padded")
    }
}

@Suite("AppState DeepLinks")
@MainActor
struct AppStateDeepLinkTests {
    private func makeAppState() throws -> (AppState, URL) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("reflect-deeplink-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let store = try GraphStore(folder: dir)
        return (AppState(store: store, searchIndex: SearchIndex(directory: dir)), dir)
    }

    @Test("openNote navigates to an existing note")
    func openNote() throws {
        let (state, dir) = try makeAppState()
        let note = try state.store.createNote(title: "Target", body: "x")
        state.handleDeepLink(.openNote(title: "target"))
        #expect(state.selectedPath == note.path)
        #expect(state.viewMode == .notes)
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("appendToDaily appends text to today's note")
    func appendDaily() throws {
        let (state, dir) = try makeAppState()
        state.openToday()
        let dailyPath = try #require(state.selectedPath)

        state.handleDeepLink(.appendToDaily(text: "captured thought"))
        let daily = try #require(state.store.note(path: dailyPath))
        #expect(daily.source.contains("captured thought"))
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("capture creates a link note and files it in today's daily")
    func capture() throws {
        let (state, dir) = try makeAppState()
        state.openToday()
        let dailyPath = try #require(state.selectedPath)

        state.handleDeepLink(.capture(url: "https://example.com/article", title: "An Article", selection: "some text"))
        let captureNote = try #require(state.store.resolve(title: "An Article"))
        #expect(captureNote.source.contains("https://example.com/article"))
        #expect(captureNote.source.contains("some text"))

        let daily = try #require(state.store.note(path: dailyPath))
        #expect(daily.source.contains("[[An Article]]"))
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("createNote makes a note with a body")
    func create() throws {
        let (state, dir) = try makeAppState()
        state.handleDeepLink(.createNote(title: "From Link", body: "body here"))
        let note = try #require(state.store.resolve(title: "From Link"))
        #expect(note.path == "notes/from-link.md")
        #expect(note.source.contains("body here"))
        #expect(state.selectedPath == note.path)
        try? FileManager.default.removeItem(at: dir)
    }
}

@Suite("WikiLinkURL")
struct WikiLinkURLTests {
    @Test("wiki links build percent-encoded reflect URLs")
    func buildsURL() throws {
        let url = try #require(DeepLinkRouter.wikiLinkURL(target: "Ada Lovelace"))
        #expect(url.absoluteString.contains("reflect://note"))
        #expect(DeepLinkRouter.parse(url) == .openNote(title: "Ada Lovelace"))
    }

    @Test("special characters survive the roundtrip")
    func specialChars() throws {
        let target = "C++ / Q3 (2026)"
        let url = try #require(DeepLinkRouter.wikiLinkURL(target: target))
        #expect(DeepLinkRouter.parse(url) == .openNote(title: target))
    }
}
