import SwiftUI
import Reflect
#if os(iOS)
import UniformTypeIdentifiers
#endif

struct WorkspaceView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        Group {
            switch appState.viewMode {
            case .daily:
                DailyView()
            case .notes:
                NoteEditorView()
            case .tasks:
                TasksView()
            case .graph:
                GraphWorkspaceView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.surface)
        // Preview wiki links navigate in-window: reflect:// URLs route through
        // the deep-link handler (same path as the BACKLINKS panel) instead of
        // LaunchServices opening a second window.
        .environment(\.openURL, OpenURLAction { url in
            if url.scheme == "reflect", let link = DeepLinkRouter.parse(url) {
                appState.handleDeepLink(link)
                return .handled
            }
            return .systemAction
        })
    }
}

struct DailyView: View {
    @Environment(AppState.self) private var appState
    @State private var bodyText = ""
    @State private var loadedPath: String?
    @State private var audio = AudioMemoController()
    #if os(iOS)
    // Dev/UI-test affordance: launch with -uitest-expand-calendar to start
    // with the month grid visible.
    @State private var showCalendar = ProcessInfo.processInfo
        .arguments.contains("-uitest-expand-calendar")
    #endif
    @FocusState private var editorFocused: Bool

    #if os(iOS)
    private var calendarToggle: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.2)) { showCalendar.toggle() }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "calendar")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.accentSoftText)
                Text("Calendar")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Theme.text)
                Spacer()
                // Convention: right = collapsed, down = expanded.
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.textMuted)
                    .rotationEffect(.degrees(showCalendar ? 90 : 0))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
    #endif

    var body: some View {
        VStack(spacing: 0) {
            #if os(iOS)
            // The right-hand context sidebar has no iOS equivalent — offer
            // the month calendar above the date navigation, as a full-width
            // toggle row (not a nested disclosure).
            calendarToggle
            if showCalendar {
                Divider()
                NoteCalendarView()
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
            }
            Divider()
            #endif
            dailyHeader
            Divider()
            if appState.selectedNote != nil {
                TextEditor(text: $bodyText)
                    .focused($editorFocused)
                    .font(.system(size: 16, design: .serif))
                    .lineSpacing(6)
                    .scrollContentBackground(.hidden)
                    .frame(maxWidth: 46 * 16)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 16)
                    .frame(maxWidth: .infinity)
                    .onChange(of: bodyText) {
                        if let path = appState.selectedPath {
                            appState.saveBody(path: path, body: bodyText)
                        }
                    }
            } else {
                Text("No daily note for this day yet.")
                    .foregroundStyle(Theme.textMuted)
            }
        }
        .toolbar {
            // Apple Notes pattern: a green check finishes editing.
            #if os(iOS)
            ToolbarItem(placement: .topBarTrailing) {
                if editorFocused {
                    Button {
                        editorFocused = false
                    } label: {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 17))
                            .foregroundStyle(.green)
                    }
                }
            }
            #endif
        }
        .onAppear {
            appState.openDaily(date: appState.selectedDate)
            loadBody()
        }
        .onChange(of: appState.selectedDate) {
            appState.openDaily(date: appState.selectedDate)
            loadBody()
        }
        .onChange(of: appState.selectedPath) {
            loadBody()
        }
    }

    private func loadBody() {
        guard let path = appState.selectedPath, loadedPath != path else { return }
        bodyText = appState.store.body(of: path)
        loadedPath = path
    }

    private var dailyHeader: some View {
        HStack(spacing: 12) {
            Button {
                appState.previousDay()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.textSecondary)
            }
            .buttonStyle(.plain)

            Text(dayLabel)
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(Theme.text)

            Button {
                appState.nextDay()
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.textSecondary)
            }
            .buttonStyle(.plain)

            Button {
                appState.openToday()
            } label: {
                Text("Today")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.accent)
            }
            .buttonStyle(.plain)

            Button {
                audio.toggle(appState: appState)
            } label: {
                Image(systemName: audio.phase == .recording ? "stop.circle.fill" : "mic.circle")
                    .font(.system(size: 14))
                    .foregroundStyle(audio.phase == .recording ? Theme.indigo600 : Theme.textSecondary)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("micButton")
            .help(audio.phase == .recording ? "Stop and transcribe" : "Record a voice memo")

            Spacer()

        }
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
    }

    private var dayLabel: String {
        let formatter = DateFormatter()
        formatter.dateStyle = .full
        return formatter.string(from: appState.selectedDate)
    }
}

