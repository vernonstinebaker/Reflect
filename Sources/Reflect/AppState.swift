import Foundation
import Observation

public enum ViewMode: String, CaseIterable, Identifiable {
    case daily
    case notes
    case tasks
    case graph
    case search
    public var id: String { rawValue }
}

public enum GraphLocation {
    public static let defaultsKey = "graphFolderPath"

    public static func current() -> URL {
        if let saved = UserDefaults.standard.string(forKey: defaultsKey) {
            return URL(fileURLWithPath: saved)
        }
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return documents.appendingPathComponent("ReflectGraph", isDirectory: true)
    }

    public static func set(_ url: URL) {
        UserDefaults.standard.set(url.standardizedFileURL.path, forKey: defaultsKey)
    }
}

@Observable
@MainActor
public final class AppState {
    public static let untitledTitle = "Untitled"

    public private(set) var store: GraphStore
    public private(set) var searchIndex: SearchIndex
    public var selectedPath: String?
    public var selectedTag: String?
    public var searchQuery: String = ""
    public var viewMode: ViewMode = .daily
    public var showSettings = false
    public var showPalette = false
    public var showShortcuts = false
    public var showChat = false
    public var showTemplatePicker = false
    public var selectedDate: Date
    public var errorMessage: String?
    public var saveDebounce: Duration = .milliseconds(300)

    private var pendingBodies: [String: String] = [:]
    private var saveTask: Task<Void, Never>?

    public var selectedNote: GraphNote? {
        selectedPath.flatMap { store.note(path: $0) }
    }

    public init(store: GraphStore, searchIndex: SearchIndex) {
        self.store = store
        self.searchIndex = searchIndex
        self.selectedDate = Calendar.current.startOfDay(for: Date())
        reindex()
    }

    public convenience init() {
        let folder = GraphLocation.current()
        self.init(resolving: folder)
    }

    convenience init(resolving folder: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if let store = try? GraphStore(folder: folder) {
            self.init(store: store, searchIndex: SearchIndex(directory: folder))
        } else {
            let fallback = FileManager.default.temporaryDirectory
                .appendingPathComponent("Reflect-Fallback-\(UUID().uuidString)", isDirectory: true)
            try? FileManager.default.createDirectory(at: fallback, withIntermediateDirectories: true)
            // The directory was just created, so this cannot fail.
            let store = try! GraphStore(folder: fallback)
            self.init(store: store, searchIndex: SearchIndex(directory: fallback))
            errorMessage = "Could not open the notes folder; using a temporary graph."
        }
    }

    public func reindex() {
        do {
            try searchIndex.reindexAll(notes: store.notes.filter { !$0.isTemplate })
        } catch {
            errorMessage = "Search index failed: \(error.localizedDescription)"
        }
    }

    // MARK: - Navigation

    public var filteredNotes: [GraphNote] {
        var notes = store.notes.filter { !$0.isTemplate && !$0.isDaily }
        if let tag = selectedTag {
            notes = notes.filter { note in
                TagParser.parseAll(from: note.source).contains(tag)
                    || TagParser.parseAll(from: note.title).contains(tag)
            }
        }
        if !searchQuery.isEmpty {
            let query = searchQuery.lowercased()
            notes = notes.filter {
                $0.title.lowercased().contains(query) || $0.source.lowercased().contains(query)
            }
        }
        return notes
    }

    public var allTags: [String] {
        TagParser.allTags(from: store.notes)
    }

    public var pinnedNotes: [GraphNote] {
        store.notes
            .filter { $0.pinned.isPinned && !$0.isTemplate && !$0.isDaily }
            .sorted { lhs, rhs in
                switch (lhs.pinned.order, rhs.pinned.order) {
                case let (l?, r?):
                    return l < r
                case (_?, nil):
                    return true
                case (nil, _?):
                    return false
                default:
                    return lhs.modifiedAt > rhs.modifiedAt
                }
            }
    }

    public func deleteNotes(paths: [String]) {
        for path in paths {
            deleteNote(path: path)
        }
    }

    public func togglePin(path: String) {
        guard let note = store.note(path: path) else { return }
        do {
            try store.pin(path: path, pinned: note.pinned.isPinned ? .unpinned : .pinned)
        } catch {
            errorMessage = "Could not pin the note: \(error.localizedDescription)"
        }
    }

    public var searchResults: [SearchResult] {
        guard !searchQuery.isEmpty else { return [] }
        return (try? searchIndex.search(searchQuery, notes: store.notes)) ?? []
    }

    public private(set) var semanticResults: [SearchResult] = []
    private var semanticSearchTask: Task<Void, Never>?
    private var cachedSemanticSearch: SemanticSearch?
    private let settingsStore = SettingsStore()

