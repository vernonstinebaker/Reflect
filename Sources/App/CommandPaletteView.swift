import SwiftUI
import Reflect

struct CommandPaletteView: View {
    @Environment(AppState.self) private var appState
    @State private var palette: PaletteState?
    @State private var query: String = ""
    @FocusState private var fieldFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.textMuted)
                TextField("Search notes, tags, and commands…", text: $query)
                    .font(.system(size: 15))
                    .textFieldStyle(.plain)
                    .focused($fieldFocused)
                    .onSubmit { confirm() }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            Divider()

            if let palette {
                if palette.entries.isEmpty {
                    Text("No matches")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.textMuted)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 24)
                } else {
                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVStack(spacing: 1) {
                                ForEach(Array(palette.entries.enumerated()), id: \.element.id) { index, entry in
                                    paletteRow(index, entry: entry)
                                        .id(entry.id)
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 8)
                        }
                        .onChange(of: palette.selectedIndex) { _, newValue in
                            if let entry = palette.entries.indices.contains(newValue) ? palette.entries[newValue] : nil {
                                proxy.scrollTo(entry.id)
                            }
                        }
                    }
                }
            }
        }
        .frame(width: 560, height: 380)
        .background(Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .shadow(color: .black.opacity(0.25), radius: 24, y: 8)
        .onAppear {
            if palette == nil {
                palette = PaletteState(store: appState.store)
            }
            fieldFocused = true
        }
        .onChange(of: query) {
            palette?.query = query
            palette?.selectedIndex = 0
        }
        .onKeyPress(.upArrow) {
            palette?.moveUp()
            return .handled
        }
        .onKeyPress(.downArrow) {
            palette?.moveDown()
            return .handled
        }
        .onKeyPress(.escape) {
            appState.showPalette = false
            return .handled
        }
    }

    private func paletteRow(_ index: Int, entry: PaletteEntry) -> some View {
        let isSelected = palette?.selectedIndex == index
        return Button {
            execute(entry)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: icon(for: entry.kind))
                    .font(.system(size: 12))
                    .foregroundStyle(isSelected ? Theme.accent : Theme.textMuted)
                    .frame(width: 16)
                VStack(alignment: .leading, spacing: 1) {
                    Text(entry.title)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                    if let subtitle = entry.subtitle {
                        Text(subtitle)
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.textMuted)
                            .lineLimit(1)
                    }
                }
                Spacer()
                Text(kindLabel(entry.kind))
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.textMuted)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: Theme.radiusSm)
                    .fill(isSelected ? Theme.accentSoft : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func confirm() {
        if let entry = palette?.confirm() {
            execute(entry)
        }
    }

    private func execute(_ entry: PaletteEntry) {
        appState.handlePalette(entry)
        appState.showPalette = false
    }

    private func icon(for kind: PaletteEntry.Kind) -> String {
        switch kind {
        case .note: return "doc.text"
        case .tag: return "tag"
        case .command: return "command"
        }
    }

    private func kindLabel(_ kind: PaletteEntry.Kind) -> String {
        switch kind {
        case .note: return "Note"
        case .tag: return "Tag"
        case .command: return "Command"
        }
    }
}

struct ShortcutsDialog: View {
    @Environment(\.dismiss) private var dismiss

    private let shortcuts: [(String, String)] = [
        ("⌘K", "Command palette: search notes, tags, commands"),
        ("⌘N", "New note"),
        ("⌘D", "Open today's daily note"),
        ("⌘E", "Toggle edit / preview in the note editor"),
        ("⇧⌘G", "Show graph"),
        ("⌘,", "Settings"),
    ]

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Keyboard Shortcuts")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.text)
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.textMuted)
                }
                .buttonStyle(.plain)
            }
            .padding(16)

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                ForEach(shortcuts, id: \.0) { key, description in
                    HStack(spacing: 12) {
                        Text(key)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(Theme.accentSoftText)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(RoundedRectangle(cornerRadius: 4).fill(Theme.accentSoft))
                        Text(description)
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.textSecondary)
                        Spacer()
                    }
                }
            }
            .padding(16)
        }
        .frame(width: 420)
        .background(Theme.surface)
    }
}
