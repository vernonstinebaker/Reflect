import Foundation

// MARK: - Wiki-link autocomplete

public struct AutocompleteCandidate: Sendable, Equatable, Identifiable {
    public let id: String
    public let title: String
}

public enum AutocompleteEngine {
    /// The pending wiki-link query: the text after the last unterminated `[[`.
    public static func query(in text: String) -> String? {
        guard let open = text.range(of: "[[", options: .backwards)?.lowerBound else { return nil }
        let after = text[text.index(open, offsetBy: 2)...]
        if after.contains("]]") { return nil }
        if after.contains("\n") { return nil }
        if after.contains("[") || after.contains("]") { return nil }
        return String(after)
    }

    @MainActor
    public static func entries(query: String, store: GraphStore) -> [AutocompleteCandidate] {
        let key = NoteSource.foldKey(query)
        var scored: [(AutocompleteCandidate, Int)] = []
        for note in store.notes where !note.isTemplate {
            let titleKeys = ([note.title] + note.aliases + NoteSource.subjectAliases(note.title))
                .map { NoteSource.foldKey($0) }
            let rank: Int?
            if titleKeys.contains(where: { $0.hasPrefix(key) }) {
                rank = 0
            } else if titleKeys.contains(where: { $0.contains(key) }) {
                rank = 1
            } else {
                rank = nil
            }
            if let rank {
                scored.append((AutocompleteCandidate(id: note.path, title: note.title), rank))
            }
        }
        return scored
            .sorted { lhs, rhs in
                lhs.1 != rhs.1 ? lhs.1 < rhs.1 : lhs.0.title < rhs.0.title
            }
            .prefix(8)
            .map(\.0)
    }

    public static func insert(target: String, into text: String) -> String {
        guard let pending = query(in: text) else { return text }
        let withoutQuery = String(text.dropLast("[[".count + pending.count))
        return withoutQuery + "[[" + target + "]]"
    }
}

// MARK: - Find in note

public enum FindInNote {
    public static func ranges(of query: String, in text: String) -> [Range<String.Index>] {
        guard !query.isEmpty else { return [] }
        var ranges: [Range<String.Index>] = []
        var searchStart = text.startIndex
        while let found = text.range(of: query, options: .caseInsensitive, range: searchStart..<text.endIndex) {
            ranges.append(found)
            searchStart = found.upperBound
        }
        return ranges
    }

    public static func next(current: Int, ranges: [Range<String.Index>]) -> Int? {
        guard !ranges.isEmpty else { return nil }
        return (current + 1) % ranges.count
    }
}

// MARK: - Ordered inline runs

public enum InlineStyle: Equatable, Sendable {
    case plain
    case bold
    case italic
    case code
    case link(url: String)
    case wikiLink
}

public struct InlineRun: Equatable, Sendable {
    public let text: String
    public let style: InlineStyle
}

public enum InlineSegmenter {
    public static func runs(in text: String) -> [InlineRun] {
        var runs: [InlineRun] = []
        var plain = ""
        func flushPlain() {
            if !plain.isEmpty {
                runs.append(InlineRun(text: plain, style: inCode ? .code : .plain))
                plain = ""
            }
        }

        var index = text.startIndex
        var inCode = false
        while index < text.endIndex {
            if text[index] == "`" {
                flushPlain()
                inCode.toggle()
                index = text.index(after: index)
                continue
            }
            if inCode {
                plain.append(text[index])
                index = text.index(after: index)
                continue
            }
            if text[index] == "[" {
                // Wiki link or markdown link at this position
                if let wiki = matchWikiLink(at: index, in: text) {
                    flushPlain()
                    runs.append(InlineRun(text: wiki.display, style: .wikiLink))
                    index = wiki.end
                    continue
                }
                // Markdown link [text](url)
                if let link = matchMarkdownLink(at: index, in: text) {
                    flushPlain()
                    runs.append(InlineRun(text: link.text, style: .link(url: link.url)))
                    index = link.end
                    continue
                }
            }
            if text[index] == "*" {
                if text[index...].hasPrefix("**") {
                    if let (content, end) = matchDelimited(at: index, marker: "**", in: text) {
                        flushPlain()
                        runs.append(InlineRun(text: content, style: .bold))
                        index = end
                        continue
                    }
                } else if let (content, end) = matchDelimited(at: index, marker: "*", in: text) {
                    flushPlain()
                    runs.append(InlineRun(text: content, style: .italic))
                    index = end
                    continue
                }
            }
            plain.append(text[index])
            index = text.index(after: index)
        }
        flushPlain()
        return runs
    }

