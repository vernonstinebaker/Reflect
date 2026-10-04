import Foundation
import Testing
@testable import Reflect

@Suite("ICloudGraph")
struct ICloudGraphTests {
    private func makeDir(_ name: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(name)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func write(_ text: String, _ relative: String, to dir: URL,
                       modified: Date? = nil) throws {
        let file = dir.appendingPathComponent(relative)
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: file, atomically: true, encoding: .utf8)
        if let modified {
            try FileManager.default.setAttributes(
                [.modificationDate: modified], ofItemAtPath: file.path)
        }
    }

    private func read(_ relative: String, from dir: URL) throws -> String {
        try String(contentsOf: dir.appendingPathComponent(relative), encoding: .utf8)
    }

    @Test("reconcile copies everything into an empty container")
    func emptyContainer() throws {
        let local = try makeDir("local")
        let container = try makeDir("container")
        try write("# Local Note\n", "notes/local.md", to: local)
        try write("today", "daily/2026-10-04.md", to: local)

        try ICloudGraph.reconcile(sources: [local], into: container)

        #expect(try read("ReflectGraph/notes/local.md", from: container) == "# Local Note\n")
        #expect(try read("ReflectGraph/daily/2026-10-04.md", from: container) == "today")
    }

    @Test("reconcile is newest-wins per file and unions unique files")
    func newestWins() throws {
        let mac = try makeDir("mac")
        let phone = try makeDir("phone")
        let container = try makeDir("container")

        let older = Date(timeIntervalSinceNow: -7_200) // two hours ago
        let newer = Date(timeIntervalSinceNow: -600)   // ten minutes ago

        // The daily note diverged: the phone's copy is newer.
        try write("mac daily edit", "daily/2026-10-04.md", to: mac, modified: older)
        try write("phone daily edit", "daily/2026-10-04.md", to: phone, modified: newer)
        // A Mac-only note and a phone-only note.
        try write("untitled", "notes/untitled.md", to: mac, modified: older)
        try write("phone note", "notes/phone-note.md", to: phone, modified: newer)

        // Mac migrated first.
        try ICloudGraph.reconcile(sources: [mac], into: container)
        // Then the phone reconciles against the non-empty container.
        try ICloudGraph.reconcile(sources: [phone], into: container)

        #expect(try read("ReflectGraph/daily/2026-10-04.md", from: container) == "phone daily edit")
        #expect(try read("ReflectGraph/notes/untitled.md", from: container) == "untitled")
        #expect(try read("ReflectGraph/notes/phone-note.md", from: container) == "phone note")
    }

    @Test("container files newer than local sources are preserved")
    func containerNewerPreserved() throws {
        let local = try makeDir("local")
        let container = try makeDir("container")
        let older = Date(timeIntervalSinceNow: -7_200)
        let newer = Date(timeIntervalSinceNow: -600)

        try write("old body", "notes/kept.md", to: local, modified: older)
        try write("synced body", "notes/kept.md", to: container.appendingPathComponent("ReflectGraph"), modified: newer)

        try ICloudGraph.reconcile(sources: [local], into: container)

        #expect(try read("ReflectGraph/notes/kept.md", from: container) == "synced body")
    }

    @Test("legacy default graph locations are detected")
    func legacyDetection() {
        #expect(ICloudGraph.isLegacyDefault(
            "/Users/user/Library/Mobile Documents/com~apple~CloudDocs/ReflectGraph"))
        #expect(ICloudGraph.isLegacyDefault(
            "/var/mobile/Containers/.../Documents/ReflectGraph"))
        #expect(!ICloudGraph.isLegacyDefault(
            "/Users/user/Library/Mobile Documents/iCloud~plus~agility~Reflect/ReflectGraph"))
        #expect(!ICloudGraph.isLegacyDefault(
            "/Users/user/Notes/My Own Graph"))
    }

    @Test("current() prefers the container, ignores legacy saved paths, honors custom ones")
    func currentResolution() throws {
        let container = try makeDir("ubiquity")
        let custom = try makeDir("custom-graph")
        let defaults = UserDefaults(suiteName: "reflect-icloud-test-\(UUID().uuidString)")!

        // A legacy saved path must not pin the app to the old location…
        defaults.set(
            "/Users/user/Library/Mobile Documents/com~apple~CloudDocs/ReflectGraph",
            forKey: GraphLocation.defaultsKey)
        let resolved = GraphLocation.current(
            defaults: defaults,
            containerProvider: { id in id == ICloudGraph.containerID ? container : nil })
        #expect(resolved == container.appendingPathComponent(ICloudGraph.graphSubdirectory))

        // …but a genuinely custom folder still wins.
        defaults.set(custom.path, forKey: GraphLocation.defaultsKey)
        let customResolved = GraphLocation.current(
            defaults: defaults,
            containerProvider: { _ in container })
        #expect(customResolved == custom)

        // No container available: fall back to the saved path.
        defaults.set(
            "/Users/user/Library/Mobile Documents/com~apple~CloudDocs/ReflectGraph",
            forKey: GraphLocation.defaultsKey)
        let fallback = GraphLocation.current(
            defaults: defaults,
            containerProvider: { _ in nil })
        #expect(fallback.path.hasSuffix("ReflectGraph"))
    }
}

@Suite("ICloudGraph primeDownloads")
struct ICloudGraphPrimeTests {
    @Test("priming a local folder is a safe no-op")
    func localNoOp() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("reflect-prime-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(
            at: folder.appendingPathComponent("notes"), withIntermediateDirectories: true)
        try "body".write(to: folder.appendingPathComponent("notes/a.md"), atomically: true, encoding: .utf8)
        let primed = ICloudGraph.primeDownloads(in: folder)
        #expect(primed == 0)
        try? FileManager.default.removeItem(at: folder)
    }
}
