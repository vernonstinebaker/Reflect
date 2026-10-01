import Foundation

public struct FrontmatterData: Sendable, Equatable {
    public var id: String?
    public var title: String?
    public var aliases: [String]
    public var isPrivate: Bool

    public init(id: String? = nil, title: String? = nil, aliases: [String] = [], isPrivate: Bool = false) {
        self.id = id
        self.title = title
        self.aliases = aliases
        self.isPrivate = isPrivate
    }
}

public enum PinState: Sendable, Equatable {
    case unpinned
    case pinned
    case ordered(Int)

    public var isPinned: Bool {
        if case .unpinned = self { return false }
        return true
    }

    public var order: Int? {
        if case .ordered(let value) = self { return value }
        return nil
    }
}

public struct ParsedFrontmatter: Sendable, Equatable {
    public var data: FrontmatterData
    public var pinned: PinState
    public var warning: String?
    public var extraLines: [String]
}

public enum Frontmatter {
    public struct Split: Sendable, Equatable {
        public let raw: String?
        public let body: String
        public let bodyOffset: Int
    }

    public static func split(_ source: String) -> Split {
        var lines = source.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        if source.isEmpty { lines = [] }
        if source.hasSuffix("\n") && !lines.isEmpty { }

        guard let first = lines.first, isFenceOpen(first) else {
            return Split(raw: nil, body: source, bodyOffset: 0)
        }
        var rawLines: [String] = []
        var index = 1
        var closed = false
        while index < lines.count {
            if isFenceClose(lines[index]) {
                closed = true
                index += 1
                break
            }
            rawLines.append(lines[index])
            index += 1
        }
        guard closed else {
            return Split(raw: nil, body: source, bodyOffset: 0)
        }
        if index < lines.count, lines[index].trimmingCharacters(in: .whitespaces).isEmpty {
            index += 1
        }
        let consumed = lines.prefix(index).joined(separator: "\n").count + (index > 0 ? 1 : 0)
        let body = lines[index...].joined(separator: "\n")
        return Split(raw: rawLines.isEmpty ? "" : rawLines.joined(separator: "\n"),
                     body: body,
                     bodyOffset: source.hasSuffix("\n") ? min(consumed, source.count) : consumed)
    }

    private static func isFenceOpen(_ line: String) -> Bool {
        line.hasPrefix("---") && line.dropFirst(3).allSatisfy { $0 == " " || $0 == "\t" }
    }

    private static func isFenceClose(_ line: String) -> Bool {
        isFenceOpen(line)
    }

    public static func parse(_ raw: String?) -> ParsedFrontmatter {
        guard let raw, !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return ParsedFrontmatter(data: FrontmatterData(), pinned: .unpinned, warning: nil, extraLines: [])
        }
        var data = FrontmatterData()
        var pinned = PinState.unpinned
        var warning: String?
        var extra: [String] = []
        let lines = raw.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var i = 0
        while i < lines.count {
            let line = lines[i]
            let trimmedLine = line.trimmingCharacters(in: .whitespaces)
            if trimmedLine.isEmpty {
                i += 1
                continue
            }
            if line.hasPrefix(" ") || line.hasPrefix("\t") {
                extra.append(line)
                i += 1
                continue
            }
            guard let colon = line.firstIndex(of: ":") else {
                warning = "invalid frontmatter line: \(trimmedLine)"
                extra.append(line)
                i += 1
                continue
            }
            let key = String(line[line.startIndex..<colon]).trimmingCharacters(in: .whitespaces)
            let value = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            if key.isEmpty {
                warning = "invalid frontmatter line: \(trimmedLine)"
                extra.append(line)
                i += 1
                continue
            }
            switch key {
            case "id":
                data.id = scalar(value)
            case "title":
                data.title = scalar(value)
            case "aliases":
                if value.isEmpty {
                    var items: [String] = []
                    i += 1
                    while i < lines.count, lines[i].hasPrefix("- ") {
                        items.append(scalar(String(lines[i].dropFirst(2))))
                        i += 1
                    }
                    data.aliases = items.filter { !$0.isEmpty }
                    continue
                } else {
                    data.aliases = inlineList(value)
                }
            case "private":
                data.isPrivate = value.lowercased() == "true"
            case "pinned":
                if value.lowercased() == "true" {
                    pinned = .pinned
                } else if let order = Int(value) {
                    pinned = .ordered(order)
                } else {
                    pinned = .unpinned
                }
            default:
                extra.append(line)
            }
            i += 1
        }
        return ParsedFrontmatter(data: data, pinned: pinned, warning: warning, extraLines: extra)
    }

    private static func scalar(_ value: String) -> String {
        var trimmed = value.trimmingCharacters(in: .whitespaces)
        if trimmed.count >= 2,
           (trimmed.hasPrefix("\"") && trimmed.hasSuffix("\""))
           || (trimmed.hasPrefix("'") && trimmed.hasSuffix("'")) {
            trimmed = String(trimmed.dropFirst().dropLast())
        }
        return trimmed
    }

    private static func inlineList(_ value: String) -> [String] {
        var trimmed = value
        guard trimmed.hasPrefix("["), trimmed.hasSuffix("]") else {
            return scalar(trimmed).isEmpty ? [] : [scalar(trimmed)]
        }
        trimmed = String(trimmed.dropFirst().dropLast())
        return trimmed.split(separator: ",", omittingEmptySubsequences: true)
            .map { scalar(String($0)) }
            .filter { !$0.isEmpty }
    }

    public static func serialize(_ parsed: ParsedFrontmatter) -> String {
        var lines: [String] = []
        if let id = parsed.data.id, !id.isEmpty { lines.append("id: \(id)") }
        if let title = parsed.data.title, !title.isEmpty { lines.append("title: \(title)") }
        if !parsed.data.aliases.isEmpty {
            lines.append("aliases: [\(parsed.data.aliases.joined(separator: ", "))]")
        }
        if parsed.data.isPrivate { lines.append("private: true") }
        switch parsed.pinned {
        case .unpinned: break
        case .pinned: lines.append("pinned: true")
        case .ordered(let order): lines.append("pinned: \(order)")
        }
        lines.append(contentsOf: parsed.extraLines)
        return lines.joined(separator: "\n")
    }

    public static func upsert(
        _ source: String,
        id: String? = nil,
        title: String? = nil,
        aliases: [String]? = nil,
        private_: Bool? = nil,
        pinned: PinState? = nil
    ) -> String {
        let split = split(source)
        var parsed = parse(split.raw)
        if let id { parsed.data.id = id }
        if let title { parsed.data.title = title }
        if let aliases { parsed.data.aliases = aliases }
        if let private_ { parsed.data.isPrivate = private_ }
        if let pinned { parsed.pinned = pinned }
        let block = serialize(parsed)
        if block.isEmpty {
            return split.body
        }
        return "---\n\(block)\n---\n\n\(split.body)"
    }
}
