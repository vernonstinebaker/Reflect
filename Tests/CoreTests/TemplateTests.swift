import Testing
import Foundation
@testable import Reflect

@Suite("Templates")
@MainActor
struct TemplateTests {
    private func makeGraphWithTemplates() throws -> (GraphStore, URL) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("reflect-templates-\(UUID().uuidString)")
        let templates = dir.appendingPathComponent("templates", isDirectory: true)
        try FileManager.default.createDirectory(at: templates, withIntermediateDirectories: true)
        try "---\ntitle: Journal\n---\n\n## Morning\n\n- gratitude:\n- focus:\n".write(
            to: templates.appendingPathComponent("journal.md"), atomically: true, encoding: .utf8)
        try "# Meeting\n\n- Attendees:\n- Notes:\n".write(
            to: templates.appendingPathComponent("meeting.md"), atomically: true, encoding: .utf8)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return (try GraphStore(folder: dir), dir)
    }

    @Test("templates are discovered and named from frontmatter title or filename")
    func discovery() throws {
        let (store, dir) = try makeGraphWithTemplates()
        let names = TemplateStore.templateNames(from: store)
        #expect(names.contains("Journal"))
        #expect(names.contains("Meeting"))
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("template body is stripped of frontmatter for insertion")
    func bodyStripping() throws {
        let (store, dir) = try makeGraphWithTemplates()
        let journal = try #require(store.note(path: "templates/journal.md"))
        let body = TemplateStore.insertableBody(of: journal)
        #expect(body.contains("## Morning"))
        #expect(body.contains("title:") == false)
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("new note from template seeds H1 and body with a fresh id")
    func newNoteFromTemplate() throws {
        let (store, dir) = try makeGraphWithTemplates()
        let journal = try #require(store.note(path: "templates/journal.md"))
        let note = try TemplateStore.newNote(from: journal, title: "June 12", store: store)

        #expect(note.path == "notes/june-12.md")
        #expect(note.managed)
        #expect(note.source.contains("# June 12"))
        #expect(note.source.contains("## Morning"))
        #expect(note.source.contains("title: Journal") == false)
        #expect(note.id != journal.id)
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("inserting a template appends its body to an existing note")
    func insertIntoNote() throws {
        let (store, dir) = try makeGraphWithTemplates()
        let meeting = try #require(store.note(path: "templates/meeting.md"))
        let note = try store.createNote(title: "Standup", body: "existing line")
        try TemplateStore.insert(meeting, into: note, store: store)

        let updated = try #require(store.note(path: note.path))
        #expect(updated.source.contains("existing line"))
        #expect(updated.source.contains("## Meeting") == false) // H1 of template is dropped
        #expect(updated.source.contains("- Attendees:"))
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("templates are excluded from note surfaces")
    func excludedFromSurfaces() throws {
        let (store, dir) = try makeGraphWithTemplates()
        try store.createNote(title: "Real Note", body: "content")

        let state = AppState(store: store, searchIndex: SearchIndex(directory: dir))
        #expect(state.filteredNotes.contains { $0.title == "Real Note" })
        #expect(state.filteredNotes.contains { $0.isTemplate } == false)

        let palette = PaletteEngine.entries(query: "journal", store: store)
        #expect(palette.contains { $0.kind == .note } == false)
        try? FileManager.default.removeItem(at: dir)
    }
}
