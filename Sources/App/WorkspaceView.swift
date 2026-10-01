import SwiftUI
import Reflect

struct WorkspaceView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        Group {
            switch appState.viewMode {
            case .daily:
                DailyView()
            case .notes:
                NoteEditorView()
            case .graph:
                GraphCanvasView()
            case .search:
                SearchView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.surface)
    }
}

struct DailyView: View {
    @Environment(AppState.self) private var appState
    @State private var noteText: String = ""
    @State private var isLoaded: Bool = false

    var body: some View {
        VStack(spacing: 0) {
            dailyHeader
            Divider()
            if let note = appState.dailyNote {
                TextEditor(text: $noteText)
                    .font(.system(size: 16, design: .serif))
                    .lineSpacing(6)
                    .scrollContentBackground(.hidden)
                    .frame(maxWidth: 46 * 16)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 16)
                    .frame(maxWidth: .infinity)
                    .onChange(of: noteText) {
                        appState.saveNote(note)
                    }
            } else {
                Text("Loading daily note...")
                    .foregroundStyle(Theme.textMuted)
            }
        }
        .onAppear {
            if let note = appState.dailyNote {
                noteText = note.content
                isLoaded = true
            }
        }
    }

    private var dailyHeader: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(todayLabel)
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(Theme.text)
                Text(todayISO)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textMuted)
            }
            Spacer()
            Button {
                appState.viewMode = .notes
            } label: {
                Text("View All Notes")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.accent)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
    }

    private var todayLabel: String {
        let formatter = DateFormatter()
        formatter.dateStyle = .full
        return formatter.string(from: Date())
    }

    private var todayISO: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: Date())
    }
}

struct NoteEditorView: View {
    @Environment(AppState.self) private var appState
    @State private var titleText: String = ""
    @State private var contentText: String = ""
    @State private var loadedNoteID: String?