struct NoteEditorView: View {
    @Environment(AppState.self) private var appState
    @State private var bodyText = ""
    @State private var loadedNoteID: String?
    @State private var isPreview = false
    @State private var showFind = false
    @State private var findQuery = ""
    @State private var findIndex = 0
    #if os(iOS)
    @State private var showContext = false
    @State private var showAttachmentPicker = false
    #endif
    @FocusState private var editorFocused: Bool

    private var autocompleteQuery: String? {
        isPreview ? nil : AutocompleteEngine.query(in: bodyText)
    }

    var body: some View {
        Group {
            if let note = appState.selectedNote {
                VStack(spacing: 0) {
                    editorHeader(note)
                    Divider()
                    if isPreview {
                        ScrollView {
                            MarkdownBlocksView(markdown: bodyText)
                                .frame(maxWidth: 46 * 16)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 24)
                                .padding(.vertical, 20)
                        }
                        // Identifier gives UI tests a bounded subtree: whole-
                        // tree queries are too slow once linked Texts exist
                        // (SwiftUI resolves the a11y link rotor per text).
                        .accessibilityIdentifier("previewContainer")
                    } else {
                        editorStack
                    }
                    if showFind, findBarVisible {
                        FindBar(
                            query: $findQuery,
                            index: $findIndex,
                            matchCount: FindInNote.ranges(of: findQuery, in: bodyText).count,
                            onNext: { advanceFind() }
                        )
                    }
                }
                .toolbar {
                    #if os(iOS)
                    ToolbarItem(placement: .topBarTrailing) {
                        if editorFocused {
                            Button {
                                editorFocused = false
                            } label: {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 17))
                            }
                        }
                    }
                    #endif
                }
                #if os(iOS)
                .sheet(isPresented: $showContext) {
                    NavigationStack {
                        ScrollView {
                            ContextSidebarView()
                        }
                        .navigationTitle("Context")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("Done") { showContext = false }
                            }
                        }
                    }
                    .presentationDetents([.medium, .large])
                }
                .fileImporter(
                    isPresented: $showAttachmentPicker,
                    allowedContentTypes: [.data],
                    allowsMultipleSelection: false
                ) { result in
                    importAttachment(result, to: appState.selectedPath)
                }
                #endif
                .onAppear { loadIfNeeded(note) }
                .onChange(of: appState.selectedPath) {
                    loadIfNeeded(appState.selectedNote)
                }
                .onKeyPress { press in
                    if press.key == KeyEquivalent("f") && press.modifiers.contains(.command) {
                        showFind = true
                        return .handled
                    }
                    return .ignored
                }
            } else {
                emptyState
            }
        }
    }

    private var findBarVisible: Bool {
        appState.selectedNote != nil && !isPreview
    }

    private func advanceFind() {
        let ranges = FindInNote.ranges(of: findQuery, in: bodyText)
        findIndex = FindInNote.next(current: findIndex, ranges: ranges) ?? 0
    }

    private var editorStack: some View {
        ZStack(alignment: .bottom) {
            TextEditor(text: $bodyText)
                .font(.system(size: 16, design: .serif))
                .lineSpacing(6)
                .scrollContentBackground(.hidden)
                .frame(maxWidth: 46 * 16)
                .padding(.horizontal, 24)
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity)
                .onChange(of: bodyText) {
                    if let path = appState.selectedPath {
                        appState.saveBody(path: path, body: bodyText)
                    }
                }
            if let query = autocompleteQuery {
                autocompleteBar(query)
                    .padding(.bottom, 8)
            }
        }
    }

    private func autocompleteBar(_ query: String) -> some View {
        let candidates = AutocompleteEngine.entries(query: query, store: appState.store)
        return Group {
            if !candidates.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "link")
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.textMuted)
                    ForEach(candidates) { candidate in
                        Button {
                            bodyText = AutocompleteEngine.insert(target: candidate.title, into: bodyText)
                        } label: {
                            Text(candidate.title)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(Theme.accentSoftText)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Capsule().fill(Theme.accentSoft))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: Theme.radius)
                        .fill(Theme.surface)
                        .shadow(color: .black.opacity(0.15), radius: 8, y: 2)
                )
                .padding(.horizontal, 24)
            }
        }
    }

    private func loadIfNeeded(_ note: GraphNote?) {
        guard let note, loadedNoteID != note.id else { return }
        bodyText = appState.store.body(of: note.path)
        loadedNoteID = note.id
        // New notes open in Edit; existing notes open in View (preview).
        if appState.editOnOpenPath == note.path {
            isPreview = false
            appState.editOnOpenPath = nil
        } else {
            isPreview = true
        }
    }

    private func editorHeader(_ note: GraphNote) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(note.displayTitle.isEmpty ? "Untitled" : note.displayTitle)
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                Text(note.path)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textMuted)
                    .lineLimit(1)
            }
            Spacer()
            headerButton(isPreview ? "pencil" : "eye", help: isPreview ? "Edit" : "Preview") {
                isPreview.toggle()
            }
            headerButton("paperclip", help: "Attach a file") {
                #if os(macOS)
                attachFile(to: note.path)
                #else
                showAttachmentPicker = true
                #endif
            }
            #if os(iOS)
            // No right-hand context pane on iPhone — the sheet carries the
            // calendar, similar notes, tags, linked notes, and backlinks.
            headerButton("info.circle", help: "Context") {
                showContext = true
            }
            .accessibilityIdentifier("contextButton")
            #endif
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
    }

    private func headerButton(_ icon: String, help: String, action: @escaping () -> Void) -> some View {
        Button {
            action()
        } label: {
            Image(systemName: icon)
                .font(.system(size: 15))
                .foregroundStyle(Theme.textSecondary)
                .frame(width: 30, height: 30)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(icon)
        .help(help)
    }

    private func attachFile(to path: String) {
        #if os(macOS)
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            do {
                let data = try Data(contentsOf: url)
                let (attachmentPath, insertion) = try AttachmentService.save(
                    data: data, suggestedName: url.lastPathComponent, store: appState.store)
                _ = attachmentPath
                bodyText += "\n\n" + insertion + "\n"
                appState.saveBody(path: path, body: bodyText)
            } catch {
                appState.errorMessage = "Could not attach the file: \(error.localizedDescription)"
            }
        }
        #endif
    }

    #if os(iOS)
    /// Document-picker attachment: copies the picked file into assets/ and
    /// appends the markdown link.
    private func importAttachment(_ result: Result<[URL], Error>, to path: String?) {
        guard let path else { return }
        switch result {
        case .failure(let error):
            appState.errorMessage = "Could not attach the file: \(error.localizedDescription)"
        case .success(let urls):
            guard let url = urls.first else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                let data = try Data(contentsOf: url)
                let (_, insertion) = try AttachmentService.save(
                    data: data, suggestedName: url.lastPathComponent, store: appState.store)
                bodyText += "\n\n" + insertion + "\n"
                appState.saveBody(path: path, body: bodyText)
            } catch {
                appState.errorMessage = "Could not attach the file: \(error.localizedDescription)"
            }
        }
    }
    #endif

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "doc.text")
                .font(.system(size: 40))
                .foregroundStyle(Theme.textMuted)
            Text("No Note Selected")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Theme.textSecondary)
            Text("Select a note from the list on the left, or create a new one")
                .font(.system(size: 12))
                .foregroundStyle(Theme.textMuted)
            Button {
                appState.createNote()
            } label: {
                Text("New Note")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(Theme.accent))
            }
            .buttonStyle(.plain)
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct MarkdownBlocksView: View {
    let markdown: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(MarkdownParser.parse(markdown)) { block in
                markdownBlock(block)
            }
        }
    }

    @ViewBuilder
    private func markdownBlock(_ block: MarkdownBlock) -> some View {
        switch block.type {
        case .heading(let level):
            headingView(block, level: level)
        case .paragraph:
            paragraphView(block)
        case .unorderedList:
            unorderedListView(block)
        case .orderedList:
            orderedListView(block)
        case .codeBlock:
            codeBlockView(block)
        }
    }

    private func headingView(_ block: MarkdownBlock, level: Int) -> some View {
        let font: Font
        if level == 1 { font = .system(size: 24, weight: .bold) }
        else if level == 2 { font = .system(size: 20, weight: .semibold) }
        else if level == 3 { font = .system(size: 17, weight: .semibold) }
        else { font = .system(size: 15, weight: .semibold) }
        return Text(block.text)
            .font(font)
            .foregroundStyle(Theme.text)
            .padding(.top, level == 1 ? 16 : 12)
            .padding(.bottom, 4)
    }

    private func unorderedListView(_ block: MarkdownBlock) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(block.items.enumerated()), id: \.offset) { index, item in
                HStack(alignment: .top, spacing: 8) {
                    if let checked = block.taskChecks.indices.contains(index) ? block.taskChecks[index] : nil {
                        Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 15))
                            .foregroundStyle(checked ? Theme.accent : Theme.textMuted)
                            .frame(width: 16)
                    } else {
                        Text("•")
                            .font(.system(size: 16))
                            .foregroundStyle(Theme.text)
                            .frame(width: 16)
                    }
                    Text(item)
                        .font(.system(size: 16, design: .serif))
                        .lineSpacing(4)
                        .strikethrough(block.taskChecks.indices.contains(index) && block.taskChecks[index] == true)
                        .foregroundStyle(block.taskChecks.indices.contains(index) && block.taskChecks[index] == true ? Theme.textMuted : Theme.text)
                }
            }
        }
        .padding(.vertical, 8)
    }

    private func orderedListView(_ block: MarkdownBlock) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(block.items.enumerated()), id: \.offset) { index, item in
                HStack(alignment: .top, spacing: 8) {
                    Text("\(index + 1).")
                        .font(.system(size: 16))
                        .frame(width: 24, alignment: .trailing)
                        .foregroundStyle(Theme.text)
                    Text(item)
                        .font(.system(size: 16, design: .serif))
                        .lineSpacing(4)
                        .foregroundStyle(Theme.text)
                }
            }
        }
        .padding(.vertical, 8)
    }

    private func codeBlockView(_ block: MarkdownBlock) -> some View {
        Text(block.text)
            .font(.system(size: 13, design: .monospaced))
            .foregroundStyle(Theme.coolgray800)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Theme.radius).fill(Theme.coolgray100))
            .padding(.vertical, 8)
    }

    private func paragraphView(_ block: MarkdownBlock) -> some View {
        inlineText(block.text, size: 16)
            .lineSpacing(6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 4)
    }

    private func inlineText(_ text: String, size: CGFloat) -> Text {
        let runs = InlineSegmenter.runs(in: text)
        guard !runs.isEmpty else { return Text("") }
        // AttributedString (not Text concatenation) so `.link` attributes work:
        // wiki links navigate via the reflect:// router, markdown links open
        // their URL.
        var attributed = AttributedString()
        for run in runs {
            var font = Font.system(size: size, design: .serif)
            var color = Theme.text
            var linkURL: URL?
            var bg: Color?
            var underline = false

            switch run.style {
            case .plain:
                break
            case .bold:
                font = .system(size: size, weight: .bold, design: .serif)
            case .italic:
                font = .system(size: size, design: .serif).italic()
            case .code:
                font = .system(size: size - 3, design: .monospaced)
                color = Theme.accentSoftText
                bg = Theme.codeBackground
            case .link(let urlString):
                linkURL = URL(string: urlString)
                color = Theme.accent
                underline = true
            case .wikiLink:
                linkURL = DeepLinkRouter.wikiLinkURL(target: run.text)
                color = Theme.accent
            }

            var container = AttributeContainer()
            container.font = font
            container.foregroundColor = color
            if let linkURL {
                container.link = linkURL
                container.underlineStyle = underline ? .single : nil
            }
            if let bg {
                container.backgroundColor = bg
            }

            attributed += AttributedString(run.text, attributes: container)
        }
        return Text(attributed)
    }
}

