import Testing
import Foundation
@testable import Reflect

@Suite("SearchIndex")
struct SearchIndexTests {
    private var tempDir: URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("ReflectSearchTests-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @MainActor
    private func makeStoreAndIndex() -> (NotesStore, SearchIndex) {
        let store = NotesStore(directory: tempDir)
        let index = SearchIndex(directory: tempDir)
        return (store, index)
    }

    @Test("Index a note and search by keyword")
    @MainActor
    func indexAndSearchKeyword() throws {
        let (store, index) = makeStoreAndIndex()
        let note = try store.createNote(title: "Swift Programming", content: "Swift is a fast and safe language")
        try index.index(note: note)

        let results = try index.search("swift", notes: store.allNotes)
        #expect(results.count == 1)
        #expect(results[0].note.id == note.id)
    }

    @Test("Search by phrase")
    @MainActor
    func searchByPhrase() throws {
        let (store, index) = makeStoreAndIndex()
        let note1 = try store.createNote(title: "Note One", content: "the quick brown fox")
        let note2 = try store.createNote(title: "Note Two", content: "lazy dogs sleep all day")
        try index.index(note: note1)
        try index.index(note: note2)

        let results = try index.search("quick brown fox", notes: store.allNotes)
        #expect(results.count == 1)
        #expect(results[0].note.id == note1.id)
    }

    @Test("Search returns empty for no matches")
    @MainActor
    func noMatches() throws {
        let (store, index) = makeStoreAndIndex()
        let note = try store.createNote(title: "Test", content: "hello world")
        try index.index(note: note)

        let results = try index.search("nonexistentterm", notes: store.allNotes)
        #expect(results.isEmpty)
    }

    @Test("Delete note from index")
    @MainActor
    func deleteFromIndex() throws {
        let (store, index) = makeStoreAndIndex()
        let note = try store.createNote(title: "Removable", content: "to be deleted")
        try index.index(note: note)

        var results = try index.search("removable", notes: store.allNotes)
        #expect(results.count == 1)

        try index.removeNote(id: note.id)
        results = try index.search("removable", notes: store.allNotes)
        #expect(results.isEmpty)
    }

    @Test("Update note in index")
    @MainActor
    func updateInIndex() throws {
        let (store, index) = makeStoreAndIndex()
        let note = try store.createNote(title: "Updatable", content: "original content")
        try index.index(note: note)

        try store.updateNote(id: note.id, content: "updated content with newterm")
        let updated = store.note(id: note.id)!
        try index.index(note: updated)

        let results = try index.search("newterm", notes: store.allNotes)
        #expect(results.count == 1)
    }

    @Test("Search is case-insensitive")
    @MainActor
    func caseInsensitive() throws {
        let (store, index) = makeStoreAndIndex()
        let note = try store.createNote(title: "Test", content: "Swift is GREAT")
        try index.index(note: note)

        let results = try index.search("swift", notes: store.allNotes)
        #expect(results.count == 1)
    }

    @Test("Multiple notes search returns all matches")
    @MainActor
    func multipleMatches() throws {
        let (store, index) = makeStoreAndIndex()
        let note1 = try store.createNote(title: "Swift A", content: "learning swift basics")
        let note2 = try store.createNote(title: "Swift B", content: "swift concurrency patterns")
        let note3 = try store.createNote(title: "Python", content: "python scripting")
        try index.index(note: note1)
        try index.index(note: note2)
        try index.index(note: note3)

        let results = try index.search("swift", notes: store.allNotes)
        #expect(results.count == 2)
    }

    @Test("Search index persists across instances")
    @MainActor
    func persistence() throws {
        let dir = tempDir
        let store1 = NotesStore(directory: dir)
        let index1 = SearchIndex(directory: dir)
        let note = try store1.createNote(title: "Persisted", content: "survives index reload")
        try index1.index(note: note)

        let store2 = NotesStore(directory: dir)
        let index2 = SearchIndex(directory: dir)
        let results = try index2.search("persisted", notes: store2.allNotes)
        #expect(results.count == 1)
    }
}
