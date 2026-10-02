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
        let store = try GraphStore(folder: tempDir)

        let a = try store.createNote(title: "Alpha", body: "Links to [[Beta]] and [[Gamma]]")
        let b = try store.createNote(title: "Beta", body: "Links back to [[Alpha]]")
        let c = try store.createNote(title: "Gamma", body: "No links here")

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

    @Test("Edges resolve through subject aliases and case folding")
    @MainActor
    func aliasEdges() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ReflectGraphAliasTests-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let store = try GraphStore(folder: tempDir)

        let babbage = try store.createNote(title: "Babbage // Charles Babbage")
        let ada = try store.createNote(title: "Ada Lovelace")
        try store.createNote(title: "Letter", body: "Dear [[Charles Babbage]] and [[ada lovelace]]")

        let graph = GraphBuilder.build(store: store)
        #expect(graph.nodes.count == 3)
        #expect(graph.edges.count == 2)
        let targets = Set(graph.edges.map(\.to))
        #expect(targets == [babbage.id, ada.id])
        try? FileManager.default.removeItem(at: tempDir)
    }

    @Test("No wiki links produces empty graph")
    @MainActor
    func emptyGraph() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ReflectGraphTests2-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let store = try GraphStore(folder: tempDir)

        _ = try store.createNote(title: "Isolated", body: "No links at all")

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
        let store = try GraphStore(folder: tempDir)

        _ = try store.createNote(title: "A", body: "goes to [[B]]")
        _ = try store.createNote(title: "B", body: "goes to [[C]]")
        _ = try store.createNote(title: "C", body: "goes to [[A]]")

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
        let store = try GraphStore(folder: tempDir)

        _ = try store.createNote(title: "A", body: "goes to [[B]]")
        _ = try store.createNote(title: "B", body: "goes to [[C]]")
        _ = try store.createNote(title: "C", body: "no outgoing links")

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
        let store = try GraphStore(folder: tempDir)

        _ = try store.createNote(title: "A", body: "links [[B]]")
        _ = try store.createNote(title: "B", body: "linked from A")
        _ = try store.createNote(title: "X", body: "isolated note")
        _ = try store.createNote(title: "Y", body: "isolated note too")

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
        let store = try GraphStore(folder: tempDir)

        _ = try store.createNote(title: "A", body: "[[B]] [[C]]")
        _ = try store.createNote(title: "B", body: "[[A]]")
        _ = try store.createNote(title: "C", body: "")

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
        let store = try GraphStore(folder: tempDir)

        let a = try store.createNote(title: "A", body: "links to [[Nonexistent]]")

        let graph = GraphBuilder.build(store: store)
        #expect(graph.nodes.count == 1)
        #expect(graph.edges.isEmpty)
        _ = a
    }
}
