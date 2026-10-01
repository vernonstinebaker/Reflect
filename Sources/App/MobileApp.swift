#if os(iOS)
import SwiftUI
import Reflect

@main
struct ReflectMobileApp: App {
    @State private var appState = AppState()

    var body: some Scene {
        WindowGroup {
            MobileRootView()
                .environment(appState)
        }
    }
}

enum MobileTab: Hashable {
    case daily
    case notes
    case tasks
    case search
    case settings
}

struct MobileRootView: View {
    @Environment(AppState.self) private var appState
    @State private var tab: MobileTab = .daily
    @State private var selectedNotePath: String?

    var body: some View {
        TabView(selection: $tab) {
            NavigationStack {
                DailyView()
                    .navigationTitle("Today")
                    .navigationBarTitleDisplayMode(.inline)
            }
            .tabItem { Label("Daily", systemImage: "sun.max") }
            .tag(MobileTab.daily)

            NavigationStack {
                MobileNotesView(selectedPath: $selectedNotePath)
            }
            .tabItem { Label("Notes", systemImage: "doc.text") }
            .tag(MobileTab.notes)

            NavigationStack {
                TasksView()
                    .navigationTitle("Tasks")
                    .navigationBarTitleDisplayMode(.inline)
            }
            .tabItem { Label("Tasks", systemImage: "checklist") }
            .tag(MobileTab.tasks)

            NavigationStack {
                SearchView()
                    .navigationTitle("Search")
                    .navigationBarTitleDisplayMode(.inline)
            }
            .tabItem { Label("Search", systemImage: "magnifyingglass") }
            .tag(MobileTab.search)

            NavigationStack {
                MobileSettingsView()
                    .navigationTitle("Settings")
                    .navigationBarTitleDisplayMode(.inline)
            }
            .tabItem { Label("Settings", systemImage: "gearshape") }
            .tag(MobileTab.settings)
        }
        // The tab bar stays put while the keyboard is up; text content slides
        // under it instead of the whole shell (tab bar included) being pushed
        // off screen with no way back.
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .onAppear {
            appState.openToday()
        }
    }
}


/// iPhone: list pushes the editor; iPad splits list and editor.
struct MobileNotesView: View {
    @Environment(AppState.self) private var appState
    @Binding var selectedPath: String?
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var filter = ""

    private var visibleNotes: [GraphNote] {
        guard !filter.isEmpty else { return appState.filteredNotes }
        let query = filter.lowercased()
        return appState.filteredNotes.filter {
            $0.title.lowercased().contains(query)
                || $0.source.lowercased().contains(query)
        }
    }

    var body: some View {
        if sizeClass == .regular {
            HStack(spacing: 0) {
                NotesListPane()
                    .frame(width: 320)
                Divider()
                NoteEditorView()
            }
            .navigationTitle("Notes")
            .navigationBarTitleDisplayMode(.inline)
        } else {
            List {
                ForEach(visibleNotes, id: \.path) { note in
                    NavigationLink {
                        NoteEditorView()
                            .onAppear {
                                appState.selectedPath = note.path
                            }
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(note.displayTitle.isEmpty ? "Untitled" : note.displayTitle)
                                .font(.system(size: 15, weight: .medium))
                            Text(note.source)
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) {
                            appState.deleteNote(path: note.path)
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                        Button {
                            appState.togglePin(path: note.path)
                        } label: {
                            Label(note.pinned.isPinned ? "Unpin" : "Pin", systemImage: "pin")
                        }
                        .tint(.indigo)
                    }
                    .contextMenu {
                        Button {
                            appState.togglePin(path: note.path)
                        } label: {
                            Label(note.pinned.isPinned ? "Unpin" : "Pin", systemImage: "pin")
                        }
                        Divider()
                        Button(role: .destructive) {
                            appState.deleteNote(path: note.path)
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                }
            }
            .listStyle(.plain)
            .navigationTitle("Notes")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $filter, placement: .navigationBarDrawer(displayMode: .always), prompt: "Filter notes")
            .toolbar {
                Button {
                    appState.createNote()
                } label: {
                    Image(systemName: "plus")
                }
            }
        }
    }
}

struct MobileSettingsView: View {
    @Environment(AppState.self) private var appState
    @AppStorage("appearance") private var appearance = "system"

    var body: some View {
        Form {
            Section("Graph") {
                Text(appState.store.folder.lastPathComponent)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(appState.store.folder.path)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            Section("Appearance") {
                Picker("Theme", selection: $appearance) {
                    Text("System").tag("system")
                    Text("Light").tag("light")
                    Text("Dark").tag("dark")
                }
            }
            Section("About") {
                LabeledContent("Version", value: "1.0")
                LabeledContent("Notes", value: "\(appState.store.notes.count)")
            }
        }
        .preferredColorScheme(colorScheme)
    }

    private var colorScheme: ColorScheme? {
        switch appearance {
        case "light": return .light
        case "dark": return .dark
        default: return nil
        }
    }
}
#endif
