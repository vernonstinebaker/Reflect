import Foundation

public enum InlineFormat: Sendable, Equatable {
    case bold(String)
    case italic(String)
    case code(String)
    case link(text: String, url: String)
    case wikiLink(target: String, display: String)
}

public struct MarkdownBlock: Sendable, Equatable, Identifiable {
    public enum BlockType: Sendable, Equatable {
        case heading(level: Int)
        case paragraph
        case unorderedList
        case orderedList
        case codeBlock
    }

    public let id: String
    public let type: BlockType
    public var text: String = ""
    public var items: [String] = []
    /// GFM task state per unordered-list item: nil = plain bullet,
    /// false = unchecked task, true = checked task.
    public var taskChecks: [Bool?] = []
    public var inline: [InlineFormat] = []

    public init(id: String, type: BlockType) {
        self.id = id
        self.type = type
    }
}

public enum MarkdownParser: Sendable {
    public static func parse(_ markdown: String) -> [MarkdownBlock] {
        let lines = markdown.components(separatedBy: .newlines)
        var blocks: [MarkdownBlock] = []
        var i = 0

        while i < lines.count {
            let line = lines[i]

            if line.hasPrefix("```") {
                var codeLines: [String] = []
                i += 1
                while i < lines.count && !lines[i].hasPrefix("```") {
                    codeLines.append(lines[i])
                    i += 1
                }
                i += 1
                var block = MarkdownBlock(id: UUID().uuidString, type: .codeBlock)
                block.text = codeLines.joined(separator: "\n")
                blocks.append(block)
                continue
            }

            if line.hasPrefix("### ") {
                var block = MarkdownBlock(id: UUID().uuidString, type: .heading(level: 3))
                block.text = String(line.dropFirst(4))
                block.inline = parseInline(block.text)
                blocks.append(block)
                i += 1
                continue
            }

            if line.hasPrefix("## ") {
                var block = MarkdownBlock(id: UUID().uuidString, type: .heading(level: 2))
                block.text = String(line.dropFirst(3))
                block.inline = parseInline(block.text)
                blocks.append(block)
                i += 1
                continue
            }

            if line.hasPrefix("# ") {
                var block = MarkdownBlock(id: UUID().uuidString, type: .heading(level: 1))
                block.text = String(line.dropFirst(2))
                block.inline = parseInline(block.text)
                blocks.append(block)
                i += 1
                continue
            }

            if line.hasPrefix("- ") || line.hasPrefix("* ") {
                var items: [String] = []
                var taskChecks: [Bool?] = []
                while i < lines.count && (lines[i].hasPrefix("- ") || lines[i].hasPrefix("* ")) {
                    var item = String(lines[i].dropFirst(2))
                    let trimmed = item.trimmingCharacters(in: .whitespaces)
                    if trimmed.hasPrefix("[ ]") {
                        taskChecks.append(false)
                        item = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                    } else if trimmed.hasPrefix("[x]") || trimmed.hasPrefix("[X]") {
                        taskChecks.append(true)
                        item = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                    } else {
                        taskChecks.append(nil)
                    }
                    items.append(item)
                    i += 1
                }
                var block = MarkdownBlock(id: UUID().uuidString, type: .unorderedList)
                block.items = items
                block.taskChecks = taskChecks
                blocks.append(block)
                continue
            }

            if let orderedMatch = line.range(of: #"^\d+\.\s"#, options: .regularExpression) {
                _ = orderedMatch
                var items: [String] = []
                while i < lines.count && lines[i].range(of: #"^\d+\.\s"#, options: .regularExpression) != nil {
                    let match = lines[i].range(of: #"^\d+\.\s"#, options: .regularExpression)!
                    items.append(String(lines[i][match.upperBound...]))
                    i += 1
                }
                var block = MarkdownBlock(id: UUID().uuidString, type: .orderedList)
                block.items = items
                blocks.append(block)
                continue
            }

            if line.trimmingCharacters(in: .whitespaces).isEmpty {
                i += 1
                continue
            }

            var paraLines: [String] = [line]
            i += 1
            while i < lines.count
                && !lines[i].trimmingCharacters(in: .whitespaces).isEmpty
                && !lines[i].hasPrefix("#")
                && !lines[i].hasPrefix("- ")
                && !lines[i].hasPrefix("* ")
                && lines[i].range(of: #"^\d+\.\s"#, options: .regularExpression) == nil
                && !lines[i].hasPrefix("```") {
                paraLines.append(lines[i])
                i += 1
            }
            let paraText = paraLines.joined(separator: " ")
            var block = MarkdownBlock(id: UUID().uuidString, type: .paragraph)
            block.text = paraText
            block.inline = parseInline(paraText)
            blocks.append(block)
        }

        return blocks
    }

    static func parseInline(_ text: String) -> [InlineFormat] {
        var results: [InlineFormat] = []

        guard let boldRegex = try? NSRegularExpression(pattern: "\\*\\*([^*]+)\\*\\*") else { return [] }
        let nsText = text as NSString
        let boldMatches = boldRegex.matches(in: text, range: NSRange(location: 0, length: nsText.length))
        for match in boldMatches {
            let range = match.range(at: 1)
            results.append(.bold(nsText.substring(with: range)))
        }

        let withoutBold = text.replacingOccurrences(of: "\\*\\*([^*]+)\\*\\*", with: "$1", options: .regularExpression)
        guard let italicRegex = try? NSRegularExpression(pattern: "\\*([^*]+)\\*") else { return results }
        let nsWithoutBold = withoutBold as NSString
        let italicMatches = italicRegex.matches(in: withoutBold, range: NSRange(location: 0, length: nsWithoutBold.length))
        for match in italicMatches {
            let range = match.range(at: 1)
            results.append(.italic(nsWithoutBold.substring(with: range)))
        }

        guard let codeRegex = try? NSRegularExpression(pattern: "`([^`]+)`") else { return results }
        let nsCode = text as NSString
        let codeMatches = codeRegex.matches(in: text, range: NSRange(location: 0, length: nsCode.length))
        for match in codeMatches {
            let range = match.range(at: 1)
            results.append(.code(nsCode.substring(with: range)))
        }

        guard let linkRegex = try? NSRegularExpression(pattern: "\\[([^\\]]+)\\]\\(([^)]+)\\)") else { return results }
        let nsLink = text as NSString
        let linkMatches = linkRegex.matches(in: text, range: NSRange(location: 0, length: nsLink.length))
        for match in linkMatches {
            let textRange = match.range(at: 1)
            let urlRange = match.range(at: 2)
            results.append(.link(text: nsLink.substring(with: textRange), url: nsLink.substring(with: urlRange)))
        }

        for wiki in WikiLink.parseAll(from: text) {
            results.append(.wikiLink(target: wiki.target, display: wiki.display))
        }

        return results
    }
}
