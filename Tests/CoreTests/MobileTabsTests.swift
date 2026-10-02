import Testing
import Foundation
@testable import Reflect

/// The iOS tab bar is built by iterating `MobileTabs.all` — this test is the
/// tripwire for tabs silently disappearing (as Graph did during the Phase 34
/// migration). If this fails, the mobile shell lost a tab.
@Suite("MobileTabs")
struct MobileTabsTests {
    @Test("the mobile shell exposes exactly the five tabs, in order")
    func tabRegistry() {
        let ids = MobileTabs.all.map(\.id)
        #expect(ids == ["daily", "notes", "tasks", "graph", "settings"])
    }

    @Test("graph tab is present with its title and symbol")
    func graphTab() {
        let graph = MobileTabs.all.first { $0.id == "graph" }
        #expect(graph != nil)
        #expect(graph?.title == "Graph")
        #expect(graph?.systemImage == "point.3.connected.trianglepath.dotted")
    }
}
