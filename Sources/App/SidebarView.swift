import SwiftUI
import Reflect

struct SidebarView: View {
    @Environment(AppState.self) private var appState
    @State private var noteFilter = ""

    var body: some View {
        VStack(spacing: 0) {
            headerSection
            viewModeSection
            Divider()
            notesSection
            filterField
        }
        .background(Theme.surfaceSunken)
    }

    private var headerSection: some View {
        HStack(spacing: 8) {
            Image(systemName: "brain.head.profile")
                .font(.title3)
                .foregroundStyle(Theme.accent)
            Menu {
                ForEach(appState.registry.recents) { record in
                    Button(record.name) {
                        appState.switchGraph(to: URL(fileURLWithPath: record.id), name: record.name)
                    }
                }
                Divider()
                Button("Choose Notes Folder…") {
                    appState.showSettings = true
                }
            } label: {
                HStack(spacing: 4) {
                    Text(appState.store.folder.lastPathComponent)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(Theme.textMuted)
                }
            }
            .menuStyle(.borderlessButton)
            .frame(maxWidth: .infinity, alignment: .leading)
            Spacer()
            Button {
                appState.showSettings = true
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.textMuted)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 8)
    }

    private var viewModeSection: some View {
        VStack(spacing: 2) {
            sidebarItem(icon: "sun.max", label: "Daily", mode: .daily)
            sidebarItem(icon: "checklist", label: "Tasks", mode: .tasks)
            sidebarItem(icon: "point.3.connected.trianglepath.dotted", label: "Graph", mode: .graph)
        }
        .padding(.horizontal, 8)
        .padding(.bottom, 4)
    }

    private var notesSection: some View {
        VStack(spacing: 0) {
            HStack {
                Text("NOTES")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.textMuted)
                    .tracking(0.04)
                if let day = appState.selectedDayFilter {
                    Button {
                        appState.selectedDayFilter = nil
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "calendar")
                                .font(.system(size: 8))
                            Text(day)
                                .font(.system(size: 9, weight: .medium))
                            Image(systemName: "xmark")
                                .font(.system(size: 7, weight: .semibold))
                        }
                        .foregroundStyle(Theme.accentSoftText)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Theme.accentSoft))
                    }
                    .buttonStyle(.plain)
                    .help("Clear the day filter")
                }
                Spacer()
                Button {
                    appState.createNote()
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.textMuted)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 4)

            ScrollView {
                LazyVStack(spacing: 1) {
                    if visibleNotes.isEmpty {
                        Text(noteFilter.isEmpty ? "No notes yet" : "No matches")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.textMuted)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 12)
                    } else {
                        ForEach(visibleNotes, id: \.path) { note in
                            noteRow(note)
                        }
                    }
                }
                .padding(.horizontal, 8)
            }
        }
    }

    private var visibleNotes: [GraphNote] {
        guard !noteFilter.isEmpty else { return appState.filteredNotes }
        let query = noteFilter.lowercased()
        return appState.filteredNotes.filter {
            $0.title.lowercased().contains(query)
                || $0.source.lowercased().contains(query)
                || $0.aliases.contains { $0.lowercased().contains(query) }
        }
    }

    private var filterField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 10))
                .foregroundStyle(Theme.textMuted)
            TextField("Filter notes", text: $noteFilter)
                .font(.system(size: 12))
                .textFieldStyle(.plain)
            if !noteFilter.isEmpty {
                Button {
                    noteFilter = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.textMuted)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Theme.surfaceSunken)
    }

    private func sidebarItem(icon: String, label: String, mode: ViewMode) -> some View {
        Button {
            if mode == .daily {
                appState.openToday()
            } else if mode == .graph {
                appState.openGraph()
            } else {
                appState.viewMode = mode
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 13))
                    .frame(width: 18)
                Text(label)
                    .font(.system(size: 13, weight: .medium))
                Spacer()
            }
            .foregroundStyle(appState.viewMode == mode ? Theme.text : Theme.textSecondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: Theme.radiusSm)
                    .fill(appState.viewMode == mode ? Theme.accentSoft : .clear)
            )
        }
        .buttonStyle(.plain)
    }

    private func noteRow(_ note: GraphNote) -> some View {
        Button {
            appState.openNote(path: note.path)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(note.displayTitle.isEmpty ? "Untitled" : note.displayTitle)
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(1)
                        .foregroundStyle(Theme.text)
                    Spacer()
                    Text(formattedDate(note.modifiedAt))
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.textMuted)
                }
                let snippet = Frontmatter.split(note.source).body
                    .components(separatedBy: "\n")
                    .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty && !$0.trimmingCharacters(in: .whitespaces).hasPrefix("# ") }
                    .joined(separator: " ")
                if !snippet.isEmpty {
                    Text(snippet)
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(2)
                }
                let tags = TagParser.parseAll(from: note.source)
                if !tags.isEmpty {
                    HStack(spacing: 4) {
                        ForEach(tags.prefix(3), id: \.self) { tag in
                            Text("#\(tag)")
                                .font(.system(size: 9, weight: .medium))
                                .foregroundStyle(Theme.accentSoftText)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(Theme.accentSoft))
                        }
                        if tags.count > 3 {
                            Text("+\(tags.count - 3)")
                                .font(.system(size: 9))
                                .foregroundStyle(Theme.textMuted)
                        }
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: Theme.radiusSm)
                    .fill(appState.selectedPath == note.path ? Theme.accentSoft : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(role: .destructive) {
                appState.deleteNote(path: note.path)
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }

    private func tagPill(_ tag: String) -> some View {
        Button {
            appState.selectedTag = appState.selectedTag == tag ? nil : tag
            appState.viewMode = .notes
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "tag.fill")
                    .font(.system(size: 9))
                Text("#\(tag)")
                    .font(.system(size: 11, weight: .medium))
            }
            .foregroundStyle(appState.selectedTag == tag ? Color.white : Theme.textSecondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(
                Capsule().fill(appState.selectedTag == tag ? Theme.accent : Theme.coolgray100)
            )
        }
        .buttonStyle(.plain)
    }

    private func formattedDate(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) {
            let formatter = DateFormatter()
            formatter.timeStyle = .short
            return formatter.string(from: date)
        } else if calendar.isDateInYesterday(date) {
            return "Yesterday"
        } else {
            let formatter = DateFormatter()
            formatter.dateStyle = .medium
            return formatter.string(from: date)
        }
    }
}
