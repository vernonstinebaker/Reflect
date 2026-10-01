import Testing
import Foundation
@testable import Reflect

@Suite("WikiLink")
struct WikiLinkTests {
    @Test("Parse simple wiki link [[Note Title]]")
    func parseSimple() {
        let links = WikiLink.parseAll(from: "I love [[My Note]] today")
        #expect(links.count == 1)
        #expect(links[0].target == "My Note")
        #expect(links[0].display == "My Note")
        #expect(links[0].hasAlias == false)
    }

    @Test("Parse wiki link with alias [[Note|Display]]")
    func parseAlias() {
        let links = WikiLink.parseAll(from: "See [[Project X|the project]] for details")
        #expect(links.count == 1)
        #expect(links[0].target == "Project X")
        #expect(links[0].display == "the project")
        #expect(links[0].hasAlias == true)
    }

    @Test("Parse wiki link with heading [[Note#Heading]]")
    func parseHeading() {
        let links = WikiLink.parseAll(from: "Jump to [[Guide#Introduction]]")
        #expect(links.count == 1)
        #expect(links[0].target == "Guide")
        #expect(links[0].heading == "Introduction")
    }

    @Test("Parse wiki link with alias and heading [[Note#Heading|Display]]")
    func parseAliasAndHeading() {
        let links = WikiLink.parseAll(from: "Go to [[Doc#Section|the doc]]")
        #expect(links.count == 1)
        #expect(links[0].target == "Doc")
        #expect(links[0].heading == "Section")
        #expect(links[0].display == "the doc")
    }

    @Test("Parse multiple wiki links")
    func parseMultiple() {
        let text = "Link to [[A]] and [[B]] and [[C|C Display]]"
        let links = WikiLink.parseAll(from: text)
        #expect(links.count == 3)
        #expect(links[0].target == "A")
        #expect(links[1].target == "B")
        #expect(links[2].target == "C")
        #expect(links[2].display == "C Display")
    }

    @Test("No wiki links returns empty array")
    func noLinks() {
        let links = WikiLink.parseAll(from: "Just plain text with no links")
        #expect(links.isEmpty)
    }

    @Test("Nested brackets are not parsed as wiki links")
    func noNested() {
        let links = WikiLink.parseAll(from: "Text with [[not a valid]] [[link]] here")
        #expect(links.count == 2)
        #expect(links[0].target == "not a valid")
        #expect(links[1].target == "link")
    }

    @Test("Resolve link to existing note")
    @MainActor
    func resolveExisting() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ReflectWikiTests-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let store = NotesStore(directory: tempDir)
        _ = try store.createNote(title: "Target Note", content: "x")

        let result = WikiLink.resolve(target: "Target Note", store: store)
        #expect(result != nil)
        #expect(result?.title == "Target Note")
    }

    @Test("Resolve broken link returns nil")
    @MainActor
    func resolveBroken() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ReflectWikiTests2-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let store = NotesStore(directory: tempDir)

        let result = WikiLink.resolve(target: "Nonexistent Note", store: store)
        #expect(result == nil)
    }
}
