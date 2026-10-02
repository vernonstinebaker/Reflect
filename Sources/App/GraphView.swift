import SwiftUI
import Reflect

struct GraphCanvasView: View {
    @Environment(AppState.self) private var appState
    var graph: Graph = Graph()
    var onOpen: ((String) -> Void)? = nil

    var body: some View {
        GeometryReader { geo in
            let positions = computeLayout(graph, in: geo.size)
            ZStack {
                edgesLayer(positions: positions)
                nodesLayer(positions: positions)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
        }
        .background(Theme.surfaceApp)
        .clipped()
    }

    private func computeLayout(_ graph: Graph, in size: CGSize) -> [String: CGPoint] {
        guard !graph.nodes.isEmpty else { return [:] }
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        var positions: [String: CGPoint] = [:]

        let components = GraphBuilder.connectedComponents(graph: graph)
        // Fit every component inside the canvas: shrink the ring radius and
        // the component spacing to the available width instead of letting
        // nodes spill into neighbouring panes.
        let maxRadius = min(150, max(60, CGFloat(graph.nodes.count) * 12))
        let spacing: CGFloat = components.count > 1
            ? max(60, min(150, (size.width - 2 * maxRadius - 48) / CGFloat(components.count - 1)))
            : 0

        for (componentIndex, component) in components.enumerated() {
            let offset = CGFloat(componentIndex) * spacing
                - spacing * CGFloat(components.count - 1) / 2
            let componentCenter = CGPoint(x: center.x + offset, y: center.y)
            let componentRadius = min(maxRadius, max(60, CGFloat(component.count) * 30)) * 0.8
            for (nodeIndex, node) in component.enumerated() {
                let angle = 2 * .pi * Double(nodeIndex) / Double(max(component.count, 1))
                positions[node.id] = CGPoint(
                    x: min(max(componentCenter.x + cos(angle) * componentRadius, 24), size.width - 24),
                    y: min(max(componentCenter.y + sin(angle) * componentRadius, 24), size.height - 24)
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
                    if let onOpen {
                        onOpen(node.id)
                    } else {
                        appState.openNote(id: node.id)
                    }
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
                .accessibilityLabel(node.title)
                .accessibilityIdentifier(node.title)
                .position(pos)
            }
        }
    }
}