    var body: some View {
        Group {
            if let note = appState.selectedNote, note.id == loadedNoteID {
                VStack(spacing: 0) {
                    noteHeader(note)
                    Divider()
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(MarkdownParser.parse(contentText)) { block in
                                markdownBlock(block)
                            }
                        }
                        .frame(maxWidth: 46 * 16)
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 24)
                        .padding(.vertical, 20)
                    }
                }
            } else if appState.selectedNote != nil {
                VStack(spacing: 0) {
                    noteHeader(appState.selectedNote!)
                    Divider()
                    TextEditor(text: $contentText)
                        .font(.system(size: 16, design: .serif))
                        .lineSpacing(6)
                        .scrollContentBackground(.hidden)
                        .frame(maxWidth: 46 * 16)
                        .padding(.horizontal, 24)
                        .padding(.vertical, 16)
                        .frame(maxWidth: .infinity)
                        .onChange(of: contentText) {
                            if let note = appState.selectedNote {
                                appState.saveNote(note)
                            }
                        }
                }
                .onAppear {
                    if let note = appState.selectedNote {
                        titleText = note.title
                        contentText = note.content
                        loadedNoteID = note.id
                    }
                }
            } else {
                emptyState
            }
        }
        .onChange(of: appState.selectedNoteID) {
            if let note = appState.selectedNote {
                titleText = note.title
                contentText = note.content
                loadedNoteID = note.id
            }
        }
    }

    private func noteHeader(_ note: Note) -> some View {
        HStack(spacing: 8) {
            TextField("Note title", text: $titleText)
                .font(.system(size: 20, weight: .medium))
                .textFieldStyle(.plain)
                .onChange(of: titleText) {
                    if let n = appState.selectedNote {
                        var updated = n
                        updated.title = titleText
                        appState.saveNote(updated)
                    }
                }
            Spacer()
            Button {
                appState.deleteNote(note)
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textMuted)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
    }

    @ViewBuilder
    private func markdownBlock(_ block: MarkdownBlock) -> some View {
        Group {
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
            ForEach(block.items, id: \.self) { item in
                HStack(alignment: .top, spacing: 8) {
                    Text("•")
                        .font(.system(size: 16))
                        .foregroundStyle(Theme.text)
                        .frame(width: 16)
                    Text(item)
                        .font(.system(size: 16, design: .serif))
                        .lineSpacing(4)
                        .foregroundStyle(Theme.text)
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
                        .foregroundStyle(Theme.text)
                        .frame(width: 24, alignment: .trailing)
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
            .background(
                RoundedRectangle(cornerRadius: Theme.radius)
                    .fill(Theme.coolgray100)
            )
            .padding(.vertical, 8)
    }

    private func paragraphView(_ block: MarkdownBlock) -> some View {
        Text(block.text)
            .font(.system(size: 16, design: .serif))
            .lineSpacing(6)
            .foregroundStyle(Theme.text)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 4)
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "doc.text")
                .font(.system(size: 40))
                .foregroundStyle(Theme.textMuted)
            Text("No Note Selected")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Theme.textSecondary)
            Text("Select a note from the sidebar or create a new one")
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
                    .background(
                        Capsule().fill(Theme.accent)
                    )
            }
            .buttonStyle(.plain)
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct SearchView: View {
    @Environment(AppState.self) private var appState
    @State private var query: String = ""
    @State private var results: [SearchResult] = []

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.textMuted)
                TextField("Search notes...", text: $query)
                    .font(.system(size: 14))
                    .textFieldStyle(.plain)
                    .onSubmit {
                        performSearch()
                    }
                    .onChange(of: query) {
                        if query.isEmpty {
                            results = []
                        }
                    }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: Theme.radius)
                    .fill(Theme.surfaceSunken)
            )
            .padding(.horizontal, 24)
            .padding(.top, 16)

            Divider().padding(.top, 12)

            if results.isEmpty {
                if query.isEmpty {
                    Text("Type to search")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.textMuted)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 32)
                } else {
                    Text("No results for \"\(query)\"")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.textMuted)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 32)
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(results) { result in
                            Button {
                                appState.selectedNoteID = result.note.id
                                appState.viewMode = .notes
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(result.note.title)
                                        .font(.system(size: 14, weight: .medium))
                                        .foregroundStyle(Theme.text)
                                    if !result.snippet.isEmpty {
                                        Text(result.snippet)
                                            .font(.system(size: 12))
                                            .foregroundStyle(Theme.textSecondary)
                                            .lineLimit(2)
                                    }
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(
                                    RoundedRectangle(cornerRadius: Theme.radiusSm)
                                        .fill(Theme.surfaceSunken)
                                )
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 8)
                }
            }
        }
    }

    private func performSearch() {
        guard !query.isEmpty else { return }
        let notes = appState.store.allNotes
        results = (try? appState.searchIndex.search(query, notes: notes)) ?? []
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

    private func contextForNote(_ note: Note) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                let tags = TagParser.parseAll(from: note.content)
                if !tags.isEmpty {
                    contextSection(title: "TAGS") {
                        HStack(spacing: 6) {
                            ForEach(tags, id: \.self) { tag in
                                Text("#\(tag)")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(Theme.accentSoftText)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(
                                        Capsule().fill(Theme.accentSoft)
                                    )
                            }
                        }
                    }
                }

                let links = WikiLink.parseAll(from: note.content)
                let resolvedLinks = links.compactMap { link -> (String, Note)? in
                    guard let target = appState.store.allNotes.first(where: { $0.title == link.target }) else { return nil }
                    return (link.display, target)
                }
                if !resolvedLinks.isEmpty {
                    contextSection(title: "LINKED NOTES") {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(resolvedLinks, id: \.1.id) { display, target in
                                Button {
                                    appState.selectedNoteID = target.id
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

                let backlinks = appState.store.allNotes.filter { other in
                    other.id != note.id && WikiLink.parseAll(from: other.content).contains { $0.target == note.title }
                }
                if !backlinks.isEmpty {
                    contextSection(title: "BACKLINKS") {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(backlinks) { source in
                                Button {
                                    appState.selectedNoteID = source.id
                                    appState.viewMode = .notes
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: "arrow.down.left")
                                            .font(.system(size: 10))
                                        Text(source.title)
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

                contextSection(title: "METADATA") {
                    VStack(alignment: .leading, spacing: 6) {
                        metadataRow("Created", note.createdAt)
                        metadataRow("Modified", note.modifiedAt)
                        metadataRow("Words", "\(note.content.split(whereSeparator: { $0.isWhitespace }).count)")
                        metadataRow("Characters", "\(note.content.count)")
                    }
                }
            }
            .padding(.horizontal, 16)
        }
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
        }
    }

    private func metadataRow(_ label: String, _ date: Date) -> some View {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return metadataRow(label, formatter.string(from: date))
    }
}
