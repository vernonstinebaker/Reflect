import SwiftUI
import Reflect

struct GraphCanvasView: View {
    @Environment(AppState.self) private var appState
    var graph: Graph = Graph()

    var body: some View {
        GeometryReader { geo in
            let positions = computeLayout(graph, in: geo.size)
            ZStack {
                edgesLayer(positions: positions)
                nodesLayer(positions: positions)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .background(Theme.surfaceApp)
    }

    private func computeLayout(_ graph: Graph, in size: CGSize) -> [String: CGPoint] {
        guard !graph.nodes.isEmpty else { return [:] }
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        var positions: [String: CGPoint] = [:]

        let components = GraphBuilder.connectedComponents(graph: graph)
        for (componentIndex, component) in components.enumerated() {
            let column = componentIndex - components.count / 2
            let componentCenter = CGPoint(x: center.x + CGFloat(column) * 140, y: center.y)
            let componentRadius = max(60, CGFloat(component.count) * 30)
            for (nodeIndex, node) in component.enumerated() {
                let angle = 2 * .pi * Double(nodeIndex) / Double(max(component.count, 1))
                let radius = componentRadius * 0.8
                positions[node.id] = CGPoint(
                    x: componentCenter.x + cos(angle) * radius,
                    y: componentCenter.y + sin(angle) * radius
                )
            }
        }
        return positions
    }

    private func edgesLayer(positions: [String: CGPoint]) -> some View {
        Canvas { context, _ in
            for edge in graph.edges {
                guard let from = positions[edge.from], let to = positions[edge.to] else { continue }
                var path = Path()
                path.move(to: from)
                path.addLine(to: to)
                context.stroke(path, with: .color(Theme.coolgray300), lineWidth: 1)
            }
        }
    }

    private func nodesLayer(positions: [String: CGPoint]) -> some View {
        ForEach(graph.nodes) { node in
            if let pos = positions[node.id] {
                Button {
                    appState.openNote(id: node.id)
                } label: {
                    VStack(spacing: 4) {
                        Circle()
                            .fill(appState.selectedNote?.id == node.id ? Theme.indigo600 : Theme.indigo500)
                            .frame(width: 12, height: 12)
                        Text(node.title)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(Theme.text)
                            .lineLimit(1)
                            .frame(maxWidth: 80)
                    }
                }
                .buttonStyle(.plain)
                .position(pos)
            }
        }
    }
}
