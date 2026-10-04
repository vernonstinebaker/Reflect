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
                                .accessibilityIdentifier("searchButton")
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
                case .askNotes:
                    appState.showChat = true
                case .newFromTemplate:
                    appState.showTemplatePicker = true
                }
            }
        }
        .sheet(isPresented: Binding(
            get: { appState.showTemplatePicker },
            set: { appState.showTemplatePicker = $0 }
        )) {
            TemplatePickerView()
                .environment(appState)
        }
        .sheet(isPresented: Binding(
            get: { appState.showChat },
            set: { appState.showChat = $0 }
        )) {
            ChatView()
        }
        .alert(
            "Something went wrong",
            isPresented: Binding(
                get: { appState.errorMessage != nil },
                set: { if !$0 { appState.errorMessage = nil } }
            )
        ) {
            Button("OK") { appState.errorMessage = nil }
        } message: {
            Text(appState.errorMessage ?? "")
        }
        // External reflect:// links (Shortcuts, Safari, other apps) route
        // through the same handler as in-app links.
        .onOpenURL { url in
            guard let link = DeepLinkRouter.parse(url) else { return }
            appState.handleDeepLink(link)
            switch link {
            case .openNote:
                linkPushPath = appState.selectedPath
            case .openToday, .appendToDaily:
                selectedTab = "daily"
            case .createNote:
                linkPushPath = appState.selectedPath
            case .capture:
                break
            }
        }
        .onAppear {
            appState.openToday()
            appState.startWatching()
            embeddingsCheck()
            icloudCheck()
        }
    }

    /// -uitest-icloud-check: print what this device sees for the shared
    /// iCloud container (stdout, readable via `devicectl ... launch --console`).
    private func icloudCheck() {
        guard ProcessInfo.processInfo.arguments.contains("-uitest-icloud-check") else { return }
        let token = FileManager.default.ubiquityIdentityToken
        var attempts: [String] = []
        var resolved: URL?
        for attempt in 1...6 {
            if let url = FileManager.default.url(forUbiquityContainerIdentifier: nil) {
                resolved = url
                attempts.append("try\(attempt):nil-id=OK")
                break
            }
            if let url = FileManager.default.url(forUbiquityContainerIdentifier: ICloudGraph.containerID) {
                resolved = url
                attempts.append("try\(attempt):explicit=OK")
                break
            }
            attempts.append("try\(attempt):both nil")
            Thread.sleep(forTimeInterval: 5)
        }
        print("ICLOUD-CHECK token=\(token.map { String(describing: $0) } ?? "nil") resolved=\(resolved?.path ?? "nil") attempts=[\(attempts.joined(separator: "; "))] graph=\(GraphLocation.current().path)")
    }

    /// -uitest-embeddings-check: verify on-device embeddings on this device
    /// and print the result to stdout (visible via `simctl launch --console`).
    private func embeddingsCheck() {
        guard ProcessInfo.processInfo.arguments.contains("-uitest-embeddings-check") else { return }
        let provider = AppleNLEmbeddingProvider()
        Task {
            do {
                let a = try await provider.embed(text: "rain weather note")
                let b = try await provider.embed(text: "rain weather memo")
                let c = try await provider.embed(text: "quarterly budget spreadsheet")
                let close = zip(a, b).reduce(0.0) { $0 + Double($1.0 * $1.1) }
                let far = zip(a, c).reduce(0.0) { $0 + Double($1.0 * $1.1) }
                print("EMBEDDINGS-CHECK dim=\(provider.dimension) nl=\(provider.usesNaturalLanguage) sim(rain,rain)=\(close) sim(rain,budget)=\(far)")
            } catch {
                print("EMBEDDINGS-CHECK FAILED: \(error)")
            }
        }
    }

    @ViewBuilder
    private func tabContent(_ id: String) -> some View {
        switch id {
        case "daily":
            DailyView()
                .navigationTitle("Reflect")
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
                ForEach(appState.filteredNotes, id: \.path) { note in
                    NavigationLink {
                        NoteEditorView()
                            .onAppear {
                                appState.selectedPath = note.path
                            }
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(note.displayTitle.isEmpty ? "Untitled" : note.displayTitle)
                                .font(.system(size: 15, weight: .medium))
                            // Body preview without frontmatter/headings —
                            // the raw source leaks "---" on every row.
                            let snippet = NoteSource.snippet(in: note.source, limit: 120)
                            if !snippet.isEmpty {
                                Text(snippet)
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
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
    @State private var providerConfig = AIProviderConfig()
    @State private var configStore = AIProviderConfigStore()
    @State private var modelIDs: [String] = []
    @State private var modelFetchNote: String?
    @State private var exportURL: URL?
    @State private var exportNote: String?
    @State private var showImporter = false
    @State private var importNote: String?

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
            aiSections
            Section("Appearance") {
                Picker("Theme", selection: $appearance) {
                    Text("System").tag("system")
                    Text("Light").tag("light")
                    Text("Dark").tag("dark")
                }
            }
            exportSection
            Section("About") {
                LabeledContent("Version", value: VersionDisplay.formatted(
                    marketingVersion: GeneratedVersion.isoDate,
                    commit: GeneratedVersion.commit))
                LabeledContent("Notes", value: "\(appState.store.notes.count)")
            }
        }
        .task {
            providerConfig = configStore.config
            await loadModels()
        }
        .preferredColorScheme(colorScheme)
    }

    /// Whole-graph export as a ZIP via the iOS share sheet (Files, AirDrop,
    /// Mail, …). Git sync is a macOS-only feature by nature, so there is no
    /// git section here — export is how notes leave this device on demand.
    @ViewBuilder
    private var exportSection: some View {
        Section {
            if let exportURL {
                ShareLink(item: ExportFile(url: exportURL),
                          preview: SharePreview("ReflectGraph.zip")) {
                    Label("Share ReflectGraph.zip", systemImage: "square.and.arrow.up")
                }
            } else if exportNote != nil {
                ProgressView()
            } else {
                Button {
                    prepareExport()
                } label: {
                    Label("Export Notes (ZIP)…", systemImage: "square.and.arrow.up")
                }
            }
            if let note = exportNote {
                Text(note)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Button {
                showImporter = true
            } label: {
                Label("Import Backup…", systemImage: "square.and.arrow.down")
            }
            if let note = importNote {
                Text(note)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Backup")
        } footer: {
            Text("Export zips every note for Files, AirDrop, or your Mac. Import restores a ReflectGraph.zip or JSON backup — existing notes with the same id or title are kept.")
        }
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [.zip, .json],
            allowsMultipleSelection: false
        ) { result in
            importBackup(result)
        }
    }

    /// Restore from a ZIP (graph folder) or JSON (portable document) backup.
    /// Security-scoped: the picker may hand back a file outside the sandbox.
    private func importBackup(_ result: Result<[URL], Error>) {
        switch result {
        case .failure(let error):
            importNote = "Import failed: \(error.localizedDescription)"
        case .success(let urls):
            guard let url = urls.first else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                let report: ImportReport
                if url.pathExtension.lowercased() == "json" {
                    let data = try Data(contentsOf: url)
                    report = try ImportService.importJSON(data, into: appState.store)
                } else {
                    report = try ImportService.importZip(at: url, into: appState.store)
                }
                appState.reindex()
                importNote = "Imported \(report.imported), kept \(report.skipped) existing."
            } catch {
                importNote = "Import failed: \(error.localizedDescription)"
            }
        }
    }

    private func prepareExport() {
        do {
            exportNote = "Preparing…"
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("ReflectGraph-\(Self.dateStamp()).zip")
            try ExportService.exportZip(store: appState.store, to: url)
            exportURL = url
            exportNote = nil
        } catch {
            exportURL = nil
            exportNote = "Export failed: \(error.localizedDescription)"
        }
    }

    private static func dateStamp() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmm"
        return formatter.string(from: Date())
    }

    private func loadModels() async {
        var config = providerConfig.baseURL.isEmpty || providerConfig.apiKey.isEmpty
            ? configStore.config
            : providerConfig
        config = config.sanitized
        guard !config.baseURL.isEmpty, !config.apiKey.isEmpty else { return }
        modelFetchNote = "Loading models…"
        do {
            let ids = try await AIModelList.fetchModelIDs(
                baseURL: config.baseURL.hasSuffix("/v1")
                    ? URL(string: String(config.baseURL.dropLast(3)))!
                    : URL(string: config.baseURL)!,
                apiKey: config.apiKey
            )
            modelIDs = ids
            modelFetchNote = ids.isEmpty ? "The provider listed no models." : "\(ids.count) models available"
            if providerConfig.chatModel.isEmpty, let first = ids.first {
                providerConfig.chatModel = first
            }
        } catch {
            modelFetchNote = "Could not load models: \(error.localizedDescription)"
        }
    }

    /// Same config store as the macOS AI section (shared UserDefaults keys),
    /// laid out Form-style for iOS.
    @ViewBuilder
    private var aiSections: some View {
        Section {
            TextField("Name (optional)", text: $providerConfig.name)
            TextField("Server URL (https://host/v1)", text: $providerConfig.baseURL)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            SecureField("API key", text: $providerConfig.apiKey)
            if modelIDs.isEmpty {
                TextField("Chat model", text: $providerConfig.chatModel)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            } else {
                Picker("Chat model", selection: $providerConfig.chatModel) {
                    let choices = providerConfig.chatModel.isEmpty || modelIDs.contains(providerConfig.chatModel)
                        ? modelIDs
                        : [providerConfig.chatModel] + modelIDs
                    ForEach(choices, id: \.self) { id in
                        Text(id).tag(id)
                    }
                }
            }
            if let note = modelFetchNote {
                Text(note)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("AI Provider (OpenAI-compatible)")
        } footer: {
            Text("Used by Ask Your Notes. Models load from your provider's /v1/models; you can also type an id.")
        }
        Section {
            TextField("System prompt (optional)", text: $providerConfig.systemPrompt, axis: .vertical)
                .lineLimit(3...5)
        } header: {
            Text("System Prompt")
        }
        Section {
            Picker("Source", selection: $providerConfig.embeddingsSource) {
                Text("Apple on-device (default)").tag(EmbeddingsSource.apple)
                Text("External provider").tag(EmbeddingsSource.provider)
            }
            if providerConfig.embeddingsSource == .provider {
                TextField("Embedding model", text: $providerConfig.embeddingsModel)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
            Toggle("Semantic search", isOn: $providerConfig.semanticSearchEnabled)
        } header: {
            Text("Embeddings")
        } footer: {
            Text("Apple on-device embeddings work offline with no key. External providers must serve /v1/embeddings (e.g. LM Studio or Ollama with an embedding model). Vectors are cached in the graph folder.")
        }
        Section {
            Button("Save AI Settings") {
                configStore.save(providerConfig.sanitized)
                providerConfig = providerConfig.sanitized
                Task { await loadModels() }
            }
        }
    }

    private var colorScheme: ColorScheme? {
        switch appearance {
        case "light": return .light
        case "dark": return .dark
        default: return nil
        }
    }
}

/// Lets the share sheet hand the exported ZIP to Files, AirDrop, Mail, etc.
private struct ExportFile: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .zip) { file in
            SentTransferredFile(file.url)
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
