import Testing
import Foundation
@testable import Reflect

@Suite("NoteSource")
struct NoteSourceTests {
    @Test("title comes from the first H1")
    func titleFromH1() {
        #expect(NoteSource.title(in: "# Meeting Notes\n\nBody") == "Meeting Notes")
        #expect(NoteSource.title(in: "Intro\n\n# Later Heading\n") == "Later Heading")
    }

    @Test("frontmatter title wins over H1")
    func titleFromFrontmatter() {
        let source = "---\ntitle: FM Title\n---\n\n# H1 Title\n"
        #expect(NoteSource.title(in: source, frontmatterTitle: "FM Title") == "FM Title")
    }

    @Test("no title anywhere is nil")
    func noTitle() {
        #expect(NoteSource.title(in: "just a body\n") == nil)
    }

    @Test("H1 inside a code fence is not a title")
    func codeFenceIgnored() {
        #expect(NoteSource.title(in: "```\n# not a title\n```\n") == nil)
    }

    @Test("retitle replaces the first H1 and keeps the rest")
    func retitleReplaces() {
        let source = "---\nid: abc\n---\n\n# Old Title\n\nBody text\n"
        let updated = NoteSource.retitle(source, to: "New Title")
        #expect(updated.contains("# New Title"))
        #expect(!updated.contains("# Old Title"))
        #expect(updated.contains("Body text"))
        #expect(updated.contains("id: abc"))
    }

    @Test("retitle inserts an H1 when the note has none")
    func retitleInserts() {
        let updated = NoteSource.retitle("Just body\n", to: "Fresh")
        #expect(updated.hasPrefix("# Fresh\n"))
        #expect(updated.contains("Just body"))
    }

    @Test("foldKey is NFC, trimmed, and case-folded")
    func foldKey() {
        let nfd = "Cafe\u{0301}"            // é as e + combining acute
        #expect(NoteSource.foldKey(nfd) == NoteSource.foldKey("Café"))
        #expect(NoteSource.foldKey("  Mixed CASE ") == "mixed case")
    }

    @Test("subject aliases split on //")
    func subjectAliases() {
        #expect(NoteSource.subjectAliases("Charlotte MacCaw // Mum") == ["Charlotte MacCaw", "Mum"])
        #expect(NoteSource.subjectAliases("Plain") == ["Plain"])
        #expect(NoteSource.subjectAliases("A // // B") == ["A", "B"])
    }

    @Test("display title flattens wiki links and markdown links, keeps code spans")
    func displayTitle() {
        #expect(NoteSource.displayTitle("Meeting with [[Ada Lovelace|Ada]]") == "Meeting with Ada")
        #expect(NoteSource.displayTitle("See [[Ada Lovelace]] today") == "See Ada Lovelace today")
        #expect(NoteSource.displayTitle("[Docs](https://example.com) link") == "Docs link")
        #expect(NoteSource.displayTitle("`[[x]]` stays") == "`[[x]]` stays")
        #expect(NoteSource.displayTitle("Team // Alias") == "Team")
    }
}
