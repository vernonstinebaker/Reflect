import Testing
import Foundation
@testable import Reflect

@Suite("AppState")
@MainActor
struct AppStateTests {
    private func makeAppState() throws -> (AppState, URL) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("reflect-appstate-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let store = try GraphStore(folder: dir)
        let state = AppState(store: store, searchIndex: SearchIndex(directory: dir))
        return (state, dir)
    }

    @Test("createNote writes a file with id frontmatter and H1")
    func createNote() throws {
        let (state, dir) = try makeAppState()
        state.createNote()
        let path = try #require(state.selectedPath)
        #expect(path == "notes/untitled.md")
        let fileURL = dir.appendingPathComponent(path)
        let source = try String(contentsOf: fileURL, encoding: .utf8)
        #expect(source.contains("id:"))
        #expect(source.contains("# Untitled"))
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("saveBody persists the edited text to the file")
    func saveBody() async throws {
        let (state, dir) = try makeAppState()
        state.createNote()
        let path = try #require(state.selectedPath)

        state.saveDebounce = .milliseconds(1)
        state.saveBody(path: path, body: "# Untitled\n\nThe edited body text\n")
        await state.flushPendingSaves()

        let fileURL = dir.appendingPathComponent(path)
        let source = try String(contentsOf: fileURL, encoding: .utf8)
        #expect(source.contains("The edited body text"))
        #expect(state.errorMessage == nil)
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("typing a new H1 renames the managed note and updates the selection")
    func birthRename() async throws {
        let (state, dir) = try makeAppState()
        state.createNote()
        let oldPath = try #require(state.selectedPath)
        let noteID = state.selectedNote?.id

        state.saveDebounce = .milliseconds(1)
        state.saveBody(path: oldPath, body: "# Real Title\n\nhello\n")
        await state.flushPendingSaves()

        #expect(state.selectedPath == "notes/real-title.md")
        let oldURL = dir.appendingPathComponent(oldPath)
        let newURL = dir.appendingPathComponent("notes/real-title.md")
        #expect(!FileManager.default.fileExists(atPath: oldURL.path))
        #expect(FileManager.default.fileExists(atPath: newURL.path))
        // The placeholder title does not become an alias.
        #expect(state.store.resolve(title: "Untitled") == nil)
        // The note keeps its durable identity.
        #expect(state.store.note(id: noteID ?? "")?.path == "notes/real-title.md")
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("retitle renames and records the old title as an alias")
    func retitle() throws {
        let (state, dir) = try makeAppState()
        let note = try state.store.createNote(title: "Original", body: "body")
        let id = note.id
        state.selectedPath = note.path

        state.retitle(path: note.path, to: "Renamed Note")
        #expect(state.selectedPath == "notes/renamed-note.md")
        #expect(state.store.resolve(title: "Original")?.path == "notes/renamed-note.md")
        #expect(state.store.note(id: id)?.title == "Renamed Note")
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("delete removes the note from store and index")
    func delete() async throws {
        let (state, dir) = try makeAppState()
        state.createNote()
        let path = try #require(state.selectedPath)

        state.saveDebounce = .milliseconds(1)
        state.saveBody(path: path, body: "# Untitled\n\nsearchable words\n")
        await state.flushPendingSaves()
        state.deleteNote(path: state.selectedPath ?? path)
        #expect(state.selectedPath == nil)
        #expect(state.store.notes.isEmpty)
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("daily navigation creates and opens per-date files")
    func dailyNavigation() throws {
        let (state, dir) = try makeAppState()
        state.openToday()
        let today = state.selectedDate
        #expect(try GraphPaths.dailyPath(Self.iso(today)) == state.selectedPath)

        state.previousDay()
        #expect(state.selectedDate == Calendar.current.date(byAdding: .day, value: -1, to: today))
        #expect(try GraphPaths.dailyPath(Self.iso(state.selectedDate)) == state.selectedPath)
        let dailyURL = dir.appendingPathComponent(state.selectedPath ?? "")
        #expect(FileManager.default.fileExists(atPath: dailyURL.path))

        state.nextDay()
        state.nextDay()
        #expect(state.selectedDate == Calendar.current.date(byAdding: .day, value: 1, to: today))
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("reindex at launch makes on-disk notes searchable")
    func launchReindex() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("reflect-reindex-\(UUID().uuidString)")
        let notesDir = dir.appendingPathComponent("notes", isDirectory: true)
        try FileManager.default.createDirectory(at: notesDir, withIntermediateDirectories: true)
        let source = "---\nid: \(ULID.generate())\n---\n\n# Physics\n\nquantum entanglement explained\n"
        try source.write(to: notesDir.appendingPathComponent("physics.md"), atomically: true, encoding: .utf8)

        let store = try GraphStore(folder: dir)
        let state = AppState(store: store, searchIndex: SearchIndex(directory: dir))
        state.searchQuery = "entanglement"
        let results = state.searchResults
        #expect(results.count == 1)
        #expect(results[0].snippet.contains("entanglement"))
        try? FileManager.default.removeItem(at: dir)
    }

    private static func iso(_ date: Date) -> String {
        let components = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", components.year!, components.month!, components.day!)
    }
}


@Suite("AppState Links & Watching")
@MainActor
struct AppStateLinkTests {
    @Test("openOrCreateLink creates unresolved links and navigates")
    func openOrCreateLink() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("reflect-links-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let store = try GraphStore(folder: dir)
        let state = AppState(store: store, searchIndex: SearchIndex(directory: dir))

        state.openOrCreateLink(target: "Ghost Topic")
        #expect(state.selectedPath == "notes/ghost-topic.md")
        #expect(FileManager.default.fileExists(
            atPath: dir.appendingPathComponent("notes/ghost-topic.md").path))
        #expect(state.store.resolve(title: "Ghost Topic") != nil)

        // Existing targets navigate without creating a duplicate.
        state.openOrCreateLink(target: "Ghost Topic")
        #expect(state.selectedPath == "notes/ghost-topic.md")
        #expect(state.store.notes.count == 1)

        try? FileManager.default.removeItem(at: dir)
    }

    @Test("watching keeps the store in sync with external edits")
    func watchAndSync() async throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("reflect-sync-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let store = try GraphStore(folder: dir)
        let state = AppState(store: store, searchIndex: SearchIndex(directory: dir))
        state.startWatching()

        let file = dir.appendingPathComponent("external.md")
        try "# External Note\n\nwritten behind the app's back\n".write(
            to: file, atomically: true, encoding: .utf8)

        let deadline = Date().addingTimeInterval(10)
        while Date() < deadline && state.store.note(path: "external.md") == nil {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(state.store.note(path: "external.md")?.title == "External Note")
        state.searchQuery = "behind"
        #expect(state.searchResults.count == 1)
        try? FileManager.default.removeItem(at: dir)
    }
}

@Suite("AppState AllNotes")
@MainActor
struct AppStateAllNotesTests {
    @Test("openAllNotes opens the most recent note in notes mode")
    func openAllNotes() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("reflect-allnotes-app-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let store = try GraphStore(folder: dir)
        try store.createNote(title: "Older Note")
        try store.createNote(title: "Newest Note")
        let state = AppState(store: store, searchIndex: SearchIndex(directory: dir))

        state.openToday()
        #expect(state.viewMode == .daily)

        state.openAllNotes()
        #expect(state.viewMode == .notes)
        #expect(state.selectedPath == "notes/newest-note.md")
        #expect(state.selectedTag == nil)
        #expect(state.searchQuery.isEmpty)
        try? FileManager.default.removeItem(at: dir)
    }
}
