import SwiftUI
import Reflect

@main
struct ReflectApp: App {
    @State private var appState = AppState()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(appState)
        }
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Note") { appState.createNote() }
                    .keyboardShortcut("n", modifiers: .command)
                Button("New Daily Note") { appState.openDailyNote() }
                    .keyboardShortcut("d", modifiers: .command)
            }
            CommandGroup(after: .newItem) {
                Button("Show Graph") { appState.showGraph = true }
                    .keyboardShortcut("g", modifiers: [.command, .shift])
            }
        }
    }
}

@Observable
@MainActor
final class AppState {
    let store: NotesStore
    let searchIndex: SearchIndex
    var selectedNoteID: String?
    var selectedTag: String?
    var searchQuery: String = ""
    var showGraph: Bool = false
    var showSettings: Bool = false
    var viewMode: ViewMode = .daily

    enum ViewMode: String, CaseIterable, Identifiable {
        case daily = "Daily"
        case notes = "Notes"
        case graph = "Graph"
        case search = "Search"
        var id: String { rawValue }
    }

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Reflect", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        self.store = NotesStore(directory: base)
        self.searchIndex = SearchIndex(directory: base)
    }

    init(store: NotesStore, searchIndex: SearchIndex) {
        self.store = store
        self.searchIndex = searchIndex
    }

    var selectedNote: Note? {
        selectedNoteID.flatMap { store.note(id: $0) }
    }

    var filteredNotes: [Note] {
        var notes = store.allNotes
        if let tag = selectedTag {
            notes = notes.filter { note in
                TagParser.parseAll(from: note.content).contains(tag) ||
                TagParser.parseAll(from: note.title).contains(tag)
            }
        }
        if !searchQuery.isEmpty {
            let q = searchQuery.lowercased()
            notes = notes.filter {
                $0.title.lowercased().contains(q) || $0.content.lowercased().contains(q)
            }
        }
        return notes
    }

    var allTags: [String] {
        TagParser.allTags(from: store.allNotes)
    }

    var dailyNote: Note? {
        (try? store.dailyNote(for: Date()))
    }

    func createNote() {
        let note = try? store.createNote(title: "Untitled", content: "")
        if let note {
            selectedNoteID = note.id
            viewMode = .notes
            indexNote(note)
        }
    }

    func openDailyNote() {
        if let note = dailyNote {
            selectedNoteID = note.id
        }
        viewMode = .daily
    }

    func indexNote(_ note: Note) {
        try? searchIndex.index(note: note)
    }

    func saveNote(_ note: Note) {
        let updated = store.note(id: note.id) ?? note
        if updated.content != note.content || updated.title != note.title {
            try? store.updateNote(id: note.id, title: note.title, content: note.content)
            indexNote(note)
        }
    }

    func deleteNote(_ note: Note) {
        try? store.deleteNote(id: note.id)
        try? searchIndex.removeNote(id: note.id)
        if selectedNoteID == note.id {
            selectedNoteID = nil
        }
    }

    func navigateToNote(_ target: String) {
        if let note = store.allNotes.first(where: { $0.title == target }) {
            selectedNoteID = note.id
            viewMode = .notes
        }
    }
}

struct ContentView: View {
    @Environment(AppState.self) private var appState
    @State private var showGraph = false
    @State private var showSettings = false

    var body: some View {
        HStack(spacing: 0) {
            SidebarView()
                .frame(width: 260)
            Divider()
            WorkspaceView()
                .frame(minWidth: 400)
            if !showGraph {
                Divider()
                ContextSidebarView()
                    .frame(width: 320)
            }
        }
        .background(Theme.surfaceApp)
        .sheet(isPresented: $showGraph) {
            GraphView()
                .environment(appState)
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
        }
        .onAppear {
            showGraph = appState.showGraph
            showSettings = appState.showSettings
        }
        .onChange(of: appState.showGraph) { _, newValue in
            showGraph = newValue
        }
        .onChange(of: appState.showSettings) { _, newValue in
            showSettings = newValue
        }
    }
}
