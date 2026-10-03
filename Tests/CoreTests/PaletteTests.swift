import Testing
import Foundation
@testable import Reflect

@Suite("PaletteEngine")
@MainActor
struct PaletteEngineTests {
    private func makeGraph() throws -> (GraphStore, URL) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("reflect-palette-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return (try GraphStore(folder: dir), dir)
    }

    @Test("title matches rank above content matches")
    func ranking() throws {
        let (store, dir) = try makeGraph()
        try store.createNote(title: "Swift Concurrency", body: "actors and async await")
        try store.createNote(title: "Cooking", body: "swift recipes for pasta")
        try store.createNote(title: "SwiftUI Basics", body: "declarative views")

        let entries = PaletteEngine.entries(query: "swift", store: store)
        let noteTitles = entries.filter { $0.kind == .note }.map(\.title)
        #expect(noteTitles.first == "Swift Concurrency")
        #expect(noteTitles.contains("Cooking"))
        #expect(noteTitles.contains("SwiftUI Basics"))
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("empty query returns commands and recent notes")
    func emptyQuery() throws {
        let (store, dir) = try makeGraph()
        try store.createNote(title: "Recent One", body: "x")
        try store.createNote(title: "Recent Two", body: "y")

        let entries = PaletteEngine.entries(query: "", store: store)
        let commands = entries.filter { $0.kind == .command }
        #expect(commands.contains { $0.target == "cmd.today" })
        #expect(commands.contains { $0.target == "cmd.new-note" })
        #expect(entries.contains { $0.kind == .note && $0.title == "Recent Two" })
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("tags are offered as entries")
    func tags() throws {
        let (store, dir) = try makeGraph()
        try store.createNote(title: "Tagged", body: "#project-x here")

        let entries = PaletteEngine.entries(query: "project", store: store)
        #expect(entries.contains { $0.kind == .tag && $0.target == "project-x" })
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("results are capped")
    func capped() throws {
        let (store, dir) = try makeGraph()
        for i in 0..<30 {
            try store.createNote(title: "Note \(i)", body: "findme")
        }
        let entries = PaletteEngine.entries(query: "findme", store: store)
        #expect(entries.count <= 20)
        try? FileManager.default.removeItem(at: dir)
    }
}

@Suite("PaletteState")
@MainActor
struct PaletteStateTests {
    private func makeState() throws -> (PaletteState, GraphStore, URL) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("reflect-palette-state-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let store = try GraphStore(folder: dir)
        try store.createNote(title: "Alpha", body: "first")
        try store.createNote(title: "Beta", body: "second")
        let state = PaletteState(store: store)
        return (state, store, dir)
    }

    @Test("query changes rebuild entries and clamp selection")
    func rebuildAndClamp() throws {
        let (state, _, dir) = try makeState()
        state.selectedIndex = 1
        state.query = "alpha"
        #expect(state.entries.count == 1)
        #expect(state.selectedIndex == 0)
        #expect(state.selectedEntry?.title == "Alpha")
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("keyboard model moves and clamps")
    func keyboard() throws {
        let (state, _, dir) = try makeState()
        state.query = ""
        let count = state.entries.count
        #expect(count >= 2)

        state.moveDown()
        #expect(state.selectedIndex == 1)
        for _ in 0..<(count + 5) {
            state.moveDown()
        }
        #expect(state.selectedIndex == count - 1)
        state.moveUp()
        #expect(state.selectedIndex == count - 2)
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("confirm returns the selected entry")
    func confirm() throws {
        let (state, _, dir) = try makeState()
        state.query = "beta"
        let entry = try #require(state.confirm())
        #expect(entry.kind == .note)
        #expect(entry.target == "notes/beta.md")
        try? FileManager.default.removeItem(at: dir)
    }
}

@Suite("AppState Palette")
@MainActor
struct AppStatePaletteTests {
    private func makeAppState() throws -> (AppState, URL) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("reflect-palette-app-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let store = try GraphStore(folder: dir)
        let state = AppState(store: store, searchIndex: SearchIndex(directory: dir))
        return (state, dir)
    }

    @Test("note entries navigate to the note")
    func noteNavigation() throws {
        let (state, dir) = try makeAppState()
        let note = try state.store.createNote(title: "Target Note", body: "body")
        state.handlePalette(PaletteEntry(
            id: "note:\(note.path)", kind: .note, title: "Target Note", subtitle: nil, target: note.path))
        #expect(state.selectedPath == note.path)
        #expect(state.viewMode == .notes)
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("command entries execute app actions")
    func commands() throws {
        let (state, dir) = try makeAppState()
        state.handlePalette(PaletteEntry(
            id: "c1", kind: .command, title: "Today", subtitle: nil, target: "cmd.today"))
        #expect(state.viewMode == .daily)
        #expect(state.selectedPath?.hasPrefix("daily/") == true)

        state.handlePalette(PaletteEntry(
            id: "c2", kind: .command, title: "New Note", subtitle: nil, target: "cmd.new-note"))
        #expect(state.viewMode == .notes)
        #expect(state.selectedNote?.title == "Untitled")

        state.handlePalette(PaletteEntry(
            id: "c3", kind: .command, title: "Random Note", subtitle: nil, target: "cmd.random"))
        #expect(state.viewMode == .notes)
        #expect(state.selectedPath != nil)
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("tag entries filter the note list")
    func tagFilter() throws {
        let (state, dir) = try makeAppState()
        try state.store.createNote(title: "Tagged", body: "#project-z")

        state.handlePalette(PaletteEntry(
            id: "t1", kind: .tag, title: "project-z", subtitle: nil, target: "project-z"))
        #expect(state.selectedTag == "project-z")
        #expect(state.viewMode == .notes)
        #expect(state.filteredNotes.count == 1)
        try? FileManager.default.removeItem(at: dir)
    }
}

@Suite("Palette Chat Command")
@MainActor
struct PaletteChatCommandTests {
    @Test("ask-notes command is searchable and opens the chat")
    func askNotesCommand() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("reflect-chatcmd-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let store = try GraphStore(folder: dir)
        let state = AppState(store: store, searchIndex: SearchIndex(directory: dir))

        // Searching the palette by name surfaces the command…
        let entries = PaletteEngine.entries(query: "ask", store: store)
        #expect(entries.contains { $0.kind == .command && $0.target == "cmd.ask-notes" })

        // …and executing it opens the chat.
        state.handlePalette(PaletteEntry(
            id: "c1", kind: .command, title: "Ask Your Notes", subtitle: nil, target: "cmd.ask-notes"))
        #expect(state.showChat)
        try? FileManager.default.removeItem(at: dir)
    }
}

@Suite("Palette Template Command")
@MainActor
struct PaletteTemplateCommandTests {
    @Test("new-template command is searchable and opens the template picker")
    func newFromTemplateCommand() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("reflect-templatecmd-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let store = try GraphStore(folder: dir)
        let state = AppState(store: store, searchIndex: SearchIndex(directory: dir))

        let entries = PaletteEngine.entries(query: "template", store: store)
        #expect(entries.contains { $0.kind == .command && $0.target == "cmd.new-template" })

        state.handlePalette(PaletteEntry(
            id: "c1", kind: .command, title: "New from Template", subtitle: nil, target: "cmd.new-template"))
        #expect(state.showTemplatePicker)
        try? FileManager.default.removeItem(at: dir)
    }
}
