import Foundation

/// The iOS tab bar is built by iterating this registry. Keeping it in the
/// library (consumed verbatim by the mobile shell) makes tab presence
/// unit-testable — a tab removed from the shell must be removed here first,
/// and that fails this test.
public struct MobileTabSpec: Sendable, Equatable, Identifiable {
    public let id: String
    public let title: String
    public let systemImage: String

    public init(id: String, title: String, systemImage: String) {
        self.id = id
        self.title = title
        self.systemImage = systemImage
    }
}

public enum MobileTabs {
    public static let all: [MobileTabSpec] = [
        MobileTabSpec(id: "daily", title: "Daily", systemImage: "sun.max"),
        MobileTabSpec(id: "notes", title: "Notes", systemImage: "doc.text"),
        MobileTabSpec(id: "tasks", title: "Tasks", systemImage: "checklist"),
        MobileTabSpec(id: "graph", title: "Graph", systemImage: "point.3.connected.trianglepath.dotted"),
        MobileTabSpec(id: "settings", title: "Settings", systemImage: "gearshape"),
    ]
}
