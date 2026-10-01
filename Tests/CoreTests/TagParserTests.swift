import Testing
import Foundation
@testable import Reflect

@Suite("TagParser")
struct TagParserTests {
    @Test("Parse single tag")
    func parseSingle() {
        let tags = TagParser.parseAll(from: "This has #swift in it")
        #expect(tags == ["swift"])
    }

    @Test("Parse multiple tags")
    func parseMultiple() {
        let tags = TagParser.parseAll(from: "#swift #ios #macos")
        #expect(tags == ["swift", "ios", "macos"])
    }

    @Test("Parse multi-word tag")
    func parseMultiWord() {
        let tags = TagParser.parseAll(from: "#my-tag #another_tag")
        #expect(tags == ["my-tag", "another_tag"])
    }

    @Test("Tags in mid-sentence")
    func midSentence() {
        let tags = TagParser.parseAll(from: "Learning #swift and #concurrency today")
        #expect(tags == ["swift", "concurrency"])
    }

    @Test("No tags returns empty")
    func noTags() {
        let tags = TagParser.parseAll(from: "Just text without any tags")
        #expect(tags.isEmpty)
    }

    @Test("Duplicate tags are deduplicated")
    func dedup() {
        let tags = TagParser.parseAll(from: "#swift #swift #ios")
        #expect(tags == ["swift", "ios"])
    }

    @Test("Hashtag at start of line")
    func startOfLine() {
        let tags = TagParser.parseAll(from: "#project\nSome text")
        #expect(tags == ["project"])
    }

    @Test("Filter notes by tag")
    @MainActor
    func filterByTag() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ReflectTagTests-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let store = NotesStore(directory: tempDir)
        _ = try store.createNote(title: "Swift Note", content: "Learning #swift")
        _ = try store.createNote(title: "iOS Note", content: "Building #ios app")
        _ = try store.createNote(title: "Both", content: "#swift #ios")

        let swiftNotes = TagParser.notesWithTag("swift", store: store)
        #expect(swiftNotes.count == 2)

        let iosNotes = TagParser.notesWithTag("ios", store: store)
        #expect(iosNotes.count == 2)

        let allTags = TagParser.allTags(from: store.allNotes)
        #expect(Set(allTags) == Set(["swift", "ios"]))
    }
}
