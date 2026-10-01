import Testing
import Foundation
@testable import Reflect

@Suite("GraphStore")
@MainActor
struct GraphStoreTests {
    private func makeFolder() -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("reflect-graph-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test("loading an empty folder yields an empty graph")
    func emptyGraph() throws {
        let store = try GraphStore(folder: makeFolder())
        #expect(store.notes.isEmpty)
    }

    @Test("missing folder throws")
    func missingFolder() {
        #expect(throws: (any Error).self) {
            _ = try GraphStore(folder: FileManager.default.temporaryDirectory
                .appendingPathComponent("reflect-missing-\(UUID().uuidString)"))
        }
    }

    @Test("createNote writes id frontmatter and H1 at the slug path")
    func createNote() throws {
        let folder = makeFolder()
        let store = try GraphStore(folder: folder)
        let note = try store.createNote(title: "Meeting Notes")
        #expect(note.path == "notes/meeting-notes.md")
        #expect(note.managed)
        let fileURL = folder.appendingPathComponent("notes/meeting-notes.md")
        let source = try String(contentsOf: fileURL, encoding: .utf8)
        #expect(source.contains("id:"))
        #expect(source.contains("# Meeting Notes"))
        #expect(store.notes.count == 1)
    }

    @Test("title collisions take -2, -3 suffixes")
    func collision() throws {
        let store = try GraphStore(folder: makeFolder())
        let a = try store.createNote(title: "Meeting Notes")
        let b = try store.createNote(title: "Meeting Notes")
        let c = try store.createNote(title: "Meeting Notes")
        #expect(a.path == "notes/meeting-notes.md")
        #expect(b.path == "notes/meeting-notes-2.md")
        #expect(c.path == "notes/meeting-notes-3.md")
        #expect(store.notes.count == 3)
    }

    @Test("ensureDaily is idempotent per date and distinct across dates")
    func daily() throws {
        let folder = makeFolder()
        let store = try GraphStore(folder: folder)
        var day = DateComponents()
        day.year = 2026; day.month = 6; day.day = 12
        let date = Calendar.current.date(from: day)!
        let first = try store.ensureDaily(date: date)
        let second = try store.ensureDaily(date: date)
        #expect(first.path == "daily/2026-06-12.md")
        #expect(first.id == second.id)
        var next = DateComponents()
        next.year = 2026; next.month = 6; next.day = 13
        let other = try store.ensureDaily(date: Calendar.current.date(from: next)!)
        #expect(other.path == "daily/2026-06-13.md")
        #expect(other.id != first.id)
        #expect(first.isDaily)
        #expect(!first.managed)
    }

    @Test("save writes through and updates the store")
    func save() throws {
        let folder = makeFolder()
        let store = try GraphStore(folder: folder)
        let note = try store.createNote(title: "Draft")
        try store.save(path: note.path, source: note.source + "\nMore content\n")
        let fileURL = folder.appendingPathComponent("notes/draft.md")
        #expect(try String(contentsOf: fileURL, encoding: .utf8).contains("More content"))
        #expect(store.note(path: note.path)?.source.contains("More content") == true)
    }

    @Test("retitle renames a managed note and keeps the old title resolving via alias")
    func retitleManaged() throws {
        let store = try GraphStore(folder: makeFolder())
        let note = try store.createNote(title: "Old Title")
        try store.retitle(path: note.path, to: "New Title")
        #expect(store.note(path: "notes/old-title.md") == nil)
        let renamed = store.note(path: "notes/new-title.md")
        #expect(renamed != nil)
        #expect(renamed?.title == "New Title")
        #expect(store.resolve(title: "Old Title")?.path == "notes/new-title.md")
        let fileURL = store.folder.appendingPathComponent("notes/new-title.md")
        #expect(try String(contentsOf: fileURL, encoding: .utf8).contains("# New Title"))
    }

    @Test("adopted notes keep their path and gain the old title as alias on retitle")
    func adoptedRetitle() throws {
        let folder = makeFolder()
        let root = folder.appendingPathComponent("adopted.md")
        try "# Adopted\n\nOriginal body\n".write(to: root, atomically: true, encoding: .utf8)
        let store = try GraphStore(folder: folder)
        let note = try #require(store.note(path: "adopted.md"))
        #expect(!note.managed)
        try store.retitle(path: "adopted.md", to: "Renamed")
        #expect(FileManager.default.fileExists(atPath: root.path))
        let after = try #require(store.note(path: "adopted.md"))
        #expect(after.title == "Renamed")
        #expect(after.aliases.contains("Adopted"))
        #expect(store.resolve(title: "Adopted")?.path == "adopted.md")
    }