    private func updateSemanticResults() {
        semanticSearchTask?.cancel()
        let settings = settingsStore.settings
        guard settings.semanticSearchEnabled, !settings.apiKey.isEmpty,
              settings.providerName == "OpenAI", !searchQuery.isEmpty else {
            semanticResults = []
            return
        }
        if cachedSemanticSearch == nil {
            let provider = OpenAIEmbeddingProvider(
                model: settings.model,
                apiKey: settings.apiKey,
                baseURL: URL(string: settings.baseURL) ?? URL(string: "https://api.openai.com/v1")!
            )
            cachedSemanticSearch = SemanticSearch(indexDirectory: store.folder, provider: provider)
        }
        guard let searcher = cachedSemanticSearch else { return }
        let query = searchQuery
        semanticSearchTask = Task { [weak self] in
            let notes = self?.store.notes ?? []
            let results = (try? await searcher.search(query, notes: notes)) ?? []
            guard !Task.isCancelled else { return }
            self?.semanticResults = results
        }
    }

    public func settingsDidChange() {
        cachedSemanticSearch = nil
        updateSemanticResults()
    }

    public func openNote(id: String) {
        guard let note = store.note(id: id) else { return }
        selectedPath = note.path
        viewMode = .notes
    }

    public func navigateToTitle(_ target: String) {
        if let note = store.resolve(title: target) {
            selectedPath = note.path
            viewMode = .notes
        }
    }

    public var openTasks: [GraphTask] {
        TaskEngine.tasks(in: store)
    }

    public func toggleTask(_ task: GraphTask) {
        drainPendingSaves()
        do {
            try TaskEngine.toggle(task: task, store: store)
            if let updated = store.note(path: task.path) {
                try searchIndex.index(note: updated)
            }
        } catch {
            errorMessage = "Could not update the task: \(error.localizedDescription)"
        }
    }

    public func scheduleTask(_ task: GraphTask, date: String?) {
        drainPendingSaves()
        do {
            try TaskEngine.schedule(task: task, date: date, store: store)
            if let updated = store.note(path: task.path) {
                try searchIndex.index(note: updated)
            }
        } catch {
            errorMessage = "Could not schedule the task: \(error.localizedDescription)"
        }
    }

    public func handlePalette(_ entry: PaletteEntry) {
        switch entry.kind {
        case .note:
            selectedPath = entry.target
            viewMode = .notes
        case .tag:
            selectedTag = entry.target
            viewMode = .notes
        case .command:
            guard let command = PaletteCommand(rawValue: String(entry.target.dropFirst("cmd.".count))) else { return }
            switch command {
            case .today:
                openToday()
            case .allNotes:
                viewMode = .notes
            case .tasks:
                viewMode = .tasks
            case .graph:
                viewMode = .graph
            case .search:
                viewMode = .search
            case .newNote:
                createNote()
            case .settings:
                showSettings = true
            case .randomNote:
                let notes = store.notes.filter { !$0.isTemplate && !$0.isDaily }
                if let pick = notes.randomElement() {
                    selectedPath = pick.path
                    viewMode = .notes
                }
            }
        }
    }

    public func handleDeepLink(_ link: DeepLink) {
        switch link {
        case .openToday:
            openToday()
        case .openNote(let title):
            if let note = store.resolve(title: title) {
                selectedPath = note.path
                viewMode = .notes
            } else {
                openOrCreateLink(target: title)
            }
        case .appendToDaily(let text):
            do {
                let daily = try store.ensureDaily(date: Calendar.current.startOfDay(for: Date()))
                let split = Frontmatter.split(daily.source)
                var body = split.body
                if !body.hasSuffix("\n") && !body.isEmpty {
                    body += "\n"
                }
                body += "\n\(text)\n"
                let source = split.raw == nil ? body : "---\n\(split.raw!)\n---\n\n\(body)"
                try store.save(path: daily.path, source: source)
                selectedPath = daily.path
                viewMode = .daily
            } catch {
                errorMessage = "Could not append to the daily note: \(error.localizedDescription)"
            }
        case .createNote(let title, let body):
            do {
                let note = try store.createNote(title: title, body: body)
                selectedPath = note.path
                viewMode = .notes
                try searchIndex.index(note: note)
            } catch {
                errorMessage = "Could not create the note: \(error.localizedDescription)"
            }
        case .capture(let url, let title, let selection):
            do {
                var body = "Source: \(url)\n"
                if !selection.isEmpty {
                    body += "\n> \(selection.replacingOccurrences(of: "\n", with: "\n> "))\n"
                }
                body += "Captured \(DateFormatter.localizedString(from: Date(), dateStyle: .medium, timeStyle: .short))"
                let note = try store.createNote(title: title, body: body)
                try searchIndex.index(note: note)

                let daily = try store.ensureDaily(date: Calendar.current.startOfDay(for: Date()))
                let split = Frontmatter.split(daily.source)
                var dailyBody = split.body
                if !dailyBody.hasSuffix("\n") && !dailyBody.isEmpty {
                    dailyBody += "\n"
                }
                dailyBody += "\n- [\(note.title)]([[\(note.title)]])\n"
                let dailySource = split.raw == nil ? dailyBody : "---\n\(split.raw!)\n---\n\n\(dailyBody)"
                try store.save(path: daily.path, source: dailySource)
            } catch {
                errorMessage = "Could not save the capture: \(error.localizedDescription)"
            }
        }
    }

