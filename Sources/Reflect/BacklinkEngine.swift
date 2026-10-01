import Foundation

public struct Backlink: Sendable, Equatable, Identifiable {
    public let id: String
    public let sourcePath: String
    public let sourceTitle: String
    public let snippet: String
    public let count: Int
}

public enum BacklinkEngine {
    @MainActor
    public static func backlinks(to note: GraphNote, store: GraphStore) -> [Backlink] {
        let targetKeys = Set(
            ([note.title] + note.aliases + NoteSource.subjectAliases(note.title))
                .map { NoteSource.foldKey($0) }
                .filter { !$0.isEmpty }
        )
        guard !targetKeys.isEmpty else { return [] }

        var results: [Backlink] = []
        for source in store.notes where source.path != note.path {
            let links = WikiLink.parseAll(from: source.source)
            let matching = links.filter { targetKeys.contains(NoteSource.foldKey($0.target)) }
            guard !matching.isEmpty else { continue }
            let snippet = snippet(around: matching[0].target, in: source.source)
            results.append(Backlink(
                id: source.path,
                sourcePath: source.path,
                sourceTitle: source.title,
                snippet: snippet,
                count: matching.count
            ))
        }
        return results
    }

    static func snippet(around target: String, in source: String, width: Int = 60) -> String {
        let lowered = source.lowercased()
        let needle = "[[\(target.lowercased())"
        guard let range = lowered.range(of: needle) else {
            return source.prefix(width * 2).replacingOccurrences(of: "\n", with: " ")
        }
        let index = lowered.distance(from: lowered.startIndex, to: range.lowerBound)
        let start = source.index(
            source.startIndex,
            offsetBy: max(0, index - width),
            limitedBy: source.endIndex
        ) ?? source.startIndex
        let end = source.index(
            start,
            offsetBy: width * 3,
            limitedBy: source.endIndex
        ) ?? source.endIndex
        return source[start..<end]
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespaces)
    }
}
