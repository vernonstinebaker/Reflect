import Testing
import Foundation
@testable import Reflect

@Suite("GraphRegistry")
@MainActor
struct GraphRegistryTests {
    private func makeRegistry() -> (GraphRegistry, UserDefaults) {
        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        let registry = GraphRegistry(defaults: defaults)
        return (registry, defaults)
    }

    private func makeFolder() -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("reflect-graphreg-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test("register, list, and remove graphs")
    func crud() {
        let (registry, defaults) = makeRegistry()
        let folder = makeFolder()
        registry.register(url: folder, name: "Work")
        registry.register(url: makeFolder(), name: nil)

        #expect(registry.graphs.count == 2)
        #expect(registry.graphs.first { $0.id == folder.path }?.name == "Work")

        registry.remove(id: folder.path)
        #expect(registry.graphs.count == 1)
        defaults.removePersistentDomain(forName: UUID().uuidString)
    }

    @Test("re-registering updates the name instead of duplicating")
    func dedupe() {
        let (registry, defaults) = makeRegistry()
        let folder = makeFolder()
        registry.register(url: folder, name: "A")
        registry.register(url: folder, name: "B")
        #expect(registry.graphs.count == 1)
        #expect(registry.graphs.first?.name == "B")
        defaults.removePersistentDomain(forName: UUID().uuidString)
    }

    @Test("recents sort by last opened")
    func recents() throws {
        let (registry, defaults) = makeRegistry()
        let first = makeFolder()
        let second = makeFolder()
        registry.register(url: first, name: "First")
        try? Thread.sleep(forTimeInterval: 0.02)
        registry.register(url: second, name: "Second")

        registry.touch(id: first.path)
        #expect(registry.recents.first?.id == first.path)
        #expect(registry.recents.count == 2)
        defaults.removePersistentDomain(forName: UUID().uuidString)
    }
}
