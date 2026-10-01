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
    private func makeStoreAndIndex() throws -> (GraphStore, SearchIndex) {
        let store = try GraphStore(folder: tempDir)
        let index = SearchIndex(directory: tempDir)
        return (store, index)
    }

    @Test("Index a note and search by keyword")
    @MainActor
    func indexAndSearchKeyword() throws {
        let (store, index) = try makeStoreAndIndex()
        let note = try store.createNote(title: "Swift Programming", body: "Swift is a fast and safe language")
        try index.index(note: note)

        let results = try index.search("swift", notes: store.notes)
        #expect(results.count == 1)
        #expect(results[0].note.id == note.id)
    }

    @Test("Search by phrase")
    @MainActor
    func searchByPhrase() throws {
        let (store, index) = try makeStoreAndIndex()
        let note1 = try store.createNote(title: "Note One", body: "the quick brown fox")
        let note2 = try store.createNote(title: "Note Two", body: "lazy dogs sleep all day")
        try index.index(note: note1)
        try index.index(note: note2)

        let results = try index.search("quick brown fox", notes: store.notes)
        #expect(results.count == 1)
        #expect(results[0].note.id == note1.id)
    }

    @Test("Search returns empty for no matches")
    @MainActor
    func noMatches() throws {
        let (store, index) = try makeStoreAndIndex()
        let note = try store.createNote(title: "Test", body: "hello world")
        try index.index(note: note)

        let results = try index.search("nonexistentterm", notes: store.notes)
        #expect(results.isEmpty)
    }

    @Test("Delete note from index")
    @MainActor
    func deleteFromIndex() throws {
        let (store, index) = try makeStoreAndIndex()
        let note = try store.createNote(title: "Removable", body: "to be deleted")
        try index.index(note: note)

        var results = try index.search("removable", notes: store.notes)
        #expect(results.count == 1)

        try index.removeNote(id: note.id)
        results = try index.search("removable", notes: store.notes)
        #expect(results.isEmpty)
    }

    @Test("Update note in index")
    @MainActor
    func updateInIndex() throws {
        let (store, index) = try makeStoreAndIndex()
        let note = try store.createNote(title: "Updatable", body: "original content")
        try index.index(note: note)

        try store.saveBody(path: note.path, body: "# Updatable\n\nupdated content with newterm\n")
        let updated = try #require(store.note(id: note.id))
        try index.index(note: updated)

        let results = try index.search("newterm", notes: store.notes)
        #expect(results.count == 1)
    }

    @Test("Search is case-insensitive")
    @MainActor
    func caseInsensitive() throws {
        let (store, index) = try makeStoreAndIndex()
        let note = try store.createNote(title: "Test", body: "Swift is GREAT")
        try index.index(note: note)

        let results = try index.search("swift", notes: store.notes)
        #expect(results.count == 1)
    }

    @Test("Multiple notes search returns all matches")
    @MainActor
    func multipleMatches() throws {
        let (store, index) = try makeStoreAndIndex()
        let note1 = try store.createNote(title: "Swift A", body: "learning swift basics")
        let note2 = try store.createNote(title: "Swift B", body: "swift concurrency patterns")
        let note3 = try store.createNote(title: "Python", body: "python scripting")
        try index.index(note: note1)
        try index.index(note: note2)
        try index.index(note: note3)

        let results = try index.search("swift", notes: store.notes)
        #expect(results.count == 2)
    }

    @Test("Search index persists across instances")
    @MainActor
    func persistence() throws {
        let dir = tempDir
        let store1 = try GraphStore(folder: dir)
        let index1 = SearchIndex(directory: dir)
        let note = try store1.createNote(title: "Persisted", body: "survives index reload")
        try index1.index(note: note)

        let store2 = try GraphStore(folder: dir)
        let index2 = SearchIndex(directory: dir)
        let results = try index2.search("persisted", notes: store2.notes)
        #expect(results.count == 1)
    }
}
