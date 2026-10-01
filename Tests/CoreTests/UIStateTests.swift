import Testing
import Foundation
import Reflect

/// E2E-style tests that exercise the full user-facing data flow the UI depends on:
/// the NotesStore + SearchIndex + parsers the SwiftUI views render from.
/// (The `ReflectApp` UI target is an application bundle, so it is verified by
/// building it in the CI/build step; its state logic mirrors the store APIs below.)
@Suite("E2E - App Data Flow")
@MainActor
struct AppDataFlowTests {
    private func makeStore() -> (NotesStore, URL) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("reflect-e2e-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return (NotesStore(directory: dir), dir)
    }

    private func cleanup(_ dir: URL) {
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("Note lifecycle: create, list, update, read back")
    func noteLifecycle() throws {
        let (store, dir) = makeStore()
        let created = try store.createNote(title: "Meeting Notes", content: "#work discuss [[Roadmap]]")
        #expect(store.allNotes.count == 1)

        try store.updateNote(id: created.id, title: nil, content: "#work #urgent discuss [[Roadmap]]")
        let reloaded = store.note(id: created.id)
        #expect(reloaded?.title == "Meeting Notes")
        #expect(reloaded?.content.contains("#urgent") == true)
        cleanup(dir)
    }

    @Test("Daily note is idempotent for the same day")
    func dailyNoteIdempotent() throws {
        let (store, dir) = makeStore()
        let date = Calendar.current.date(bySettingHour: 10, minute: 0, second: 0, of: Date())!
        let first = try store.dailyNote(for: date)
        let second = try store.dailyNote(for: date)
        #expect(first.id == second.id)
        #expect(store.allNotes.count == 1)
        cleanup(dir)
    }

    @Test("Deleting a note removes it and leaves others intact")
    func deleteNote() throws {
        let (store, dir) = makeStore()
        let a = try store.createNote(title: "A", content: "a")
        let b = try store.createNote(title: "B", content: "b")

        try store.deleteNote(id: a.id)
        #expect(store.allNotes.count == 1)
        #expect(store.allNotes.first?.id == b.id)
        #expect(store.note(id: a.id) == nil)
        cleanup(dir)
    }

    @Test("Tag sidebar data: tags extracted and counted across notes")
    func tagAggregation() throws {
        let (store, dir) = makeStore()
        try store.createNote(title: "N1", content: "#swift #macos")
        try store.createNote(title: "N2", content: "#swift #ai")
        try store.createNote(title: "N3", content: "no tags")

        let tags = TagParser.allTags(from: store.allNotes)
        #expect(tags.contains("swift"))
        #expect(tags.contains("macos"))
        #expect(tags.contains("ai"))
        #expect(!tags.contains("no"))

        let swiftNotes = store.allNotes.filter {
            TagParser.parseAll(from: $0.content).contains("swift")
        }
        #expect(swiftNotes.count == 2)
        cleanup(dir)
    }

    @Test("Wiki-link navigation target resolves to an existing note")
    func wikiLinkNavigation() throws {
        let (store, dir) = makeStore()
        let target = try store.createNote(title: "Roadmap", content: "the roadmap")
        try store.createNote(title: "Notes", content: "See [[Roadmap]]")

        let links = WikiLink.parseAll(from: "See [[Roadmap]]")
        #expect(links.count == 1)
        #expect(links[0].target == "Roadmap")

        let resolved = store.allNotes.first { $0.title == links[0].target }
        #expect(resolved?.id == target.id)
        cleanup(dir)
    }

    @Test("Search index returns matching notes with snippets")
    func fullTextSearch() throws {
        let (store, dir) = makeStore()
        let note = try store.createNote(title: "Physics", content: "quantum entanglement explained")
        let index = SearchIndex(directory: dir)
        try index.index(note: note)

        let results = try index.search("entanglement", notes: store.allNotes)
        #expect(results.count == 1)
        #expect(results[0].note.id == note.id)
        cleanup(dir)
    }

    @Test("Search index removes a note from results on delete")
    func searchRemove() throws {
        let (store, dir) = makeStore()
        let note = try store.createNote(title: "Gone", content: "temporary searchable text")
        let index = SearchIndex(directory: dir)
        try index.index(note: note)
        try store.deleteNote(id: note.id)
        try index.removeNote(id: note.id)

        let results = try index.search("temporary", notes: [])
        #expect(results.isEmpty)
        cleanup(dir)
    }

    @Test("Graph view data: nodes and edges reflect note links")
    func graphData() throws {
        let (store, dir) = makeStore()
        try store.createNote(title: "A", content: "links [[B]]")
        try store.createNote(title: "B", content: "links [[C]]")
        try store.createNote(title: "C", content: "leaf")

        let graph = GraphBuilder.build(store: store)
        #expect(graph.nodes.count == 3)
        #expect(graph.edges.count == 2)

        let titles = Set(graph.nodes.map(\.title))
        #expect(titles == ["A", "B", "C"])
        cleanup(dir)
    }

    @Test("Graph components: isolated notes form their own component")
    func graphComponents() throws {
        let (store, dir) = makeStore()
        try store.createNote(title: "A", content: "[[B]]")
        try store.createNote(title: "B", content: "x")
        try store.createNote(title: "Z", content: "isolated")

        let graph = GraphBuilder.build(store: store)
        let components = GraphBuilder.connectedComponents(graph: graph)
        #expect(components.count == 2)
        cleanup(dir)
    }

    @Test("Markdown rendering: full document parses into expected blocks")
    func markdownRender() throws {
        let doc = """
        # Title

        Intro paragraph with a **bold** span.

        - bullet 1
        - bullet 2

        1. one
        2. two

        ```
        let x = 1
        ```
        """
        let blocks = MarkdownParser.parse(doc)
        let types = blocks.map(\.type)
        #expect(types.contains(.heading(level: 1)))
        #expect(types.contains(.paragraph))
        #expect(types.contains(.unorderedList))
        #expect(types.contains(.orderedList))
        #expect(types.contains(.codeBlock))

        let code = blocks.first { if case .codeBlock = $0.type { return true }; return false }
        #expect(code?.text.contains("let x = 1") == true)
        cleanup(makeStore().1)
    }

    @Test("Notes persist to disk and reload in a fresh store")
    func diskPersistence() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("reflect-e2e-persist-\(UUID().uuidString)")
        let store1 = NotesStore(directory: dir)
        try store1.createNote(title: "Durable", content: "survives reload")

        let store2 = NotesStore(directory: dir)
        #expect(store2.allNotes.count == 1)
        #expect(store2.allNotes.first?.content == "survives reload")
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("Git sync initializes a repo and commits notes")
    func gitSyncFlow() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("reflect-e2e-git-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let sync = GitSync(directory: dir)
        try sync.initRepo()
        try sync.config(user: "Test", email: "test@example.com")
        try File("note.txt", directory: dir)
        try sync.addAndCommit(message: "initial")

        let status = try sync.status()
        #expect(status.hasChanges == false)
        let log = try sync.log(limit: 5)
        #expect(log.count >= 1)
        try? FileManager.default.removeItem(at: dir)
    }

    private func File(_ name: String, directory: URL) throws {
        try "content".write(to: directory.appendingPathComponent(name), atomically: true, encoding: .utf8)
    }
}
