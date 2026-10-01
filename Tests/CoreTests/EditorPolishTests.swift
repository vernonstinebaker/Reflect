import Testing
import Foundation
@testable import Reflect

@Suite("AutocompleteEngine")
@MainActor
struct AutocompleteEngineTests {
    private func makeGraph() throws -> GraphStore {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("reflect-ac-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let store = try GraphStore(folder: dir)
        try store.createNote(title: "Ada Lovelace", body: "pioneer")
        try store.createNote(title: "Ada Academy", body: "school")
        try store.createNote(title: "Unrelated", body: "nothing")
        try "---\nid: \(ULID.generate())\naliases: [Bob]\n---\n\n# Robert\n".write(
            to: dir.appendingPathComponent("notes/robert.md"), atomically: true, encoding: .utf8)
        try store.reload()
        return store
    }

    @Test("typing [[ opens suggestions from the trailing query")
    func triggerDetection() throws {
        let store = try makeGraph()
        #expect(AutocompleteEngine.query(in: "see [[ad") == "ad")
        #expect(AutocompleteEngine.query(in: "see [[Ada Lovelace]] done") == nil)
        #expect(AutocompleteEngine.query(in: "no marker here") == nil)
        #expect(AutocompleteEngine.query(in: "[[") == "")
        _ = store
    }

    @Test("entries match titles and aliases, ranked by prefix")
    func entries() throws {
        let store = try makeGraph()
        let forAda = AutocompleteEngine.entries(query: "ad", store: store)
        #expect(forAda.count == 2)
        #expect(forAda[0].title == "Ada Academy" || forAda[0].title == "Ada Lovelace")

        let forBob = AutocompleteEngine.entries(query: "bo", store: store)
        #expect(forBob.map(\.title).contains("Robert"))

        let forNothing = AutocompleteEngine.entries(query: "zzz", store: store)
        #expect(forNothing.isEmpty)
    }

    @Test("insertion completes the link with closing brackets")
    func insertion() {
        let before = "see [[ad"
        let result = AutocompleteEngine.insert(target: "Ada Lovelace", into: before)
        #expect(result == "see [[Ada Lovelace]]")
    }
}

@Suite("FindInNote")
struct FindInNoteTests {
    @Test("case-folded matching returns ordered ranges")
    func ranges() {
        let text = "Alpha beta ALPHA gamma beta"
        let ranges = FindInNote.ranges(of: "alpha", in: text)
        #expect(ranges.count == 2)
        let first = String(text[ranges[0]])
        #expect(first == "Alpha")
    }

    @Test("next wraps around")
    func wrapping() {
        let text = "one hit two hit three"
        #expect(FindInNote.next(current: 1, ranges: FindInNote.ranges(of: "hit", in: text)) == 0)
        #expect(FindInNote.next(current: 0, ranges: FindInNote.ranges(of: "hit", in: text)) == 1)
        #expect(FindInNote.next(current: 0, ranges: []) == nil)
    }
}

@Suite("InlineSegmenter")
struct InlineSegmenterTests {
    @Test("ordered runs cover the whole string with styles")
    func orderedRuns() {
        let runs = InlineSegmenter.runs(in: "a **bold** b *it* c `code` d [[Wiki]] e")
        let styles = runs.map(\.style)
        #expect(styles.contains(.bold))
        #expect(styles.contains(.italic))
        #expect(styles.contains(.code))
        #expect(styles.contains(.wikiLink))
        #expect(styles.contains(.plain))
        let joined = runs.map(\.text).joined()
        #expect(joined == "a bold b it c code d Wiki e")
    }

    @Test("markdown links flatten to text with url retained")
    func links() {
        let runs = InlineSegmenter.runs(in: "see [Docs](https://example.com) now")
        let link = runs.first { $0.style == .link(url: "https://example.com") }
        #expect(link?.text == "Docs")
    }

    @Test("code spans suppress inner markers")
    func codeSuppression() {
        let runs = InlineSegmenter.runs(in: "`not **bold**` yes **bold**")
        #expect(runs.first?.style == .code)
        #expect(runs.first?.text == "not **bold**")
        #expect(runs.last?.style == .bold)
    }
}

@Suite("AttachmentService")
@MainActor
struct AttachmentServiceTests {
    @Test("saving an attachment writes into assets and inserts markdown")
    func saveAndInsert() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("reflect-attach-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let store = try GraphStore(folder: dir)

        let data = Data([0x89, 0x50, 0x4E, 0x47])
        let (path, insertion) = try AttachmentService.save(
            data: data, suggestedName: "photo.png", store: store)
        #expect(path == "assets/photo.png")
        #expect(insertion == "![[photo.png]]")
        #expect(FileManager.default.fileExists(atPath: dir.appendingPathComponent("assets/photo.png").path))

        let note = try store.createNote(title: "With Pic", body: insertion)
        #expect(note.source.contains("![[photo.png]]"))
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("name collisions take a numeric suffix")
    func collisions() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("reflect-attach2-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let store = try GraphStore(folder: dir)
        _ = try AttachmentService.save(data: Data([1]), suggestedName: "a.png", store: store)
        let (second, _) = try AttachmentService.save(data: Data([2]), suggestedName: "a.png", store: store)
        #expect(second == "assets/a-2.png")
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("unsupported extensions are rejected")
    func rejectedExtensions() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("reflect-attach3-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let store = try GraphStore(folder: dir)
        #expect(throws: (any Error).self) {
            _ = try AttachmentService.save(data: Data([1]), suggestedName: "script.sh", store: store)
        }
        try? FileManager.default.removeItem(at: dir)
    }
}
