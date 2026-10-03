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

@Suite("AppStateNavigationTests")
@MainActor
struct AppStateNavigationTests {
    private func makeAppState() throws -> AppState {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("reflect-nav-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let store = try GraphStore(folder: dir)
        return AppState(store: store, searchIndex: SearchIndex(directory: dir))
    }

    @Test("openNote selects the note and shows the editor")
    func openNote() throws {
        let state = try makeAppState()
        let note = try state.store.createNote(title: "Target")
        state.openNote(id: note.id)
        #expect(state.selectedPath == note.path)
        #expect(state.viewMode == .notes)
        // Opening another note simply switches — every click displays its note.
        let other = try state.store.createNote(title: "Other")
        state.openNote(id: other.id)
        #expect(state.selectedPath == other.path)
        #expect(state.viewMode == .notes)
    }

    @Test("openGraph switches to the graph pane")
    func openGraph() throws {
        let state = try makeAppState()
        state.openGraph()
        #expect(state.viewMode == .graph)
        state.openNote(path: "notes/x.md")
        #expect(state.viewMode == .notes)
        state.openGraph()
        #expect(state.viewMode == .graph)
    }

    @Test("openTasksRoot switches to tasks; openToday returns to daily")
    func roots() throws {
        let state = try makeAppState()
        state.openTasksRoot()
        #expect(state.viewMode == .tasks)
        state.openToday()
        #expect(state.viewMode == .daily)
        #expect(state.selectedPath?.hasPrefix("daily/") == true)
    }
}


@Suite("AppState DayFilter")
@MainActor
struct AppStateDayFilterTests {
    // Use a fixed past date — not "today" — so freshly written fixture files
    // (whose creation/modification dates are now) can't match by accident.
    private static let day = "2026-05-15"

    @Test("day filter shows the daily note, date references, and notes created that day")
    func dayFilter() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("reflect-dayfilter-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let store = try GraphStore(folder: dir)
        let state = AppState(store: store, searchIndex: SearchIndex(directory: dir))

        var comps = DateComponents()
        comps.year = 2026; comps.month = 5; comps.day = 15
        let date = Calendar.current.date(from: comps)!
        _ = try store.ensureDaily(date: date)
        try store.createNote(title: "Standalone", body: "- [ ] task for [[2026-05-15]]")
        try store.createNote(title: "Unrelated", body: "nothing to see")

        state.selectedDayFilter = Self.day
        let paths = Set(state.filteredNotes.map(\.path))
        #expect(paths == ["daily/2026-05-15.md", "notes/standalone.md"])

        state.selectedDayFilter = nil
        #expect(state.filteredNotes.count == 3)
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("day filter matches notes by backdated file creation date")
    func dayFilterByCreatedAt() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("reflect-dayfilter-created-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let store = try GraphStore(folder: dir)
        let state = AppState(store: store, searchIndex: SearchIndex(directory: dir))

        let note = try store.createNote(title: "Aged", body: "old content")
        var comps = DateComponents()
        comps.year = 2026; comps.month = 5; comps.day = 15
        let created = Calendar.current.date(from: comps)!
        try FileManager.default.setAttributes(
            [.creationDate: created],
            ofItemAtPath: store.folder.appendingPathComponent(note.path).path)
        try store.reload()

        state.selectedDayFilter = Self.day
        // Setting the filter opens that day's daily note (didSet), creating it.
        let paths = Set(state.filteredNotes.map(\.path))
        #expect(paths == ["daily/2026-05-15.md", "notes/aged.md"])

        state.selectedDayFilter = nil
        try? FileManager.default.removeItem(at: dir)
    }
}

@Suite("AppState FutureDayFilter")
@MainActor
struct AppStateFutureDayFilterTests {
    @Test("selecting a future day filters but does not create a daily note")
    func futureDayNotCreated() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("reflect-futureday-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let store = try GraphStore(folder: dir)
        let state = AppState(store: store, searchIndex: SearchIndex(directory: dir))

        state.selectedDayFilter = "2099-01-01"

        // No daily note may be created for a future date; navigation must
        // not jump into an empty future note.
        #expect(!store.notes.contains { $0.isDaily })
        #expect(state.selectedPath == nil)

        state.selectedDayFilter = nil
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("selecting today still opens the daily note")
    func todayStillOpens() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("reflect-todayfilter-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let store = try GraphStore(folder: dir)
        let state = AppState(store: store, searchIndex: SearchIndex(directory: dir))

        let today = Self.isoDay(Calendar.current.startOfDay(for: Date()))
        state.selectedDayFilter = today

        #expect(store.notes.contains { $0.isDaily })
        #expect(state.selectedPath == "daily/\(today).md")

        state.selectedDayFilter = nil
        try? FileManager.default.removeItem(at: dir)
    }

    private static func isoDay(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 1970, c.month ?? 1, c.day ?? 1)
    }
}

@Suite("AppState EditOnOpen")
@MainActor
struct AppStateEditOnOpenTests {
    private func makeAppState() throws -> AppState {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("reflect-editonopen-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let store = try GraphStore(folder: dir)
        return AppState(store: store, searchIndex: SearchIndex(directory: dir))
    }

    @Test("created notes open in edit; existing notes open in view")
    func editOnOpen() throws {
        let state = try makeAppState()
        let existing = try state.store.createNote(title: "Existing")

        // Creating a note flags it for edit-on-open.
        state.createNote()
        #expect(state.editOnOpenPath == state.selectedPath)

        // Opening an existing note does not.
        state.editOnOpenPath = nil
        state.openNote(path: existing.path)
        #expect(state.editOnOpenPath == nil)

        // A link to a missing note creates it — that's a new note.
        state.openOrCreateLink(target: "Brand New Link")
        #expect(state.editOnOpenPath == state.selectedPath)
        #expect(state.selectedPath?.hasPrefix("notes/") == true)
    }
}