    @Test("nested folders load as adopted notes")
    func nestedNotes() throws {
        let folder = makeFolder()
        let sub = folder.appendingPathComponent("projects", isDirectory: true)
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        try "# Deep Note\n".write(to: sub.appendingPathComponent("deep.md"), atomically: true, encoding: .utf8)
        let store = try GraphStore(folder: folder)
        #expect(store.note(path: "projects/deep.md")?.title == "Deep Note")
    }

    @Test("assets and audio-memos are never notes")
    func reservedTrees() throws {
        let folder = makeFolder()
        for (dir, file) in [("assets", "pic.md"), ("audio-memos", "memo.md")] {
            let d = folder.appendingPathComponent(dir, isDirectory: true)
            try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
            try "x".write(to: d.appendingPathComponent(file), atomically: true, encoding: .utf8)
        }
        let store = try GraphStore(folder: folder)
        #expect(store.notes.isEmpty)
    }

    @Test("templates are indexed but flagged")
    func templates() throws {
        let folder = makeFolder()
        let d = folder.appendingPathComponent("templates", isDirectory: true)
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        try "# Journal\n".write(to: d.appendingPathComponent("journal.md"), atomically: true, encoding: .utf8)
        let store = try GraphStore(folder: folder)
        let template = try #require(store.note(path: "templates/journal.md"))
        #expect(template.isTemplate)
        #expect(!template.isTemplate == false)
    }

    @Test("external edits appear after reload")
    func externalEdit() throws {
        let folder = makeFolder()
        let store = try GraphStore(folder: folder)
        let note = try store.createNote(title: "Watched")
        let fileURL = folder.appendingPathComponent("notes/watched.md")
        try "# Watched\n\nEdited outside\n".write(to: fileURL, atomically: true, encoding: .utf8)
        try store.reload()
        #expect(store.note(path: note.path)?.source.contains("Edited outside") == true)
    }

    @Test("resolve matches titles and aliases case-insensitively")
    func resolve() throws {
        let folder = makeFolder()
        let root = folder.appendingPathComponent("person.md")
        try "---\naliases: [Bob]\n---\n\n# Robert\n".write(to: root, atomically: true, encoding: .utf8)
        let store = try GraphStore(folder: folder)
        #expect(store.resolve(title: "robert")?.path == "person.md")
        #expect(store.resolve(title: "  ROBERT ")?.path == "person.md")
        #expect(store.resolve(title: "bob")?.path == "person.md")
        #expect(store.resolve(title: "nobody") == nil)
    }

    @Test("delete moves the note to the OS trash")
    func deleteToTrash() throws {
        let folder = makeFolder()
        let store = try GraphStore(folder: folder)
        let note = try store.createNote(title: "Doomed")
        let trashedURL = try store.deleteNote(path: note.path)
        let doomedURL = store.folder.appendingPathComponent("notes/doomed.md")
        #expect(store.note(path: note.path) == nil)
        #expect(!FileManager.default.fileExists(atPath: doomedURL.path))
        #expect(FileManager.default.fileExists(atPath: trashedURL.path))
        try? FileManager.default.removeItem(at: trashedURL)
    }

    @Test("editing a note does not reorder the list until reload")
    func stableOrdering() throws {
        let folder = makeFolder()
        let store = try GraphStore(folder: folder)
        _ = try store.createNote(title: "Alpha")
        _ = try store.createNote(title: "Beta")
        #expect(store.notes.map(\.title) == ["Beta", "Alpha"])

        let alpha = try #require(store.note(path: "notes/alpha.md"))
        try store.saveBody(path: alpha.path, body: "# Alpha\n\nedited body\n")
        #expect(store.notes.map(\.title) == ["Beta", "Alpha"], "edits must not reshuffle")

        try store.reload()
        #expect(store.notes.map(\.title).first == "Alpha", "reload re-sorts by recency")
        try? FileManager.default.removeItem(at: folder)
    }

    @Test("private and pinned flags load from frontmatter")
    func flags() throws {
        let folder = makeFolder()
        let root = folder.appendingPathComponent("notes", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try "---\nid: abc\nprivate: true\npinned: true\n---\n\n# Secret\n".write(
            to: root.appendingPathComponent("secret.md"), atomically: true, encoding: .utf8)
        let store = try GraphStore(folder: folder)
        let note = try #require(store.note(path: "notes/secret.md"))
        #expect(note.isPrivate)
        #expect(note.pinned == .pinned)
    }
}
