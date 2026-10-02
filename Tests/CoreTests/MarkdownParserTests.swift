import Testing
import Foundation
@testable import Reflect

@Suite("MarkdownParser")
struct MarkdownParserTests {
    @Test("Parse heading level 1")
    func headingH1() {
        let blocks = MarkdownParser.parse("# Hello World")
        #expect(blocks.count == 1)
        #expect(blocks[0].type == .heading(level: 1))
        #expect(blocks[0].text == "Hello World")
    }

    @Test("Parse heading level 2")
    func headingH2() {
        let blocks = MarkdownParser.parse("## Section")
        #expect(blocks.count == 1)
        #expect(blocks[0].type == .heading(level: 2))
        #expect(blocks[0].text == "Section")
    }

    @Test("Parse heading level 3")
    func headingH3() {
        let blocks = MarkdownParser.parse("### Subsection")
        #expect(blocks.count == 1)
        #expect(blocks[0].type == .heading(level: 3))
        #expect(blocks[0].text == "Subsection")
    }

    @Test("Parse paragraph")
    func paragraph() {
        let blocks = MarkdownParser.parse("This is a paragraph.")
        #expect(blocks.count == 1)
        #expect(blocks[0].type == .paragraph)
        #expect(blocks[0].text == "This is a paragraph.")
    }

    @Test("Parse unordered list")
    func unorderedList() {
        let md = "- item one\n- item two\n- item three"
        let blocks = MarkdownParser.parse(md)
        let listBlock = blocks.first { $0.type == .unorderedList }
        #expect(listBlock != nil)
        #expect(listBlock?.items == ["item one", "item two", "item three"])
    }

    @Test("Parse ordered list")
    func orderedList() {
        let md = "1. first\n2. second\n3. third"
        let blocks = MarkdownParser.parse(md)
        let listBlock = blocks.first { $0.type == .orderedList }
        #expect(listBlock != nil)
        #expect(listBlock?.items == ["first", "second", "third"])
    }

    @Test("Parse code block")
    func codeBlock() {
        let md = "```\nlet x = 42\nprint(x)\n```"
        let blocks = MarkdownParser.parse(md)
        let codeBlock = blocks.first { $0.type == .codeBlock }
        #expect(codeBlock != nil)
        #expect(codeBlock?.text == "let x = 42\nprint(x)")
    }

    @Test("Parse inline bold")
    func inlineBold() {
        let blocks = MarkdownParser.parse("This is **bold** text")
        #expect(blocks.count == 1)
        #expect(blocks[0].inline.contains(.bold("bold")))
    }

    @Test("Parse inline italic")
    func inlineItalic() {
        let blocks = MarkdownParser.parse("This is *italic* text")
        #expect(blocks.count == 1)
        #expect(blocks[0].inline.contains(.italic("italic")))
    }

    @Test("Parse inline code")
    func inlineCode() {
        let blocks = MarkdownParser.parse("Use `swift` for performance")
        #expect(blocks.count == 1)
        #expect(blocks[0].inline.contains(.code("swift")))
    }

    @Test("Parse link")
    func link() {
        let blocks = MarkdownParser.parse("Visit [Swift](https://swift.org) now")
        #expect(blocks.count == 1)
        #expect(blocks[0].inline.contains(.link(text: "Swift", url: "https://swift.org")))
    }

    @Test("Parse mixed content")
    func mixedContent() {
        let md = """
        # Title
        Some **bold** and *italic* text with `code`.
        - item 1
        - item 2
        """
        let blocks = MarkdownParser.parse(md)
        #expect(blocks.count >= 3)
        #expect(blocks[0].type == .heading(level: 1))
        #expect(blocks.contains { $0.type == .paragraph })
        #expect(blocks.contains { $0.type == .unorderedList })
    }

    @Test("Empty string produces no blocks")
    func emptyString() {
        let blocks = MarkdownParser.parse("")
        #expect(blocks.isEmpty)
    }

    @Test("Multiple paragraphs separated by blank lines")
    func multipleParagraphs() {
        let md = "First paragraph.\n\nSecond paragraph."
        let blocks = MarkdownParser.parse(md)
        let paragraphs = blocks.filter { $0.type == .paragraph }
        #expect(paragraphs.count == 2)
    }
}

@Suite("MarkdownTaskItems")
struct MarkdownTaskItemTests {
    @Test("task markers parse as checked/unchecked items with marker stripped")
    func taskItems() {
        let blocks = MarkdownParser.parse("""
        - [ ] buy milk
        - [x] wash car
        - [X] also done
        - plain bullet
        """)
        let list = blocks.first { $0.type == .unorderedList }
        #expect(list != nil)
        let checks = list?.taskChecks
        #expect(checks?.count == 4)
        #expect(checks?[0] == false)
        #expect(checks?[1] == true)
        #expect(checks?[2] == true)
        #expect(checks?[3] == nil, "plain bullet is not a task")
        #expect(list?.items[0] == "buy milk")
        #expect(list?.items[1] == "wash car")
        #expect(list?.items[3] == "plain bullet")
    }

    @Test("non-list lines are unaffected")
    func nonLists() {
        let blocks = MarkdownParser.parse("just a paragraph")
        #expect(blocks.allSatisfy { $0.taskChecks.allSatisfy { $0 == nil } })
    }
}
