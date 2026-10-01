import Testing
import Foundation
@testable import Reflect

/// E2E-style tests exercising the user-facing data flow the UI renders from:
/// GraphStore + SearchIndex + parsers + AppState over a temporary markdown graph.
@Suite("E2E - App Data Flow")
@MainActor
struct AppDataFlowTests {
    private func makeGraph() throws -> (GraphStore, URL) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("reflect-e2e-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return (try GraphStore(folder: dir), dir)
    }

    @Test("Note lifecycle: create, list, save body, read back")
    func noteLifecycle() throws {
        let (store, dir) = try makeGraph()
        let created = try store.createNote(title: "Meeting Notes", body: "discuss [[Roadmap]]")
        #expect(store.notes.count == 1)
        #expect(created.path == "notes/meeting-notes.md")

        try store.saveBody(path: created.path, body: "# Meeting Notes\n\ndiscuss [[Roadmap]] #urgent\n")
        let reloaded = try #require(store.note(path: created.path))
        #expect(reloaded.source.contains("#urgent"))
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("Daily note is idempotent for the same day")
    func dailyNoteIdempotent() throws {
        let (store, dir) = try makeGraph()
        let date = Calendar.current.startOfDay(for: Date())
        let first = try store.ensureDaily(date: date)
        let second = try store.ensureDaily(date: date)
        #expect(first.id == second.id)
        #expect(store.notes.count == 1)
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("Deleting a note removes it and leaves others intact")
    func deleteNote() throws {
        let (store, dir) = try makeGraph()
        let a = try store.createNote(title: "A")
        let b = try store.createNote(title: "B")
        try store.deleteNote(path: a.path)
        #expect(store.notes.count == 1)
        #expect(store.notes.first?.path == b.path)
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("Tag sidebar data: tags extracted across notes")
    func tagAggregation() throws {
        let (store, dir) = try makeGraph()
        try store.createNote(title: "N1", body: "#swift #macos")
        try store.createNote(title: "N2", body: "#swift #ai")
        try store.createNote(title: "N3", body: "no tags")

        let tags = TagParser.allTags(from: store.notes)
        #expect(tags.contains("swift"))
        #expect(tags.contains("macos"))
        #expect(tags.contains("ai"))

        let swiftNotes = store.notes.filter {
            TagParser.parseAll(from: $0.source).contains("swift")
        }
        #expect(swiftNotes.count == 2)
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("Wiki-link navigation resolves to an existing note")
    func wikiLinkNavigation() throws {
        let (store, dir) = try makeGraph()
        let target = try store.createNote(title: "Roadmap", body: "the roadmap")
        try store.createNote(title: "Notes", body: "See [[Roadmap]]")

        let resolved = WikiLink.resolve(target: "Roadmap", store: store)
        #expect(resolved?.path == target.path)
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("Search index returns matching notes with content snippets")
    func fullTextSearch() throws {
        let (store, dir) = try makeGraph()
        let note = try store.createNote(title: "Physics", body: "quantum entanglement explained")
        let index = SearchIndex(directory: dir)
        try index.reindexAll(notes: store.notes)

        let results = try index.search("entanglement", notes: store.notes)
        #expect(results.count == 1)
        #expect(results[0].note.path == note.path)
        #expect(results[0].snippet.contains("entanglement"))
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("Graph view data: nodes and edges reflect note links")
    func graphData() throws {
        let (store, dir) = try makeGraph()
        try store.createNote(title: "A", body: "links [[B]]")
        try store.createNote(title: "B", body: "links [[C]]")
        try store.createNote(title: "C", body: "leaf")

        let graph = GraphBuilder.build(store: store)
        #expect(graph.nodes.count == 3)
        #expect(graph.edges.count == 2)
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("Graph components: isolated notes form their own component")
    func graphComponents() throws {
        let (store, dir) = try makeGraph()
        try store.createNote(title: "A", body: "[[B]]")
        try store.createNote(title: "B", body: "x")
        try store.createNote(title: "Z", body: "isolated")

        let graph = GraphBuilder.build(store: store)
        #expect(GraphBuilder.connectedComponents(graph: graph).count == 2)
        try? FileManager.default.removeItem(at: dir)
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
    }

    @Test("Notes persist to disk and reload in a fresh store")
    func diskPersistence() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("reflect-e2e-persist-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let store1 = try GraphStore(folder: dir)
        try store1.createNote(title: "Durable", body: "survives reload")

        let store2 = try GraphStore(folder: dir)
        #expect(store2.notes.count == 1)
        #expect(store2.notes.first?.source.contains("survives reload") == true)
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("Git sync initializes a repo and commits notes")
    func gitSyncFlow() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("reflect-e2e-git-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let sync = GitSync(directory: dir)
        try sync.initRepo()
        try sync.config(user: "Test", email: "test@example.com")
        try "content".write(to: dir.appendingPathComponent("note.txt"), atomically: true, encoding: .utf8)
        try sync.addAndCommit(message: "initial")

        let status = try sync.status()
        #expect(status.hasChanges == false)
        let log = try sync.log(limit: 5)
        #expect(log.count >= 1)
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("Legacy JSON store imports into the markdown graph")
    func legacyImport() throws {
        let legacyDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("reflect-e2e-legacy-\(UUID().uuidString)")
        let graphDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("reflect-e2e-legacy-graph-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: legacyDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: graphDir, withIntermediateDirectories: true)

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let note = """
        {"id":"D4445555-6666-7777-8888-9999AAAABBBB","title":"Imported Note","content":"body text","createdAt":"2026-01-01T00:00:00Z","modifiedAt":"2026-01-01T00:00:00Z"}
        """
        try Data(note.utf8).write(to: legacyDir.appendingPathComponent("legacy-1.json"))

        let report = try LegacyJSONImporter.importStore(at: legacyDir, into: graphDir)
        #expect(report.imported == 1)

        let store = try GraphStore(folder: graphDir)
        #expect(store.notes.count == 1)
        #expect(store.notes.first?.title == "Imported Note")

        try? FileManager.default.removeItem(at: legacyDir)
        try? FileManager.default.removeItem(at: graphDir)
    }
}
