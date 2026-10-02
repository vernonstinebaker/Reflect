import Foundation

public struct GraphNode: Sendable, Equatable, Identifiable {
    public let id: String
    public let title: String

    public init(id: String, title: String) {
        self.id = id
        self.title = title
    }
}

public struct GraphEdge: Sendable, Equatable, Identifiable {
    public let id: String
    public let from: String
    public let to: String

    public init(from: String, to: String) {
        self.id = "\(from)->\(to)"
        self.from = from
        self.to = to
    }
}

public struct Graph: Sendable, Equatable {
    public var nodes: [GraphNode] = []
    public var edges: [GraphEdge] = []

    public init() {}
}

public enum GraphBuilder: Sendable {
    @MainActor
    public static func build(store: GraphStore) -> Graph {
        let notes = store.notes.filter { !$0.isTemplate }
        var graph = Graph()
        var keyToID: [String: String] = [:]

        for note in notes {
            graph.nodes.append(GraphNode(id: note.id, title: note.title))
            // Resolution matches the app: foldKey over titles, frontmatter
            // aliases, and `//` subject aliases — exact-title matching would
            // drop edges for alias-titled notes.
            for key in [note.title] + note.aliases + NoteSource.subjectAliases(note.title) {
                keyToID[NoteSource.foldKey(key)] = note.id
            }
        }

        for note in notes {
            for link in WikiLink.parseAll(from: note.source) {
                if let targetID = keyToID[NoteSource.foldKey(link.target)] {
                    let edge = GraphEdge(from: note.id, to: targetID)
                    if !graph.edges.contains(edge) {
                        graph.edges.append(edge)
                    }
                }
            }
        }

        return graph
    }

    public static func hasCycle(graph: Graph) -> Bool {
        var adjacency: [String: [String]] = [:]
        for edge in graph.edges {
            adjacency[edge.from, default: []].append(edge.to)
        }

        var visited = Set<String>()
        var inStack = Set<String>()

        func dfs(_ node: String) -> Bool {
            visited.insert(node)
            inStack.insert(node)
            for neighbor in adjacency[node] ?? [] {
                if !visited.contains(neighbor) {
                    if dfs(neighbor) { return true }
                } else if inStack.contains(neighbor) {
                    return true
                }
            }
            inStack.remove(node)
            return false
        }

        for node in graph.nodes {
            if !visited.contains(node.id) {
                if dfs(node.id) { return true }
            }
        }
        return false
    }

    public static func connectedComponents(graph: Graph) -> [[GraphNode]] {
        var adjacency: [String: [String]] = [:]
        for edge in graph.edges {
            adjacency[edge.from, default: []].append(edge.to)
            adjacency[edge.to, default: []].append(edge.from)
        }

        var visited = Set<String>()
        var components: [[GraphNode]] = []
        let nodeMap = Dictionary(uniqueKeysWithValues: graph.nodes.map { ($0.id, $0) })

        for node in graph.nodes {
            guard !visited.contains(node.id) else { continue }
            var component: [GraphNode] = []
            var stack = [node.id]
            while let current = stack.popLast() {
                guard !visited.contains(current) else { continue }
                visited.insert(current)
                if let n = nodeMap[current] {
                    component.append(n)
                }
                for neighbor in adjacency[current] ?? [] {
                    if !visited.contains(neighbor) {
                        stack.append(neighbor)
                    }
                }
            }
            components.append(component)
        }

        return components
    }
}
