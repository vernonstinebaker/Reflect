import Foundation
import Observation

public enum ViewMode: String, CaseIterable, Identifiable {
    case daily
    case notes
    case tasks
    case graph
    public var id: String { rawValue }
}

public enum GraphLocation {
    public static let defaultsKey = "graphFolderPath"
    /// UITests launch the app with this argument to get an isolated,
    /// test-seeded graph instead of the user's real one.
    public static let uiTestArgument = "-uitest-temp-graph"

    /// Resolution order: explicit non-legacy user choice → the shared iCloud
    /// container when available → the legacy saved path → local Documents.
    public static func current(
        defaults: UserDefaults = .standard,
        containerProvider: (String?) -> URL? = { FileManager.default.url(forUbiquityContainerIdentifier: $0) }
    ) -> URL {
        if ProcessInfo.processInfo.arguments.contains(uiTestArgument) {
            let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            let dir = support.appendingPathComponent("ReflectGraph-UITest", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            return dir
        }
        let saved = defaults.string(forKey: defaultsKey)
        let savedIsCustom = saved != nil && !ICloudGraph.isLegacyDefault(saved!)
        if let saved, savedIsCustom {
            return URL(fileURLWithPath: saved)
        }
        if let container = containerProvider(ICloudGraph.containerID) {
            let graph = ICloudGraph.graphURL(in: container)
            try? FileManager.default.createDirectory(at: graph, withIntermediateDirectories: true)
            return graph
        }
        if let saved {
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
    /// ISO date; when set, the notes list shows the daily note for that date
    /// plus any note referencing it (links, scheduled tasks).
    public var selectedDayFilter: String? {
        didSet {
            // Future days only filter the list — they must not create or
            // open an empty daily note.
            if let day = selectedDayFilter, let date = selectedDayFilterDate,
               date <= Calendar.current.startOfDay(for: Date()) {
                openDaily(date: date)
            }
        }
    }

    private var selectedDayFilterDate: Date? {
        selectedDayFilter.flatMap { day in
            let parts = day.split(separator: "-").compactMap { Int($0) }
            guard parts.count == 3 else { return nil }
            return Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
        }
    }
    public var searchQuery: String = ""
    /// Path of a just-created note: the editor opens it in Edit mode, while
    /// existing notes open in View (preview) mode.
    public var editOnOpenPath: String?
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
        resetAndSeedUITestFixture()
    }

    public convenience init() {
        // One-time per device: union the pre-container graphs (Mac's iCloud
        // Drive folder, iPhone's sandbox copy) into the shared container
        // before the store opens, so the merged graph is what loads.
        let saved = UserDefaults.standard.string(forKey: GraphLocation.defaultsKey)
        var sources = [
            FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("ReflectGraph", isDirectory: true),
        ]
        #if os(macOS)
        sources.append(
            FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs/ReflectGraph", isDirectory: true))
        #endif
        if let saved, ICloudGraph.isLegacyDefault(saved) {
            sources.append(URL(fileURLWithPath: saved))
        }
        ICloudGraph.prepareDefaultGraph(
            defaults: .standard,
            container: ICloudGraph.containerURL(),
            sources: sources)
        let folder = GraphLocation.current()
        self.init(resolving: folder)
    }

    convenience init(resolving folder: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        ICloudGraph.primeDownloads(in: folder)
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
        var notes = store.notes.filter { !$0.isTemplate }
        if let day = selectedDayFilter {
            let dailyPath = try? GraphPaths.dailyPath(day)
            notes = notes.filter { note in
                // The day's daily note, notes referencing that date (links and
                // scheduled tasks), and notes created or last modified that day.
                note.path == dailyPath
                    || note.source.contains("[[\(day)]]")
                    || Self.isoDay(note.createdAt) == day
                    || Self.isoDay(note.modifiedAt) == day
            }
        }
        if let tag = selectedTag {
            notes = notes.filter { note in
                TagParser.parseAll(from: note.source).contains(tag)
                    || TagParser.parseAll(from: note.title).contains(tag)
            }
        }
        return notes
    }

    public var allTags: [String] {
        TagParser.allTags(from: store.notes)
    }

    public func deleteNotes(paths: [String]) {
        for path in paths {
            deleteNote(path: path)
        }
    }

    public func openNote(id: String) {
        guard let note = store.note(id: id) else { return }
        selectedPath = note.path
        viewMode = .notes
    }

    public func openNote(path: String) {
        selectedPath = path
        viewMode = .notes
    }

    public func openGraph() {
        viewMode = .graph
    }

    static func isoDay(_ date: Date) -> String {
        let comps = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", comps.year ?? 1970, comps.month ?? 1, comps.day ?? 1)
    }

    public func openTasksRoot() {
        drainPendingSaves()
        viewMode = .tasks
    }

    /// Watcher/store-driven selection changes use this so external edits are
    /// never mistaken for user navigation.
    public func recordProgrammaticSelection(path: String?) {
        selectedPath = path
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
            case .tasks:
                viewMode = .tasks
            case .graph:
                viewMode = .graph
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
            case .askNotes:
                showChat = true
            case .newFromTemplate:
                showTemplatePicker = true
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
            editOnOpenPath = note.path
            viewMode = .notes
            try searchIndex.index(note: note)
        } catch {
            errorMessage = "Could not create the linked note: \(error.localizedDescription)"
        }
    }

    private var watcher: GraphWatcher?
    private var syncPoll: Timer?

    public func startWatching() {
        guard watcher == nil else { return }
        watcher = try? GraphWatcher(folder: store.folder, debounce: 0.25) { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.drainPendingSaves()
                try? self.store.reload(preservingOrder: true)
                self.reindex()
            }
        }
        startSyncPolling()
    }

    /// Light poll (2s) that syncs iCloud-driven changes into the store: the
    /// vnode watcher only sees the graph folder's top level, so downloads
    /// materializing in notes/ or daily/ — and remote edits pushed by other
    /// devices — would otherwise go unnoticed until relaunch. The comparison
    /// keeps no-op scans from churning the UI.
    private func startSyncPolling() {
        guard syncPoll == nil else { return }
        let poll = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.syncPollTick()
            }
        }
        RunLoop.main.add(poll, forMode: .common)
        syncPoll = poll
    }

    private func syncPollTick() {
        drainPendingSaves()
        let before = store.notes.map { "\($0.path):\($0.modifiedAt.timeIntervalSince1970)" }
        try? store.reload(preservingOrder: true)
        let after = store.notes.map { "\($0.path):\($0.modifiedAt.timeIntervalSince1970)" }
        if after != before {
            // A file changed underneath us — on iCloud graphs, check whether
            // it was a sync conflict and adopt the newest version if so.
            var adopted = false
            for note in store.notes {
                let url = store.url(for: note.path)
                guard FileManager.default.isUbiquitousItem(at: url) else { continue }
                adopted = CoordinatedFile.adoptNewestConflictIfNewer(url) || adopted
            }
            if adopted {
                try? store.reload(preservingOrder: true)
            }
            reindex()
        }
    }

    // MARK: - Daily notes

    public func openToday() {
        resetAndSeedUITestFixture()
        openDaily(date: Calendar.current.startOfDay(for: Date()))
        viewMode = .daily
    }

    /// UITest fixture: a fresh, deterministic linked graph on every UITest
    /// launch — background runs must never depend on leftover state.
    private func resetAndSeedUITestFixture() {
        guard ProcessInfo.processInfo.arguments.contains(GraphLocation.uiTestArgument) else { return }
        for note in store.notes {
            try? FileManager.default.removeItem(at: store.folder.appendingPathComponent(note.path))
        }
        try? store.reload()
        _ = try? store.createNote(title: "Babbage",
            body: "Designed the [[Analytical Engine]]. Wrote to [[Ada Lovelace]].\n\n#history")
        _ = try? store.createNote(title: "Ada Lovelace",
            body: "Programmed the [[Analytical Engine]]. See [[Babbage]].\n\n#history")
        _ = try? store.createNote(title: "Analytical Engine",
            body: "The machine by [[Babbage]] and programmed by [[Ada Lovelace]].\n\n#computing")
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
            editOnOpenPath = note.path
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

