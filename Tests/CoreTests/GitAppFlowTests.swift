import Testing
import Foundation
@testable import Reflect

/// Reproduces the Settings → Git Sync button sequence exactly as the app
/// performs it, so "Commit & Push does nothing" can be confirmed or refuted
/// at the engine level.
@Suite("GitAppFlow")
@MainActor
struct GitAppFlowTests {
    @Test("the app's init → commit → status → log sequence works with user identity")
    func appCommitFlow() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("reflect-gitappflow-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let store = try GraphStore(folder: dir)
        _ = try store.createNote(title: "First", body: "content one")
        _ = try store.createNote(title: "Second", body: "content two")

        let sync = GitSync(directory: dir)
        try sync.initRepo() // the button calls initRepo every time; must be idempotent
        try sync.initRepo() // clicking twice must not fail

        let statusBefore = try sync.status()
        #expect(statusBefore.hasChanges, "fresh graph must report uncommitted notes")

        try sync.commit(message: "Sync from Reflect", name: "Vernon", email: "vernon@example.com")

        let statusAfter = try sync.status()
        #expect(statusAfter.hasChanges == false, "commit must leave a clean tree")

        let log = try sync.log(limit: 1)
        #expect(log.count == 1)
        #expect(log[0].author == "Vernon")
        #expect(log[0].message == "Sync from Reflect")

        // A second Commit & Push click with a clean tree must be detectable
        // so the UI can say "Nothing to commit" instead of surfacing a failure.
        #expect(try sync.status().hasChanges == false)

        try? FileManager.default.removeItem(at: dir)
    }
}
