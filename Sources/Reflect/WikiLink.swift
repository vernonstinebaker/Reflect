import Foundation

public struct WikiLink: Sendable, Equatable, Identifiable {
    public let id: String
    public let target: String
    public let display: String
    public let heading: String?
    public let hasAlias: Bool

    public init(target: String, display: String, heading: String?, hasAlias: Bool) {
        self.id = "\(target)#\(heading ?? "")"
        self.target = target
        self.display = display
        self.heading = heading
        self.hasAlias = hasAlias
    }

    public static func parseAll(from text: String) -> [WikiLink] {
        let pattern = "\\[\\[([^\\[\\]]+)\\]\\]"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let nsText = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: nsText.length))
        var results: [WikiLink] = []
        for match in matches {
            let innerRange = match.range(at: 1)
            let inner = nsText.substring(with: innerRange)
            let parts = inner.components(separatedBy: "|")
            let targetPart = parts[0]
            let displayPart = parts.count > 1 ? parts[1] : nil
            let targetParts = targetPart.components(separatedBy: "#")
            let target = targetParts[0]
            let heading = targetParts.count > 1 ? targetParts[1] : nil
            let display = displayPart ?? target
            results.append(WikiLink(
                target: target,
                display: display,
                heading: heading,
                hasAlias: displayPart != nil
            ))
        }
        return results
    }

    @MainActor
    public static func resolve(target: String, store: NotesStore) -> Note? {
        store.allNotes.first { $0.title == target }
    }
}
