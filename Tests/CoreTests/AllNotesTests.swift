import Testing
import Foundation
@testable import Reflect

@Suite("AllNotesModel")
@MainActor
struct AllNotesModelTests {
    private func makeGraph() throws -> (GraphStore, URL) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("reflect-allnotes-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return (try GraphStore(folder: dir), dir)
    }

    @Test("row model derives snippet, tags, and title")
    func rowModel() throws {
        let (store, dir) = try makeGraph()
        try store.createNote(title: "Meeting", body: "#work discussed budgets and timelines in detail")
        let note = try #require(store.notes.first)

        let row = AllNotesRow(note: note)
        #expect(row.title == "Meeting")
        #expect(row.snippet.contains("discussed budgets"))
        #expect(row.snippet.contains("# Meeting") == false)
        #expect(row.tags.contains("work"))
        #expect(row.path == note.path)
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("query and tag filtering applies to rows")
    func filtering() throws {
        let (store, dir) = try makeGraph()
        try store.createNote(title: "Alpha", body: "has #kotlin")
        try store.createNote(title: "Beta", body: "has #swift and kotlin hints")

        let state = AppState(store: store, searchIndex: SearchIndex(directory: dir))
        #expect(state.filteredNotes.count == 2)

        state.searchQuery = "kotlin"
        #expect(state.filteredNotes.count == 2)

        state.searchQuery = ""
        state.selectedTag = "swift"
        #expect(state.filteredNotes.count == 1)
        #expect(state.filteredNotes.first?.title == "Beta")
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("multi-select delete removes several notes")
    func multiDelete() throws {
        let (store, dir) = try makeGraph()
        let a = try store.createNote(title: "A")
        let b = try store.createNote(title: "B")
        let c = try store.createNote(title: "C")

        let state = AppState(store: store, searchIndex: SearchIndex(directory: dir))
        state.deleteNotes(paths: [a.path, b.path])
        #expect(store.notes.count == 1)
        #expect(store.notes.first?.path == c.path)
        try? FileManager.default.removeItem(at: dir)
    }
}

@Suite("Pinned")
@MainActor
struct PinnedTests {
    private func makeGraph() throws -> (GraphStore, URL) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("reflect-pinned-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return (try GraphStore(folder: dir), dir)
    }

    @Test("pin and unpin write frontmatter")
    func pinRoundtrip() throws {
        let (store, dir) = try makeGraph()
        let note = try store.createNote(title: "Pinnable")
        #expect(note.pinned == .unpinned)

        try store.pin(path: note.path, pinned: .pinned)
        #expect(store.note(path: note.path)?.pinned.isPinned == true)
        let source = try String(contentsOf: dir.appendingPathComponent("notes/pinnable.md"), encoding: .utf8)
        #expect(source.contains("pinned: true"))

        try store.pin(path: note.path, pinned: .unpinned)
        #expect(store.note(path: note.path)?.pinned == .unpinned)
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("explicit pin order sorts the pinned shelf")
    func pinOrdering() throws {
        let (store, dir) = try makeGraph()
        let a = try store.createNote(title: "First")
        let b = try store.createNote(title: "Second")
        let c = try store.createNote(title: "Third")
        try store.pin(path: c.path, pinned: .ordered(0))
        try store.pin(path: a.path, pinned: .ordered(1))
        try store.pin(path: b.path, pinned: .pinned)

        let state = AppState(store: store, searchIndex: SearchIndex(directory: dir))
        let pinned = state.pinnedNotes
        #expect(pinned.map(\.title) == ["Third", "First", "Second"])
        try? FileManager.default.removeItem(at: dir)
    }
}
