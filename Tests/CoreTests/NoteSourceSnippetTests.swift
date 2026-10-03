import Foundation
import Testing
@testable import Reflect

@Suite("NoteSource snippet")
struct NoteSourceSnippetTests {
    @Test("strips frontmatter and headings, joins body lines")
    func strips() {
        let source = """
        ---
        id: 01ABC
        aliases: [x]
        ---

        # Babbage

        Designed the [[Analytical Engine]].

        #history
        """
        #expect(NoteSource.snippet(in: source, limit: 200)
            == "Designed the [[Analytical Engine]]. #history")
    }

    @Test("caps length at the limit")
    func caps() {
        let source = "---\nid: x\n---\n\n" + String(repeating: "word ", count: 100)
        #expect(NoteSource.snippet(in: source, limit: 20).count == 20)
    }

    @Test("empty body yields empty snippet")
    func empty() {
        #expect(NoteSource.snippet(in: "---\nid: x\n---\n", limit: 100).isEmpty)
    }
}