    private static func matchWikiLink(at index: String.Index, in text: String) -> (display: String, end: String.Index)? {
        guard text[index...].hasPrefix("[[") else { return nil }
        var cursor = text.index(index, offsetBy: 2)
        var inner = ""
        while cursor < text.endIndex {
            if text[cursor] == "]" {
                guard text[cursor...].hasPrefix("]]") else { return nil }
                let pipe = inner.firstIndex(of: "|")
                let target = pipe.map { String(inner[..<$0]) } ?? inner
                let alias = pipe.map { String(inner[inner.index(after: $0)...]) }
                return (alias ?? target, text.index(cursor, offsetBy: 2))
            }
            inner.append(text[cursor])
            cursor = text.index(after: cursor)
        }
        return nil
    }

    private static func matchMarkdownLink(at index: String.Index, in text: String) -> (text: String, url: String, end: String.Index)? {
        guard text[index] == "[" else { return nil }
        var cursor = text.index(after: index)
        var label = ""
        while cursor < text.endIndex, text[cursor] != "]" {
            label.append(text[cursor])
            cursor = text.index(after: cursor)
        }
        guard cursor < text.endIndex, text[cursor...].hasPrefix("](") else { return nil }
        cursor = text.index(cursor, offsetBy: 2)
        var url = ""
        while cursor < text.endIndex, text[cursor] != ")" {
            url.append(text[cursor])
            cursor = text.index(after: cursor)
        }
        guard cursor < text.endIndex, text[cursor] == ")" else { return nil }
        return (label, url, text.index(after: cursor))
    }

    private static func matchDelimited(at index: String.Index, marker: String, in text: String) -> (String, String.Index)? {
        guard text[index...].hasPrefix(marker) else { return nil }
        var cursor = text.index(index, offsetBy: marker.count)
        var content = ""
        while cursor < text.endIndex {
            if text[cursor...].hasPrefix(marker) {
                return content.isEmpty ? nil : (content, text.index(cursor, offsetBy: marker.count))
            }
            content.append(text[cursor])
            cursor = text.index(after: cursor)
        }
        return nil
    }
}

// MARK: - Attachments

public enum AttachmentServiceError: Error, Equatable {
    case unsupportedExtension(String)
    case writeFailed(String)
}

public enum AttachmentService {
    @MainActor
    public static func save(data: Data, suggestedName: String, store: GraphStore) throws -> (path: String, insertion: String) {
        let name = suggestedName.trimmingCharacters(in: .whitespacesAndNewlines)
        let `extension` = (name as NSString).pathExtension.lowercased()
        guard !`extension`.isEmpty, GraphPaths.attachmentExtensions.contains(`extension`) else {
            throw AttachmentServiceError.unsupportedExtension(name)
        }

        let base = (name as NSString).deletingPathExtension
        var attempt = 1
        var finalName = name
        while true {
            let candidate = GraphPaths.assetPath("\(attempt == 1 ? base : "\(base)-\(attempt)").\(`extension`)")
            if store.note(path: candidate) == nil,
               !FileManager.default.fileExists(atPath: store.folder.appendingPathComponent(candidate).path) {
                finalName = (candidate as NSString).lastPathComponent
                break
            }
            attempt += 1
        }

        let destination = store.folder.appendingPathComponent(GraphPaths.assetPath(finalName))
        do {
            try FileManager.default.createDirectory(
                at: destination.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try data.write(to: destination, options: .atomic)
        } catch {
            throw AttachmentServiceError.writeFailed(error.localizedDescription)
        }

        let insertion = `extension`.isImageExtension ? "![[\(finalName)]]" : "[[\(finalName)]]"
        return (GraphPaths.assetPath(finalName), insertion)
    }
}

extension String {
    var isImageExtension: Bool {
        ["png", "jpg", "jpeg", "gif", "webp", "avif", "bmp", "svg", "tif", "tiff", "heic"].contains(self)
    }
}