struct FindBar: View {
    @Binding var query: String
    @Binding var index: Int
    let matchCount: Int
    let onNext: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11))
                .foregroundStyle(Theme.textMuted)
            TextField("Find in note", text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .focused($focused)
                .onSubmit { onNext() }
            Text(matchCount == 0 ? "no matches" : "\(min(index + 1, matchCount))/\(matchCount)")
                .font(.system(size: 10))
                .foregroundStyle(Theme.textMuted)
            Button {
                onNext()
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.textSecondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Theme.surfaceSunken)
        .onAppear { focused = true }
    }
}

struct GraphWorkspaceView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        let graph = GraphBuilder.build(store: appState.store)
        GraphCanvasView(graph: graph)
    }
}

struct ContextSidebarView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        VStack(spacing: 0) {
            Text("CONTEXT")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.textMuted)
                .tracking(0.04)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.top, 16)
                .padding(.bottom, 12)

            NoteCalendarView()
                .padding(.horizontal, 12)
                .padding(.bottom, 14)

            if let note = appState.selectedNote {
                contextForNote(note)
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "info.circle")
                        .font(.system(size: 24))
                        .foregroundStyle(Theme.textMuted)
                    Text("Select a note to see its context")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textMuted)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Theme.surfaceSunken)
    }

    private func contextForNote(_ note: GraphNote) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if note.isDaily {
                    CalendarSectionView()
                }
                SimilarNotesSection(note: note)
                let tags = TagParser.parseAll(from: note.source)
                if !tags.isEmpty {
                    contextSection(title: "TAGS") {
                        HStack(spacing: 6) {
                            ForEach(tags, id: \.self) { tag in
                                Text("#\(tag)")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(Theme.accentSoftText)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Capsule().fill(Theme.accentSoft))
                            }
                        }
                    }
                }

                let links = WikiLink.parseAll(from: note.source)
                let resolvedLinks = links.compactMap { link -> (String, GraphNote)? in
                    guard let target = appState.store.resolve(title: link.target) else { return nil }
                    return (link.display, target)
                }
                if !resolvedLinks.isEmpty {
                    contextSection(title: "LINKED NOTES") {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(resolvedLinks, id: \.1.path) { display, target in
                                Button {
                                    appState.selectedPath = target.path
                                    appState.viewMode = .notes
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: "arrow.up.right")
                                            .font(.system(size: 10))
                                        Text(display)
                                            .font(.system(size: 12))
                                        Spacer()
                                    }
                                    .foregroundStyle(Theme.accent)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                let backlinks = BacklinkEngine.backlinks(to: note, store: appState.store)
                if !backlinks.isEmpty {
                    contextSection(title: "BACKLINKS") {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(backlinks) { backlink in
                                Button {
                                    appState.selectedPath = backlink.sourcePath
                                    appState.viewMode = .notes
                                } label: {
                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 6) {
                                            Image(systemName: "arrow.down.left")
                                                .font(.system(size: 10))
                                            Text(backlink.sourceTitle)
                                                .font(.system(size: 12, weight: .medium))
                                            if backlink.count > 1 {
                                                Text("\(backlink.count)")
                                                    .font(.system(size: 10))
                                                    .foregroundStyle(Theme.textMuted)
                                            }
                                            Spacer()
                                        }
                                        .foregroundStyle(Theme.accent)
                                        Text(backlink.snippet)
                                            .font(.system(size: 11))
                                            .foregroundStyle(Theme.textSecondary)
                                            .lineLimit(2)
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                let unresolved = unresolvedLinks(for: note)
                if !unresolved.isEmpty {
                    contextSection(title: "UNRESOLVED LINKS") {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(unresolved, id: \.self) { target in
                                Button {
                                    appState.openOrCreateLink(target: target)
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: "plus.circle")
                                            .font(.system(size: 10))
                                        Text(target)
                                            .font(.system(size: 12))
                                        Spacer()
                                    }
                                    .foregroundStyle(Theme.accent)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                contextSection(title: "ACTIONS") {
                    HStack(spacing: 8) {
                        Button {
                            appState.deleteNote(path: note.path)
                        } label: {
                            Label("Delete", systemImage: "trash")
                                .font(.system(size: 11))
                                .foregroundStyle(Theme.textSecondary)
                        }
                        .buttonStyle(.plain)
                    }
                }

                contextSection(title: "METADATA") {
                    VStack(alignment: .leading, spacing: 6) {
                        metadataRow("Path", note.path)
                        metadataRow("Modified", formatDate(note.modifiedAt))
                        metadataRow("Words", "\(note.source.split(whereSeparator: { $0.isWhitespace }).count)")
                    }
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private func unresolvedLinks(for note: GraphNote) -> [String] {
        var seen = Set<String>()
        var unresolved: [String] = []
        for link in WikiLink.parseAll(from: note.source) where !seen.contains(link.target.lowercased()) {
            seen.insert(link.target.lowercased())
            if appState.store.resolve(title: link.target) == nil {
                unresolved.append(link.target)
            }
        }
        return unresolved
    }

    private func contextSection(title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Theme.textMuted)
                .tracking(0.04)
            content()
        }
    }

    private func metadataRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(Theme.textMuted)
            Spacer()
            Text(value)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Theme.text)
                .lineLimit(1)
        }
    }

    private func formatDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
}


struct NotesListPane: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("ALL NOTES")
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(0.04)
                    .foregroundStyle(Theme.textMuted)
                Spacer()
                Text("\(appState.filteredNotes.count)")
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.textMuted)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)

            if appState.filteredNotes.isEmpty {
                Text("Nothing here")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textMuted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 1) {
                        ForEach(appState.filteredNotes, id: \.path) { note in
                            row(AllNotesRow(note: note))
                        }
                    }
                    .padding(.horizontal, 8)
                }
            }
        }
        .background(Theme.surfaceSunken)
    }

    private func row(_ row: AllNotesRow) -> some View {
        Button {
            appState.selectedPath = row.path
            appState.viewMode = .notes
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    if row.pinned {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 8))
                            .foregroundStyle(Theme.accent)
                    }
                    Text(row.title)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                    Spacer()
                    Text(Self.dateText(row.updatedAt))
                        .font(.system(size: 9))
                        .foregroundStyle(Theme.textMuted)
                }
                if !row.snippet.isEmpty {
                    Text(row.snippet)
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
                if !row.tags.isEmpty {
                    HStack(spacing: 3) {
                        ForEach(row.tags.prefix(3), id: \.self) { tag in
                            Text("#\(tag)")
                                .font(.system(size: 8, weight: .medium))
                                .foregroundStyle(Theme.accentSoftText)
                        }
                    }
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: Theme.radiusSm)
                    .fill(appState.selectedPath == row.path ? Theme.accentSoft : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private static func dateText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d"
        return formatter.string(from: date)
    }
}

