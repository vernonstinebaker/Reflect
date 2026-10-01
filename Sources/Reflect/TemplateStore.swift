import Foundation

public enum TemplateStore {
    @MainActor
    public static func templates(in store: GraphStore) -> [GraphNote] {
        store.notes.filter(\.isTemplate)
    }

    @MainActor
    public static func templateNames(from store: GraphStore) -> [String] {
        templates(in: store).map(\.title).sorted()
    }

    /// Template insertion is verbatim (no variable substitution, matching the
    /// reference) and strips frontmatter metadata such as `title:`.
    public static func insertableBody(of template: GraphNote) -> String {
        let split = Frontmatter.split(template.source)
        return split.body.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    @MainActor
    public static func newNote(from template: GraphNote, title: String, store: GraphStore) throws -> GraphNote {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalTitle = trimmedTitle.isEmpty ? template.title : trimmedTitle
        let note = try store.createNote(title: finalTitle, body: insertableBody(of: template))
        return note
    }

    @MainActor
    public static func insert(_ template: GraphNote, into note: GraphNote, store: GraphStore) throws {
        let split = Frontmatter.split(note.source)
        var body = split.body
        let templateBody = insertableBody(of: template)
        let templateTitle = template.title
        let bodyWithoutHeading = templateBody
            .components(separatedBy: "\n")
            .drop { $0.trimmingCharacters(in: .whitespaces).hasPrefix("# ") }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        body += "\n\n\(templateTitle)\n\n\(bodyWithoutHeading)\n"
        let source = split.raw == nil ? body : "---\n\(split.raw!)\n---\n\n\(body)"
        try store.save(path: note.path, source: source)
    }
}
