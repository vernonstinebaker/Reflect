import Testing
import Foundation
@testable import Reflect

@Suite("Frontmatter")
struct FrontmatterTests {
    @Test("no frontmatter splits to nil raw and unchanged body")
    func noFrontmatter() {
        let split = Frontmatter.split("# Title\n\nBody\n")
        #expect(split.raw == nil)
        #expect(split.body == "# Title\n\nBody\n")
    }

    @Test("splits frontmatter block and body")
    func splits() {
        let source = "---\nid: abc\n---\n\n# Title\n\nBody\n"
        let split = Frontmatter.split(source)
        #expect(split.raw == "id: abc")
        #expect(split.body == "# Title\n\nBody\n")
    }

    @Test("unterminated fence is treated as body")
    func unterminated() {
        let source = "---\nid: abc\n# never closed\n"
        let split = Frontmatter.split(source)
        #expect(split.raw == nil)
        #expect(split.body == source)
    }

    @Test("parses known keys")
    func parsesKnown() {
        let raw = """
        id: 01hx0000000000000000000000
        title: From Frontmatter
        aliases: [Old Name, Nick]
        private: true
        pinned: 2
        """
        let fm = Frontmatter.parse(raw)
        #expect(fm.data.id == "01hx0000000000000000000000")
        #expect(fm.data.title == "From Frontmatter")
        #expect(fm.data.aliases == ["Old Name", "Nick"])
        #expect(fm.data.isPrivate)
        #expect(fm.pinned == .ordered(2))
        #expect(fm.warning == nil)
    }

    @Test("parses block-style alias lists")
    func blockAliases() {
        let raw = "aliases:\n- One\n- Two\n"
        let fm = Frontmatter.parse(raw)
        #expect(fm.data.aliases == ["One", "Two"])
    }

    @Test("private requires an explicit truthy value")
    func privateCoercion() {
        #expect(Frontmatter.parse("private: true").data.isPrivate)
        #expect(!Frontmatter.parse("private: false").data.isPrivate)
        #expect(!Frontmatter.parse("private: yes please").data.isPrivate)
        #expect(!Frontmatter.parse("other: true").data.isPrivate)
    }

    @Test("pinned distinguishes bool, order, and unpinned")
    func pinnedCoercion() {
        #expect(Frontmatter.parse("pinned: true").pinned == .pinned)
        #expect(Frontmatter.parse("pinned: 0").pinned == .ordered(0))
        #expect(Frontmatter.parse("pinned: 7").pinned == .ordered(7))
        #expect(Frontmatter.parse("pinned: false").pinned == .unpinned)
        #expect(Frontmatter.parse("").pinned == .unpinned)
    }

    @Test("broken YAML degrades to defaults with a warning")
    func tolerant() {
        let fm = Frontmatter.parse(":::: not yaml [")
        #expect(fm.data.id == nil)
        #expect(fm.warning != nil)
    }

    @Test("unknown keys are preserved verbatim on rewrite")
    func passthrough() {
        let source = "---\nid: abc\ncustom-token: keep-me\nnested:\n  x: 1\n---\n\nBody\n"
        let updated = Frontmatter.upsert(source, private_: true)
        #expect(updated.contains("custom-token: keep-me"))
        #expect(updated.contains("nested:"))
        #expect(updated.contains("x: 1"))
        #expect(updated.contains("private: true"))
        #expect(updated.contains("id: abc"))

        let reSplit = Frontmatter.split(updated)
        #expect(reSplit.body == "Body\n")
    }

    @Test("upsert prepends frontmatter to a bare document")
    func upsertPrepends() {
        let updated = Frontmatter.upsert("# Title\n", id: "abc123")
        #expect(updated.hasPrefix("---\nid: abc123\n---\n\n# Title\n"))
    }

    @Test("roundtrip parse-serialize-parse is stable")
    func roundtrip() {
        let raw = "id: abc\naliases: [One, Two]\nprivate: true\npinned: 3\ncustom: kept\n"
        let fm = Frontmatter.parse(raw)
        let serialized = Frontmatter.serialize(fm)
        let again = Frontmatter.parse(serialized)
        #expect(again.data.id == "abc")
        #expect(again.data.aliases == ["One", "Two"])
        #expect(again.data.isPrivate)
        #expect(again.pinned == .ordered(3))
    }
}
