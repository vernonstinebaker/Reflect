import Testing
import Foundation
@testable import Reflect

@Suite("Performance", .serialized)
@MainActor
struct PerformanceTests {
    private func makeGraph() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("reflect-perf-\(UUID().uuidString)")
        let notes = dir.appendingPathComponent("notes", isDirectory: true)
        try FileManager.default.createDirectory(at: notes, withIntermediateDirectories: true)
        return dir
    }

    @Test("10k-note graph loads within 2 seconds")
    func largeGraphLoad() throws {
        let dir = try makeGraph()
        let notesDir = dir.appendingPathComponent("notes", isDirectory: true)
        for i in 0..<10_000 {
            let source = "---\nid: \(ULID.generate(timeMillis: UInt64(i)))\n---\n\n# Note \(i)\n\nBody content for note \(i) with [[Note \(max(0, i - 1))]] link.\n"
            try source.write(to: notesDir.appendingPathComponent("note-\(i).md"), atomically: true, encoding: .utf8)
        }

        let start = Date()
        let store = try GraphStore(folder: dir)
        let elapsed = Date().timeIntervalSince(start)
        #expect(store.notes.count == 10_000)
        #expect(elapsed < 2.0, "loading 10k notes took \(elapsed)s")

        let resolveStart = Date()
        _ = store.resolve(title: "Note 5000")
        #expect(Date().timeIntervalSince(resolveStart) < 0.5)
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("FTS reindex of 5k notes completes within 2 seconds")
    func reindexPerformance() throws {
        let dir = try makeGraph()
        let store = try GraphStore(folder: dir)
        for i in 0..<5_000 {
            try store.createNote(title: "Perf \(i)", body: "searchable alpha beta content number \(i)")
        }
        let index = SearchIndex(directory: dir)
        let start = Date()
        try index.reindexAll(notes: store.notes)
        let elapsed = Date().timeIntervalSince(start)
        #expect(elapsed < 2.0, "reindexing 5k notes took \(elapsed)s")

        let results = try index.search("alpha beta", notes: store.notes)
        #expect(results.count > 0)
        try? FileManager.default.removeItem(at: dir)
    }
}

@Suite("ParityAudit")
@MainActor
struct ParityAuditTests {
    private func makeGraph() throws -> (GraphStore, URL) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("reflect-parity-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return (try GraphStore(folder: dir), dir)
    }

    // One test per reference-README headline feature; each drives the public
    // API a user-facing surface is built on.
    @Test("daily notes: app opens to today, capture defaults there")
    func dailyNotes() throws {
        let (store, dir) = try makeGraph()
        let daily = try store.ensureDaily(date: Date())
        #expect(GraphPaths.isDaily(daily.path))
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("wiki links and backlinks")
    func linksAndBacklinks() throws {
        let (store, dir) = try makeGraph()
        let target = try store.createNote(title: "Roadmap", body: "plan")
        try store.createNote(title: "Letter", body: "see [[Roadmap]]")
        let backlinks = BacklinkEngine.backlinks(to: target, store: store)
        #expect(backlinks.count == 1)
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("local search over notes with snippets")
    func search() throws {
        let (store, dir) = try makeGraph()
        try store.createNote(title: "Physics", body: "quantum entanglement")
        let index = SearchIndex(directory: dir)
        try index.reindexAll(notes: store.notes)
        let results = try index.search("entanglement", notes: store.notes)
        #expect(results.first?.snippet.contains("entanglement") == true)
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("private notes exclude content from AI and external services")
    func privateNotes() async throws {
        let (store, dir) = try makeGraph()
        let note = try store.createNote(title: "Secret", body: "classified")
        try store.save(path: note.path, source: Frontmatter.upsert(note.source, private_: true))
        let privateNote = try #require(store.note(id: note.id))
        #expect(privateNote.isPrivate)

        let searcher = SemanticSearch(indexDirectory: dir, provider: MockEmbeddingProvider())
        try await searcher.index(note: privateNote)
        #expect(searcher.chunkCount(noteID: note.id) == 0)

        let context = ChatContext.assemble(results: [SearchResult(id: "s", note: privateNote, snippet: "")], store: store)
        #expect(context.citations.isEmpty)
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("sync choices: git versioned backup")
    func gitSync() throws {
        let working = FileManager.default.temporaryDirectory
            .appendingPathComponent("reflect-parity-git-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: working, withIntermediateDirectories: true)
        let sync = GitSync(directory: working)
        try sync.initRepo()
        try "note".write(to: working.appendingPathComponent("n.md"), atomically: true, encoding: .utf8)
        try sync.commit(message: "v1", name: "User", email: "u@x.com")
        #expect(try sync.log(limit: 1).count == 1)
        try? FileManager.default.removeItem(at: working)
    }

    @Test("sync choices: iCloud conflict resolution keeps both sides")
    func iCloudSync() throws {
        let local = FileManager.default.temporaryDirectory
            .appendingPathComponent("pl-\(UUID().uuidString).md")
        let remote = FileManager.default.temporaryDirectory
            .appendingPathComponent("pr-\(UUID().uuidString).md")
        try "local".write(to: local, atomically: true, encoding: .utf8)
        try "remote".write(to: remote, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: local) }
        defer { try? FileManager.default.removeItem(at: remote) }
        let sidecar = URL(fileURLWithPath: remote.path + ".conflict")
        defer { try? FileManager.default.removeItem(at: sidecar) }

        let result = Reflect.iCloudSync.resolve(local: local, remote: remote, strategy: .keepBoth)
        #expect(result == .merge)
        #expect(FileManager.default.fileExists(atPath: sidecar.path))
    }

    @Test("audio memos transcribe into the daily note")
    func audioMemos() throws {
        let (store, dir) = try makeGraph()
        let daily = try store.ensureDaily(date: Date())
        try AudioMemo.insertTranscript("spoken words", memoName: "2026-06-12-0900.m4a", into: daily, store: store)
        #expect(try #require(store.note(path: daily.path)).source.contains("spoken words"))
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("markdown graph remains plain files usable in any editor")
    func plainFiles() throws {
        let (store, dir) = try makeGraph()
        let note = try store.createNote(title: "Portable", body: "plain markdown")
        let raw = try String(contentsOf: dir.appendingPathComponent(note.path), encoding: .utf8)
        #expect(raw.contains("# Portable"))
        #expect(raw.hasPrefix("---\nid:"))
        _ = store
        try? FileManager.default.removeItem(at: dir)
    }
}
