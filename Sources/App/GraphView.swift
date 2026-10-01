import SwiftUI
import Reflect

struct GraphView: View {
    @Environment(AppState.self) private var appState
    @State private var graph: Graph = Graph()

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("Knowledge Graph")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.text)
                Spacer()
                Button {
                    let newGraph = GraphBuilder.build(store: appState.store)
                    withAnimation(.easeInOut(duration: 0.3)) {
                        graph = newGraph
                    }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.textSecondary)
                }
                .buttonStyle(.plain)
                Button {
                    appState.showGraph = false
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Theme.textMuted)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)

            Divider()

            GraphCanvasView(graph: graph)
        }
        .frame(minWidth: 700, minHeight: 500)
        .background(Theme.surface)
        .onAppear {
            graph = GraphBuilder.build(store: appState.store)
        }
    }
}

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
        let radius = min(size.width, size.height) / 2.5
        var positions: [String: CGPoint] = [:]

        let components = GraphBuilder.connectedComponents(graph: graph)
        for (componentIndex, component) in components.enumerated() {
            let componentCenter = CGPoint(
                x: center.x + CGFloat(componentIndex - components.count / 2) * 120,
                y: center.y
            )
            let componentRadius = max(60, CGFloat(component.count) * 30)
            for (nodeIndex, node) in component.enumerated() {
                let angle = 2 * .pi * Double(nodeIndex) / Double(max(component.count, 1))
                let r = componentRadius * 0.8
                positions[node.id] = CGPoint(
                    x: componentCenter.x + cos(angle) * r,
                    y: componentCenter.y + sin(angle) * r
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
                    appState.selectedNoteID = node.id
                    appState.viewMode = .notes
                    appState.showGraph = false
                } label: {
                    VStack(spacing: 4) {
                        Circle()
                            .fill(appState.selectedNoteID == node.id ? Theme.indigo600 : Theme.indigo500)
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