    public func openOrCreateLink(target: String) {
        let trimmed = target.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if let note = store.resolve(title: trimmed) {
            selectedPath = note.path
            viewMode = .notes
            return
        }
        do {
            let note = try store.createNote(title: trimmed)
            selectedPath = note.path
            viewMode = .notes
            try searchIndex.index(note: note)
        } catch {
            errorMessage = "Could not create the linked note: \(error.localizedDescription)"
        }
    }

    private var watcher: GraphWatcher?

    public func startWatching() {
        guard watcher == nil else { return }
        watcher = try? GraphWatcher(folder: store.folder, debounce: 0.25) { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.drainPendingSaves()
                try? self.store.reload()
                self.reindex()
            }
        }
    }

    // MARK: - Daily notes

    public func openToday() {
        openDaily(date: Calendar.current.startOfDay(for: Date()))
    }

    public func openDaily(date: Date) {
        let day = Calendar.current.startOfDay(for: date)
        selectedDate = day
        do {
            let note = try store.ensureDaily(date: day)
            selectedPath = note.path
            viewMode = .daily
        } catch {
            errorMessage = "Could not open the daily note: \(error.localizedDescription)"
        }
    }

    public func previousDay() {
        moveDay(-1)
    }

    public func nextDay() {
        moveDay(1)
    }

    private func moveDay(_ delta: Int) {
        guard let next = Calendar.current.date(byAdding: .day, value: delta, to: selectedDate) else { return }
        openDaily(date: next)
    }

    // MARK: - Editing

    public func createNote() {
        do {
            let note = try store.createNote(title: Self.untitledTitle)
            selectedPath = note.path
            selectedTag = nil
            viewMode = .notes
            try searchIndex.index(note: note)
        } catch {
            errorMessage = "Could not create the note: \(error.localizedDescription)"
        }
    }

    public func saveBody(path: String, body: String) {
        pendingBodies[path] = body
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: self?.saveDebounce ?? .milliseconds(300))
            guard !Task.isCancelled else { return }
            self?.drainPendingSaves()
        }
    }

    public func flushPendingSaves() async {
        drainPendingSaves()
    }

    @discardableResult
    public func drainPendingSaves() -> [String] {
        saveTask?.cancel()
        let pending = pendingBodies
        pendingBodies.removeAll()
        for (path, body) in pending {
            performSave(path: path, body: body)
        }
        return Array(pending.keys)
    }

    private func performSave(path: String, body: String) {
        guard let id = store.note(path: path)?.id else { return }
        do {
            try store.saveBody(path: path, body: body)
            if let updated = store.note(id: id) {
                try searchIndex.index(note: updated)
                if selectedPath == path {
                    selectedPath = updated.path
                }
            }
        } catch {
            errorMessage = "Could not save the note: \(error.localizedDescription)"
        }
    }

    public func retitle(path: String, to title: String) {
        drainPendingSaves()
        guard let id = store.note(path: path)?.id else { return }
        do {
            try store.retitle(path: path, to: title)
            if let updated = store.note(id: id) {
                try searchIndex.index(note: updated)
                if selectedPath == path {
                    selectedPath = updated.path
                }
            }
        } catch {
            errorMessage = "Could not rename the note: \(error.localizedDescription)"
        }
    }

    public func deleteNote(path: String) {
        drainPendingSaves()
        guard let note = store.note(path: path) else { return }
        do {
            try store.deleteNote(path: path)
            try searchIndex.removeNote(id: note.id)
            if selectedPath == path {
                selectedPath = nil
            }
        } catch {
            errorMessage = "Could not delete the note: \(error.localizedDescription)"
        }
    }

    public let registry = GraphRegistry()

    public func switchGraph(to folder: URL, name: String? = nil) {
        drainPendingSaves()
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            store = try GraphStore(folder: folder)
            GraphLocation.set(folder)
            searchIndex = SearchIndex(directory: folder)
            selectedPath = nil
            selectedTag = nil
            registry.register(url: folder, name: name)
            reindex()
            openToday()
        } catch {
            errorMessage = "Could not open the folder as a graph: \(error.localizedDescription)"
        }
    }
}

