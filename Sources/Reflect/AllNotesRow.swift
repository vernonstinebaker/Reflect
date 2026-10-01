import Foundation

public struct AllNotesRow: Sendable, Equatable, Identifiable {
    public let id: String
    public let path: String
    public let title: String
    public let snippet: String
    public let tags: [String]
    public let updatedAt: Date
    public let pinned: Bool

    public init(note: GraphNote) {
        self.id = note.path
        self.path = note.path
        self.title = note.displayTitle.isEmpty ? "Untitled" : note.displayTitle
        let body = Frontmatter.split(note.source).body
        self.snippet = body
            .components(separatedBy: "\n")
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty && !$0.hasPrefix("# ") }
            .joined(separator: " ")
        self.tags = TagParser.parseAll(from: body)
        self.updatedAt = note.modifiedAt
        self.pinned = note.pinned.isPinned
    }
}
