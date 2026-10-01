import Foundation

public enum TagParser: Sendable {
    public static func parseAll(from text: String) -> [String] {
        let pattern = #"(?:^|[\s(])#([A-Za-z0-9_-]+)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let nsText = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: nsText.length))
        var seen = Set<String>()
        var results: [String] = []
        for match in matches {
            let tagRange = match.range(at: 1)
            let tag = nsText.substring(with: tagRange)
            if !seen.contains(tag) {
                seen.insert(tag)
                results.append(tag)
            }
        }
        return results
    }

    @MainActor
    public static func notesWithTag(_ tag: String, store: NotesStore) -> [Note] {
        store.allNotes.filter { note in
            parseAll(from: note.content).contains(tag) || parseAll(from: note.title).contains(tag)
        }
    }

    @MainActor
    public static func allTags(from notes: [Note]) -> [String] {
        var allTags = Set<String>()
        for note in notes {
            allTags.formUnion(parseAll(from: note.content))
            allTags.formUnion(parseAll(from: note.title))
        }
        return allTags.sorted()
    }
}
