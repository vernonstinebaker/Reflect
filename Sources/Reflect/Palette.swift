import Foundation

public struct PaletteEntry: Sendable, Equatable, Identifiable {
    public enum Kind: Sendable, Equatable {
        case note
        case tag
        case command
    }

    public let id: String
    public let kind: Kind
    public let title: String
    public let subtitle: String?
    public let target: String

    public init(id: String, kind: Kind, title: String, subtitle: String? = nil, target: String) {
        self.id = id
        self.kind = kind
        self.title = title
        self.subtitle = subtitle
        self.target = target
    }
}

public enum PaletteCommand: String, CaseIterable, Sendable {
    case today
    case tasks
    case graph
    case newNote = "new-note"
    case settings
    case randomNote = "random"
    case askNotes = "ask-notes"
    case newFromTemplate = "new-template"

    var title: String {
        switch self {
        case .today: return "Today's Note"
        case .tasks: return "Tasks"
        case .graph: return "Show Graph"
        case .newNote: return "New Note"
        case .settings: return "Settings"
        case .randomNote: return "Random Note"
        case .askNotes: return "Ask Your Notes"
        case .newFromTemplate: return "New from Template…"
        }
    }

    var target: String { "cmd.\(rawValue)" }

}

public enum PaletteEngine {
    static let resultLimit = 20

    @MainActor
    public static func entries(query: String, store: GraphStore) -> [PaletteEntry] {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        var results: [(entry: PaletteEntry, rank: Int)] = []
        let notes = store.notes.filter { !$0.isTemplate && !$0.isDaily }

        if trimmed.isEmpty {
            for command in PaletteCommand.allCases {
                results.append((commandEntry(command), 0))
            }
            for note in notes.prefix(5) {
                results.append((noteEntry(note), 1))
            }
        } else if trimmed.hasPrefix("created:"), let day = String(trimmed.dropFirst("created:".count)) as String? {
            // Filter by creation date: created:YYYY-MM-DD (or created:today)
            let iso: String
            if day == "today" {
                let comps = Calendar.current.dateComponents([.year, .month, .day], from: Date())
                iso = String(format: "%04d-%02d-%02d", comps.year ?? 1970, comps.month ?? 1, comps.day ?? 1)
            } else {
                iso = String(day)
            }
            for note in notes where Self.isoDay(note.createdAt) == iso {
                results.append((noteEntry(note), 0))
            }
        } else {
            let key = NoteSource.foldKey(trimmed)
            for note in notes {
                let titleKey = NoteSource.foldKey(note.title)
                let rank: Int?
                if titleKey.hasPrefix(key) {
                    rank = 0
                } else if titleKey.contains(key) {
                    rank = 1
                } else if note.aliases.contains(where: { NoteSource.foldKey($0).contains(key) })
                    || NoteSource.subjectAliases(note.title).contains(where: { NoteSource.foldKey($0).contains(key) }) {
                    rank = 1
                } else if NoteSource.foldKey(note.source).contains(key) {
                    rank = 2
                } else {
                    rank = nil
                }
                if let rank {
                    results.append((noteEntry(note), rank))
                }
            }
            for tag in TagParser.allTags(from: store.notes) where NoteSource.foldKey(tag).contains(key) {
                results.append((PaletteEntry(
                    id: "tag:\(tag)", kind: .tag, title: "#\(tag)", subtitle: "Tag", target: tag), 1))
            }
            for command in PaletteCommand.allCases
            where NoteSource.foldKey(command.title).contains(key) {
                results.append((commandEntry(command), 3))
            }
        }

        return results
            .sorted { lhs, rhs in
                lhs.rank != rhs.rank ? lhs.rank < rhs.rank : lhs.entry.title < rhs.entry.title
            }
            .prefix(resultLimit)
            .map(\.entry)
    }

    static func isoDay(_ date: Date) -> String {
        let comps = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", comps.year ?? 1970, comps.month ?? 1, comps.day ?? 1)
    }

    private static func noteEntry(_ note: GraphNote) -> PaletteEntry {
        PaletteEntry(
            id: "note:\(note.path)",
            kind: .note,
            title: note.displayTitle.isEmpty ? "Untitled" : note.displayTitle,
            subtitle: note.path,
            target: note.path
        )
    }

    private static func commandEntry(_ command: PaletteCommand) -> PaletteEntry {
        PaletteEntry(
            id: command.target,
            kind: .command,
            title: command.title,
            subtitle: "Command",
            target: command.target
        )
    }
}

@MainActor
@Observable
public final class PaletteState {
    public private(set) var entries: [PaletteEntry] = []
    public var selectedIndex: Int = 0
    public var query: String = "" {
        didSet {
            rebuild()
        }
    }

    private let store: GraphStore

    public init(store: GraphStore) {
        self.store = store
        rebuild()
    }

    public var selectedEntry: PaletteEntry? {
        entries.indices.contains(selectedIndex) ? entries[selectedIndex] : nil
    }

    public func moveDown() {
        guard !entries.isEmpty else { return }
        selectedIndex = min(selectedIndex + 1, entries.count - 1)
    }

    public func moveUp() {
        guard !entries.isEmpty else { return }
        selectedIndex = max(selectedIndex - 1, 0)
    }

    public func confirm() -> PaletteEntry? {
        selectedEntry
    }

    private func rebuild() {
        entries = PaletteEngine.entries(query: query, store: store)
        selectedIndex = 0
    }
}
