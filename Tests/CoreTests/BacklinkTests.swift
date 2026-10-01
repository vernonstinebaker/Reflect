import Testing
import Foundation
@testable import Reflect

@Suite("BacklinkEngine")
@MainActor
struct BacklinkEngineTests {
    private func makeGraph() throws -> (GraphStore, URL) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("reflect-backlinks-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return (try GraphStore(folder: dir), dir)
    }

    @Test("derives incoming links with snippets")
    func derivesBacklinks() throws {
        let (store, dir) = try makeGraph()
        let target = try store.createNote(title: "Roadmap", body: "the plan")
        try store.createNote(title: "Alpha", body: "See [[Roadmap]] for the plan")
        try store.createNote(title: "Beta", body: "no links here")

        let backlinks = BacklinkEngine.backlinks(to: target, store: store)
        #expect(backlinks.count == 1)
        #expect(backlinks[0].sourceTitle == "Alpha")
        #expect(backlinks[0].snippet.contains("[[Roadmap]]"))
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("matching is case-folded and alias-aware")
    func foldedAndAliases() throws {
        let (store, dir) = try makeGraph()
        let person = try store.createNote(title: "Ada Lovelace", body: "pioneer")

        try store.createNote(title: "Letter", body: "Dear [[ada lovelace]] and [[ADA LOVELACE]]")
        try store.createNote(title: "Stranger", body: "[[Nobody]]")

        let backlinks = BacklinkEngine.backlinks(to: person, store: store)
        #expect(backlinks.count == 1)
        #expect(backlinks[0].count == 2)
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("frontmatter aliases count as backlink targets")
    func aliasTargets() throws {
        let (store, dir) = try makeGraph()
        let dirURL = dir
        let root = dirURL.appendingPathComponent("notes", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try "---\nid: \(ULID.generate())\naliases: [Bob]\n---\n\n# Robert\n".write(
            to: root.appendingPathComponent("robert.md"), atomically: true, encoding: .utf8)
        try store.reload()
        let person = try #require(store.note(path: "notes/robert.md"))

        try store.createNote(title: "Letter", body: "Dear [[Bob]] and [[bob]]")
        let backlinks = BacklinkEngine.backlinks(to: person, store: store)
        #expect(backlinks.count == 1)
        #expect(backlinks[0].count == 2)
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("self-links are excluded and deleting the source removes its backlink")
    func selfAndDeleted() throws {
        let (store, dir) = try makeGraph()
        let target = try store.createNote(title: "Self", body: "links to [[Self]]")
        let source = try store.createNote(title: "Other", body: "points at [[Self]]")

        var backlinks = BacklinkEngine.backlinks(to: target, store: store)
        #expect(backlinks.count == 1)
        #expect(backlinks[0].sourcePath == source.path)

        try store.deleteNote(path: source.path)
        try store.reload()
        backlinks = BacklinkEngine.backlinks(to: target, store: store)
        #expect(backlinks.isEmpty)
        try? FileManager.default.removeItem(at: dir)
    }
}

@Suite("Aliases")
@MainActor
struct AliasTests {
    private func makeGraph() throws -> (GraphStore, URL) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("reflect-aliases-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return (try GraphStore(folder: dir), dir)
    }

    @Test("frontmatter aliases resolve wiki targets")
    func frontmatterAliases() throws {
        let (store, dir) = try makeGraph()
        let root = dir.appendingPathComponent("notes", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try "---\nid: \(ULID.generate())\naliases: [Bob]\n---\n\n# Robert\n".write(
            to: root.appendingPathComponent("robert.md"), atomically: true, encoding: .utf8)
        try store.reload()

        #expect(store.resolve(title: "bob")?.path == "notes/robert.md")
        #expect(store.resolve(title: "ROBERT")?.path == "notes/robert.md")
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("subject aliases (//) resolve wiki targets")
    func subjectAliasesResolve() throws {
        let (store, dir) = try makeGraph()
        try store.createNote(title: "Charlotte MacCaw // Mum", body: "family")
        #expect(store.resolve(title: "Mum")?.title == "Charlotte MacCaw // Mum")
        #expect(store.resolve(title: "charlotte maccaw") != nil)
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("ambiguous fallback matches stay unresolved")
    func ambiguousFallback() throws {
        let (store, dir) = try makeGraph()
        let a = try store.createNote(title: "🧠 Ideas", body: "one")
        let b = try store.createNote(title: "💡 Ideas", body: "two")

        #expect(store.resolve(title: "Ideas") == nil)
        #expect(store.resolve(title: "🧠 Ideas")?.path == a.path)
        #expect(store.resolve(title: "💡 Ideas")?.path == b.path)
        try? FileManager.default.removeItem(at: dir)
    }
}

@Suite("GraphWatcher")
@MainActor
struct GraphWatcherTests {
    private func waitUntil(_ condition: () -> Bool, timeout: TimeInterval = 3) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            usleep(20_000)
        }
        return condition()
    }

    @Test("external writes trigger a debounced reload")
    func reloadOnWrite() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("reflect-watcher-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let store = try GraphStore(folder: dir)

        final class Flag: @unchecked Sendable {
            private let lock = NSLock()
            private var value_ = false
            var value: Bool {
                get { lock.lock(); defer { lock.unlock() }; return value_ }
                set { lock.lock(); value_ = newValue; lock.unlock() }
            }
        }
        let flag = Flag()
        let watcher = try GraphWatcher(folder: dir, debounce: 0.05) {
            flag.value = true
        }

        let file = dir.appendingPathComponent("outside.md")
        try "# Outside\n".write(to: file, atomically: true, encoding: .utf8)

        #expect(waitUntil { flag.value })
        try store.reload()
        #expect(store.note(path: "outside.md")?.title == "Outside")

        watcher.stop()
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("watcher events stop after stop()")
    func stopStops() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("reflect-watcher2-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        final class Counter: @unchecked Sendable {
            var value = 0
        }
        let counter = Counter()
        let watcher = try GraphWatcher(folder: dir, debounce: 0.05) {
            counter.value += 1
        }
        watcher.stop()

        let file = dir.appendingPathComponent("after-stop.md")
        try "x".write(to: file, atomically: true, encoding: .utf8)
        Thread.sleep(forTimeInterval: 0.3)
        #expect(counter.value == 0)
        try? FileManager.default.removeItem(at: dir)
    }
}
