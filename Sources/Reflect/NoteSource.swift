import Foundation

public enum NoteSource {
    /// One-line body preview for note lists: frontmatter and headings
    /// stripped, remaining lines joined, capped at `limit` characters.
    public static func snippet(in source: String, limit: Int) -> String {
        let body = Frontmatter.split(source).body
        var joined = body
            .components(separatedBy: "\n")
            .filter {
                !$0.trimmingCharacters(in: .whitespaces).isEmpty
                    && !$0.trimmingCharacters(in: .whitespaces).hasPrefix("# ")
            }
            .joined(separator: " ")
        if joined.count > limit {
            joined = String(joined.prefix(limit))
        }
        return joined
    }

    public static func title(in source: String, frontmatterTitle: String? = nil) -> String? {
        if let frontmatterTitle, !frontmatterTitle.trimmingCharacters(in: .whitespaces).isEmpty {
            return frontmatterTitle.trimmingCharacters(in: .whitespaces)
        }
        var inFence = false
        for line in source.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(line)
            if line.hasPrefix("```") {
                inFence.toggle()
                continue
            }
            guard !inFence else { continue }
            if line.hasPrefix("# ") {
                let title = String(line.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                if !title.isEmpty {
                    return title
                }
            }
        }
        return nil
    }

    public static func retitle(_ source: String, to newTitle: String) -> String {
        let split = Frontmatter.split(source)
        var body = split.body
        var lines = body.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var inFence = false
        var replaced = false
        for index in lines.indices {
            let line = lines[index]
            if line.hasPrefix("```") {
                inFence.toggle()
                continue
            }
            guard !inFence else { continue }
            if line.hasPrefix("# ") {
                lines[index] = "# \(newTitle)"
                replaced = true
                break
            }
        }
        if replaced {
            body = lines.joined(separator: "\n")
        } else {
            body = body.isEmpty ? "# \(newTitle)\n" : "# \(newTitle)\n\n\(body)"
        }
        if let raw = split.raw {
            return "---\n\(raw)\n---\n\n\(body)"
        }
        return body
    }

    public static func foldKey(_ value: String) -> String {
        value.precomposedStringWithCanonicalMapping
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
    }

    private static let urlSchemeSentinel = "\u{E000}"

    public static func subjectAliases(_ title: String) -> [String] {
        // Protect scheme separators ("https://") from the `//` alias divider.
        let protected = title.replacingOccurrences(of: "://", with: urlSchemeSentinel)
        return protected
            .components(separatedBy: "//")
            .map { $0.replacingOccurrences(of: urlSchemeSentinel, with: "://") }
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    public static func displayTitle(_ title: String) -> String {
        let primary = subjectAliases(title).first ?? title
        var result = ""
        var inCodeSpan = false
        var segment = ""
        func flushSegment() {
            guard !segment.isEmpty else { return }
            result += flattenLinks(segment)
            segment = ""
        }
        for char in primary {
            if char == "`" {
                flushSegment()
                inCodeSpan.toggle()
                result.append(char)
            } else if inCodeSpan {
                result.append(char)
            } else {
                segment.append(char)
            }
        }
        flushSegment()
        return result
    }

    private static func flattenLinks(_ text: String) -> String {
        var output = text
        if let wiki = try? NSRegularExpression(pattern: #"\[\[([^\[\]\n]*)\]\]"#) {
            let ns = output as NSString
            var replaced = ""
            var cursor = 0
            for match in wiki.matches(in: output, range: NSRange(location: 0, length: ns.length)) {
                replaced += ns.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
                let inner = ns.substring(with: match.range(at: 1))
                let pipe = inner.firstIndex(of: "|")
                let target = pipe.map { String(inner[inner.startIndex..<$0]).trimmingCharacters(in: .whitespaces) } ?? inner.trimmingCharacters(in: .whitespaces)
                let alias = pipe.map { String(inner[inner.index(after: $0)...]).trimmingCharacters(in: .whitespaces) } ?? ""
                if target.isEmpty {
                    replaced += ns.substring(with: match.range)
                } else {
                    replaced += alias.isEmpty ? target : alias
                }
                cursor = match.range.location + match.range.length
            }
            replaced += ns.substring(from: cursor)
            output = replaced
        }
        if let link = try? NSRegularExpression(pattern: #"\[([^\]]+)\]\(([^)]+)\)"#) {
            let ns = output as NSString
            output = link.stringByReplacingMatches(
                in: output,
                range: NSRange(location: 0, length: ns.length),
                withTemplate: "$1"
            )
        }
        return output
    }
}
