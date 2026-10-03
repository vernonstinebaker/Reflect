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

struct MobileRootView: View {
    @Environment(AppState.self) private var appState
    @State private var selectedTab: String = "daily"
    @State private var selectedNotePath: String?
    /// Cross-tab in-stack push for wiki-link and palette navigation.
    @State private var linkPushPath: String?
    @State private var showPalette = false

    var body: some View {
        TabView(selection: $selectedTab) {
            ForEach(MobileTabs.all) { tab in
                NavigationStack {
                    tabContent(tab.id)
                        .navigationDestination(item: $linkPushPath) { path in
                            NoteEditorView()
                                .onAppear { appState.selectedPath = path }
                        }
                        .toolbar {
                            ToolbarItem(placement: .topBarLeading) {
                                Button {
                                    showPalette = true
                                } label: {
                                    Image(systemName: "magnifyingglass")
                                }
                            }
                        }
                }
                .tabItem { Label(tab.title, systemImage: tab.systemImage) }
                .tag(tab.id)
            }
        }
        // The tab bar stays put while the keyboard is up; text content slides
        // under it instead of the whole shell (tab bar included) being pushed
        // off screen with no way back.
        .ignoresSafeArea(.keyboard, edges: .bottom)
        // Wiki links (and markdown links) navigate in the current stack:
        // reflect:// routes through the same deep-link handler as macOS.
        .environment(\.openURL, OpenURLAction { url in
            if url.scheme == "reflect", let link = DeepLinkRouter.parse(url) {
                appState.handleDeepLink(link)
                linkPushPath = appState.selectedPath
                return .handled
            }
            return .systemAction
        })
        .sheet(isPresented: $showPalette) {
            MobilePaletteView { path in
                linkPushPath = path
            } onCommand: { command in
                switch command {
                case .today:
                    appState.openToday()
                    selectedTab = "daily"
                case .tasks:
                    selectedTab = "tasks"
                case .graph:
                    selectedTab = "graph"
                case .newNote:
                    appState.createNote()
                    linkPushPath = appState.selectedPath
                case .settings:
                    selectedTab = "settings"
                case .randomNote:
                    if let note = appState.store.notes.filter({ !$0.isTemplate && !$0.isDaily }).randomElement() {
                        linkPushPath = note.path
                    }
                }
            }
        }
        .onAppear {
            appState.openToday()
        }
    }

    @ViewBuilder
    private func tabContent(_ id: String) -> some View {
        switch id {
        case "daily":
            DailyView()
                .navigationTitle("Today")
                .navigationBarTitleDisplayMode(.inline)
        case "notes":
            MobileNotesView(selectedPath: $selectedNotePath)
        case "tasks":
            TasksView()
                .navigationTitle("Tasks")
                .navigationBarTitleDisplayMode(.inline)
        case "graph":
            GraphTabView()
        case "settings":
            MobileSettingsView()
                .navigationTitle("Settings")
                .navigationBarTitleDisplayMode(.inline)
        default:
            EmptyView()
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

struct GraphTabView: View {
    @Environment(AppState.self) private var appState
    @State private var pushedNotePath: String?

    var body: some View {
        GraphCanvasView(graph: GraphBuilder.build(store: appState.store), onOpen: { id in
            if let note = appState.store.note(id: id) {
                pushedNotePath = note.path
            }
        })
        .navigationDestination(item: $pushedNotePath) { path in
            NoteEditorView()
                .onAppear { appState.selectedPath = path }
        }
    }
}

struct MobileSettingsView: View {
    @Environment(AppState.self) private var appState
    @AppStorage("appearance") private var appearance = "system"
    @AppStorage("gitName") private var gitName = ""
    @AppStorage("gitEmail") private var gitEmail = ""
    @AppStorage("gitRemote") private var gitRemote = ""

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
            Section {
                TextField("Your name", text: $gitName)
                TextField("you@example.com", text: $gitEmail)
                TextField("git remote URL (SSH or HTTPS)", text: $gitRemote)
            } header: {
                Text("Git Sync")
            } footer: {
                Text("Git runs on macOS only — iOS has no git binary. These values are shared with the Mac app; notes reach this device via iCloud or file transfer.")
            }
            Section("About") {
                LabeledContent("Version", value: VersionDisplay.formatted(
                    marketingVersion: GeneratedVersion.isoDate,
                    commit: GeneratedVersion.commit))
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

/// iPhone equivalent of the ⌘K command palette: one sheet that finds notes,
/// tags, and commands.
struct MobilePaletteView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    var onSelectNote: (String) -> Void
    var onCommand: (PaletteCommand) -> Void

    private var entries: [PaletteEntry] {
        PaletteEngine.entries(query: query, store: appState.store)
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(entries) { entry in
                    Button {
                        activate(entry)
                        dismiss()
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.title)
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(.primary)
                            if let subtitle = entry.subtitle {
                                Text(subtitle)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .listStyle(.plain)
            .navigationTitle("Search")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Notes, tags, commands")
    }

    private func activate(_ entry: PaletteEntry) {
        switch entry.kind {
        case .note:
            onSelectNote(entry.target)
        case .tag:
            appState.selectedTag = entry.target
            appState.viewMode = .notes
        case .command:
            if let command = PaletteCommand(
                rawValue: entry.target.hasPrefix("cmd.")
                    ? String(entry.target.dropFirst("cmd.".count))
                    : entry.target) {
                onCommand(command)
            }
        }
    }
}
#endif
