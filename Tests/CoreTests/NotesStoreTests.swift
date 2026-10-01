import Testing
import Foundation
@testable import Reflect

@Suite("NotesStore")
struct NotesStoreTests {
    private var tempDir: URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("ReflectTests-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @MainActor
    private func makeStore() -> NotesStore {
        NotesStore(directory: tempDir)
    }

    @Test("Create note with title and content")
    @MainActor
    func createNote() throws {
        let s = makeStore()
        let note = try s.createNote(title: "My First Note", content: "Hello world")
        #expect(note.title == "My First Note")
        #expect(note.content == "Hello world")
        #expect(note.id != "")
    }

    @Test("Read note by ID")
    @MainActor
    func readNote() throws {
        let s = makeStore()
        let created = try s.createNote(title: "Test Note", content: "Content here")
        let loaded = s.note(id: created.id)
        #expect(loaded?.title == "Test Note")
        #expect(loaded?.content == "Content here")
    }

    @Test("Read non-existent note returns nil")
    @MainActor
    func readNonExistentNote() throws {
        let s = makeStore()
        let loaded = s.note(id: "nonexistent-id")
        #expect(loaded == nil)
    }

    @Test("Update note title and content")
    @MainActor
    func updateNote() throws {
        let s = makeStore()
        let created = try s.createNote(title: "Original", content: "Original content")
        try s.updateNote(id: created.id, title: "Updated", content: "Updated content")
        let loaded = s.note(id: created.id)
        #expect(loaded?.title == "Updated")
        #expect(loaded?.content == "Updated content")
    }

    @Test("Delete note removes it from store")
    @MainActor
    func deleteNote() throws {
        let s = makeStore()
        let created = try s.createNote(title: "To Delete", content: "Will be gone")
        try s.deleteNote(id: created.id)
        let loaded = s.note(id: created.id)
        #expect(loaded == nil)
    }

    @Test("List all notes")
    @MainActor
    func listNotes() throws {
        let s = makeStore()
        _ = try s.createNote(title: "Note A", content: "A")
        _ = try s.createNote(title: "Note B", content: "B")
        _ = try s.createNote(title: "Note C", content: "C")
        let all = s.allNotes
        #expect(all.count == 3)
        let titles = Set(all.map(\.title))
        #expect(titles == Set(["Note A", "Note B", "Note C"]))
    }

    @Test("Note persists across store instances (round-trip via FileWrapper)")
    @MainActor
    func persistence() throws {
        let dir = tempDir
        let s1 = NotesStore(directory: dir)
        let created = try s1.createNote(title: "Persistent", content: "Survives reload")

        let s2 = NotesStore(directory: dir)
        let loaded = s2.note(id: created.id)
        #expect(loaded?.title == "Persistent")
        #expect(loaded?.content == "Survives reload")
    }

    @Test("Note has creation and modification timestamps")
    @MainActor
    func timestamps() throws {
        let s = makeStore()
        let before = Date()
        let created = try s.createNote(title: "Timed", content: "x")
        let after = Date()
        #expect(created.createdAt >= before)
        #expect(created.createdAt <= after)
        #expect(created.modifiedAt >= before)
        #expect(created.modifiedAt <= after)
    }
}
