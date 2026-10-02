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
        let index = SearchIndex(directory: dir)
        try index.reindexAll(notes: store.notes.filter { !$0.isTemplate })
        let results = try index.search("entanglement", notes: store.notes)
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
        let external = try #require(state.store.note(path: "external.md"))
        try state.searchIndex.index(note: external)
        let results = try state.searchIndex.search("behind", notes: state.store.notes)
        #expect(results.count == 1)
        try? FileManager.default.removeItem(at: dir)
    }
}

@Suite("AppState DayFilter")
@MainActor
struct AppStateDayFilterTests {
    @Test("day filter shows the daily note and notes referencing that date")
    func dayFilter() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("reflect-dayfilter-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let store = try GraphStore(folder: dir)
        let state = AppState(store: store, searchIndex: SearchIndex(directory: dir))

        var day = DateComponents()
        day.year = 2026; day.month = 10; day.day = 1
        let date = Calendar.current.date(from: day)!
        _ = try store.ensureDaily(date: date)
        try store.createNote(title: "Standup Prep", body: "tasks for [[2026-10-01]]")
        try store.createNote(title: "Unrelated", body: "nothing here")

        state.selectedDayFilter = "2026-10-01"
        let paths = Set(state.filteredNotes.map(\.path))
        #expect(paths == ["daily/2026-10-01.md", "notes/standup-prep.md"])

        state.selectedDayFilter = nil
        #expect(state.filteredNotes.count == 3)
        try? FileManager.default.removeItem(at: dir)
    }
}

@Suite("NavigationHistory")
@MainActor
struct NavigationHistoryTests {
    private func makeAppState() throws -> AppState {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("reflect-navhist-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let store = try GraphStore(folder: dir)
        return AppState(store: store, searchIndex: SearchIndex(directory: dir))
    }

    @Test("graph → note → back returns to graph, forward returns to the note")
    func backForward() throws {
        let state = try makeAppState()
        state.viewMode = .graph
        state.openGraph()

        let note = try state.store.createNote(title: "From Graph")
        state.openNote(id: note.id)
        #expect(state.viewMode == .notes)
        #expect(state.selectedPath == note.path)

        #expect(state.canGoBack)
        state.goBack()
        #expect(state.viewMode == .graph)

        #expect(state.canGoForward)
        state.goForward()
        #expect(state.viewMode == .notes)
        #expect(state.selectedPath == note.path)
    }

    @Test("new navigation truncates the forward stack")
    func truncation() throws {
        let state = try makeAppState()
        state.openGraph()
        let a = try state.store.createNote(title: "A")
        let b = try state.store.createNote(title: "B")

        state.openNote(id: a.id)
        state.goBack()                       // back to graph
        state.openNote(id: b.id)             // new branch — forward stack dies
        #expect(state.canGoForward == false)
        #expect(state.selectedPath == b.path)
    }

    @Test("same-location navigation is a no-op")
    func dedupe() throws {
        let state = try makeAppState()
        let note = try state.store.createNote(title: "Same")
        state.openNote(id: note.id)
        state.openNote(id: note.id)
        state.openNote(id: note.id)
        #expect(state.canGoBack == false, "identical consecutive entries collapse")
    }

    @Test("programmatic selection updates don't create history entries")
    func suppression() throws {
        let state = try makeAppState()
        let note = try state.store.createNote(title: "X")
        state.navigate(to: .notes, path: note.path)
        let depthBefore = state.historyCount

        // A watcher-driven store change mutates selection without navigating.
        state.recordProgrammaticSelection(path: note.path)
        #expect(state.historyCount == depthBefore)
    }
}
