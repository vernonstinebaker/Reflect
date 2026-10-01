import Testing
import Foundation
@testable import Reflect

@Suite("GitSync")
struct GitSyncTests {
    private func makeDir() -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("ReflectGitTests-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test("Init git repo in directory")
    func initRepo() throws {
        let dir = makeDir()
        let sync = GitSync(directory: dir)
        try sync.initRepo()
        let gitDir = dir.appendingPathComponent(".git")
        #expect(FileManager.default.fileExists(atPath: gitDir.path))
    }

    @Test("Commit notes and verify log")
    func commitAndLog() throws {
        let dir = makeDir()
        let sync = GitSync(directory: dir)
        try sync.initRepo()
        try sync.config(user: "Test User", email: "test@example.com")

        let notesDir = dir.appendingPathComponent("notes")
        try FileManager.default.createDirectory(at: notesDir, withIntermediateDirectories: true)
        try "Hello from git sync".write(to: notesDir.appendingPathComponent("note1.md"), atomically: true, encoding: .utf8)

        try sync.addAndCommit(message: "Add first note")

        let log = try sync.log(limit: 5)
        #expect(log.count == 1)
        #expect(log[0].message == "Add first note")
        #expect(log[0].author == "Test User")
    }

    @Test("Multiple commits produce correct log")
    func multipleCommits() throws {
        let dir = makeDir()
        let sync = GitSync(directory: dir)
        try sync.initRepo()
        try sync.config(user: "Dev", email: "dev@example.com")

        let notesDir = dir.appendingPathComponent("notes")
        try FileManager.default.createDirectory(at: notesDir, withIntermediateDirectories: true)
        try "Note one".write(to: notesDir.appendingPathComponent("a.md"), atomically: true, encoding: .utf8)
        try sync.addAndCommit(message: "First commit")

        try "Note two".write(to: notesDir.appendingPathComponent("b.md"), atomically: true, encoding: .utf8)
        try sync.addAndCommit(message: "Second commit")

        let log = try sync.log(limit: 10)
        #expect(log.count == 2)
        #expect(log[0].message == "Second commit")
        #expect(log[1].message == "First commit")
    }

    @Test("Status shows uncommitted changes")
    func status() throws {
        let dir = makeDir()
        let sync = GitSync(directory: dir)
        try sync.initRepo()
        try sync.config(user: "Test", email: "t@e.com")

        let notesDir = dir.appendingPathComponent("notes")
        try FileManager.default.createDirectory(at: notesDir, withIntermediateDirectories: true)
        try "new content".write(to: notesDir.appendingPathComponent("new.md"), atomically: true, encoding: .utf8)

        let status = try sync.status()
        #expect(status.hasChanges)
        #expect(!status.untrackedFiles.isEmpty)
    }

    @Test("Clean repo has no changes")
    func cleanStatus() throws {
        let dir = makeDir()
        let sync = GitSync(directory: dir)
        try sync.initRepo()
        try sync.config(user: "Test", email: "t@e.com")

        let notesDir = dir.appendingPathComponent("notes")
        try FileManager.default.createDirectory(at: notesDir, withIntermediateDirectories: true)
        try "content".write(to: notesDir.appendingPathComponent("a.md"), atomically: true, encoding: .utf8)
        try sync.addAndCommit(message: "Initial")

        let status = try sync.status()
        #expect(!status.hasChanges)
    }
}
