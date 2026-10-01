import Testing
import Foundation
@testable import Reflect

@Suite("GraphBuilder")
struct GraphBuilderTests {
    @Test("Build adjacency from wiki links")
    @MainActor
    func buildAdjacency() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ReflectGraphTests-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let store = NotesStore(directory: tempDir)

        let a = try store.createNote(title: "Alpha", content: "Links to [[Beta]] and [[Gamma]]")
        let b = try store.createNote(title: "Beta", content: "Links back to [[Alpha]]")
        let c = try store.createNote(title: "Gamma", content: "No links here")

        let graph = GraphBuilder.build(store: store)
        #expect(graph.nodes.count == 3)
        #expect(graph.edges.count == 3)

        let aEdges = graph.edges.filter { $0.from == a.id }
        #expect(aEdges.count == 2)

        let hasBeta = graph.edges.contains { $0.from == a.id && $0.to == b.id }
        #expect(hasBeta)
        let hasGamma = graph.edges.contains { $0.from == a.id && $0.to == c.id }
        #expect(hasGamma)
    }

    @Test("No wiki links produces empty graph")
    @MainActor
    func emptyGraph() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ReflectGraphTests2-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let store = NotesStore(directory: tempDir)

        _ = try store.createNote(title: "Isolated", content: "No links at all")

        let graph = GraphBuilder.build(store: store)
        #expect(graph.nodes.count == 1)
        #expect(graph.edges.isEmpty)
    }

    @Test("Detect cycle in graph")
    @MainActor
    func detectCycle() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ReflectGraphTests3-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let store = NotesStore(directory: tempDir)

        _ = try store.createNote(title: "A", content: "goes to [[B]]")
        _ = try store.createNote(title: "B", content: "goes to [[C]]")
        _ = try store.createNote(title: "C", content: "goes to [[A]]")

        let graph = GraphBuilder.build(store: store)
        let hasCycle = GraphBuilder.hasCycle(graph: graph)
        #expect(hasCycle)
    }

    @Test("Acyclic graph has no cycle")
    @MainActor
    func noCycle() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ReflectGraphTests4-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let store = NotesStore(directory: tempDir)

        _ = try store.createNote(title: "A", content: "goes to [[B]]")
        _ = try store.createNote(title: "B", content: "goes to [[C]]")
        _ = try store.createNote(title: "C", content: "no outgoing links")

        let graph = GraphBuilder.build(store: store)
        let hasCycle = GraphBuilder.hasCycle(graph: graph)
        #expect(!hasCycle)
    }

    @Test("Disconnected components")
    @MainActor
    func components() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ReflectGraphTests5-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let store = NotesStore(directory: tempDir)

        _ = try store.createNote(title: "A", content: "links [[B]]")
        _ = try store.createNote(title: "B", content: "linked from A")
        _ = try store.createNote(title: "X", content: "isolated note")
        _ = try store.createNote(title: "Y", content: "isolated note too")

        let graph = GraphBuilder.build(store: store)
        let comps = GraphBuilder.connectedComponents(graph: graph)
        #expect(comps.count == 3)
        #expect(comps.contains { $0.count == 2 })
        let singles = comps.filter { $0.count == 1 }
        #expect(singles.count == 2)
        #expect(comps.contains { $0.count == 2 })
    }

    @Test("Node and edge counts are correct")
    @MainActor
    func counts() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ReflectGraphTests6-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let store = NotesStore(directory: tempDir)

        _ = try store.createNote(title: "A", content: "[[B]] [[C]]")
        _ = try store.createNote(title: "B", content: "[[A]]")
        _ = try store.createNote(title: "C", content: "")

        let graph = GraphBuilder.build(store: store)
        #expect(graph.nodes.count == 3)
        #expect(graph.edges.count == 3)
    }

    @Test("Broken wiki links are not included in graph edges")
    @MainActor
    func brokenLinks() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ReflectGraphTests7-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let store = NotesStore(directory: tempDir)

        let a = try store.createNote(title: "A", content: "links to [[Nonexistent]]")

        let graph = GraphBuilder.build(store: store)
        #expect(graph.nodes.count == 1)
        #expect(graph.edges.isEmpty)
        _ = a
    }
}
