import Testing
import Foundation
@testable import Reflect

@Suite("Slug")
struct SlugTests {
    static let golden: [(title: String, slug: String)] = [
        ("Meeting Notes", "meeting-notes"),
        ("My Note", "my-note"),
        ("Don't Panic", "dont-panic"),
        ("C++ rocks", "c-rocks"),
        ("v2.0 Plan", "v20-plan"),
        ("Mr. Smith", "mr-smith"),
        ("  padded  title  ", "padded-title"),
        ("snake_case_title", "snake-case-title"),
        ("follow-up", "follow-up"),
        ("a — em dash", "a-em-dash"),
        ("Café au lait", "café-au-lait"),
        ("ÜBER Straße", "über-straße"),
        ("日本語ノート", "日本語ノート"),
        ("한국어 노트", "한국어-노트"),
        ("🎉 Party! 🎉", "party"),
        ("Q3 / Q4 Review", "q3-q4-review"),
        ("path\\with\\slashes", "pathwithslashes"),
        ("colons: and \"quotes\"", "colons-and-quotes"),
        ("<angle> & |pipe|?", "angle-pipe"),
        ("...dots at edges...", "dots-at-edges"),
        ("2024", "2024"),
        ("CON", "con-note"),
        ("lpt7", "lpt7-note"),
        ("", "untitled"),
        ("   ", "untitled"),
        ("!!!", "untitled"),
        ("🎉🎉🎉", "untitled"),
    ]

    @Test("golden corpus", arguments: golden)
    func goldenCase(title: String, slug: String) {
        #expect(Slug.forTitle(title) == slug)
    }

    @Test("idempotent", arguments: golden.map(\.title) + ["a".appending(String(repeating: "a", count: 500)), "MiXeD CaSe TiTlE", "-leading and trailing-"])
    func idempotent(title: String) {
        let once = Slug.forTitle(title)
        #expect(Slug.forTitle(once) == once)
    }

    @Test("output is lowercase, bounded, and filename-safe")
    func properties() {
        for title in Self.golden.map(\.title) + ["𝒜𝒷𝒸 math letters", "Ångström—Δelta"] {
            let slug = Slug.forTitle(title)
            #expect(!slug.isEmpty)
            #expect(slug.unicodeScalars.count <= 60)
            #expect(Array(slug).count <= 60)
            #expect(slug == slug.lowercased())
            #expect(slug == slug.precomposedStringWithCanonicalMapping)
            #expect(!slug.contains { $0.isWhitespace })
            #expect(!slug.contains("/"))
            #expect(!slug.hasPrefix("-"))
            #expect(!slug.hasSuffix("-"))
        }
    }

    @Test("caps astral-plane titles without splitting surrogate pairs")
    func astralCap() {
        let slug = Slug.forTitle(String(repeating: "𝒜", count: 100))
        #expect(Array(slug).count <= 60)
        #expect(slug.unicodeScalars.count <= 60)
        #expect(Slug.forTitle(slug) == slug)
    }

    @Test("collision suffixing")
    func collisions() {
        #expect(Slug.withCollisionSuffix("meeting-notes", attempt: 1) == "meeting-notes")
        #expect(Slug.withCollisionSuffix("meeting-notes", attempt: 2) == "meeting-notes-2")
        #expect(Slug.withCollisionSuffix("meeting-notes", attempt: 3) == "meeting-notes-3")
    }
}