import NaturalLanguage
import UniformTypeIdentifiers

/// Top-5 semantically related notes for the selection, powered by the
/// configured embeddings source (Apple on-device by default — works offline
/// with no key). Results are cached; new notes are embedded lazily.
struct SimilarNotesSection: View {
    let note: GraphNote
    @Environment(AppState.self) private var appState
    @State private var similar: [SearchResult] = []
    @State private var loadTask: Task<Void, Never>?

    var body: some View {
        Group {
            if !similar.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("SIMILAR NOTES")
                        .font(.system(size: 10, weight: .semibold))
                        .tracking(0.04)
                        .foregroundStyle(Theme.textMuted)
                    ForEach(similar) { result in
                        Button {
                            appState.selectedPath = result.note.path
                            appState.viewMode = .notes
                        } label: {
                            Text(result.note.displayTitle)
                                .font(.system(size: 12))
                                .foregroundStyle(Theme.accent)
                                .lineLimit(1)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .task(id: note.path) {
            loadTask?.cancel()
            // Snapshot inputs on the main actor...
            let current = note
            let candidates = appState.store.notes.filter { !$0.isTemplate && $0.path != current.path }
            let folder = appState.store.folder
            let config = AIProviderConfigStore().config.sanitized

            // ...then do all embedding work OFF the main actor — NLEmbedding
            // initialization can block for a long time on first use, which
            // previously froze the whole app right after opening a note.
            loadTask = Task.detached(priority: .utility) {
                let searcher = SemanticSearch(
                    indexDirectory: config.embeddingsCacheDirectory(fallback: folder),
                    provider: EmbeddingsResolver.provider(for: config))
                for candidate in candidates where searcher.chunkCount(noteID: candidate.id) == 0 {
                    try? await searcher.index(note: candidate)
                    if Task.isCancelled { return }
                }
                let results = (try? await searcher.search(
                    String(current.source.prefix(400)), notes: candidates
                )) ?? []
                let top = results
                    .prefix(5)
                    .map { SearchResult(id: $0.id, note: $0.note, snippet: $0.snippet) }
                await MainActor.run { [weak appState] in
                    _ = appState
                    similar = top
                }
            }
        }
        .onDisappear { loadTask?.cancel() }
    }
}
