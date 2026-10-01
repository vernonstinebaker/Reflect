import Testing
import Foundation
@testable import Reflect

@Suite("GitSync Remote")
struct GitSyncRemoteTests {
    private func makeDir(_ label: String) -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("reflect-git-\(label)-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test("push and pull against a bare remote with user identity")
    func pushPull() throws {
        let working = makeDir("work")
        let remoteDir = makeDir("remote")
        _ = try GitSync.runGit(["init", "--bare", remoteDir.path])

        let sync = GitSync(directory: working)
        try sync.initRepo()
        try "hello".write(to: working.appendingPathComponent("notes.md"), atomically: true, encoding: .utf8)
        try sync.commit(
            message: "initial",
            name: "Ada Lovelace",
            email: "ada@example.com"
        )
        try sync.addRemote(name: "origin", url: remoteDir.path)
        try sync.push(remote: "origin", branch: try sync.currentBranch(), setUpstream: true)

        let clone = makeDir("clone")
        _ = try GitSync.runGit(["clone", remoteDir.path, clone.path])
        let cloned = try String(contentsOf: clone.appendingPathComponent("notes.md"), encoding: .utf8)
        #expect(cloned == "hello")

        // Identity comes from parameters, not the hardcoded test value.
        let sync2 = GitSync(directory: clone)
        let log = try sync2.log(limit: 1)
        #expect(log.first?.author == "Ada Lovelace")
    }

    @Test("committer identity is no longer hardcoded to Test")
    func identity() throws {
        let working = makeDir("identity")
        let sync = GitSync(directory: working)
        try sync.initRepo()
        try "x".write(to: working.appendingPathComponent("a.md"), atomically: true, encoding: .utf8)
        try sync.commit(message: "authored", name: "Grace Hopper", email: "grace@example.com")
        let log = try sync.log(limit: 1)
        #expect(log.first?.author == "Grace Hopper")
        #expect(log.first?.author != "Test")
    }

    @Test("pull detects conflicts on diverged edits")
    func conflictDetection() throws {
        let working = makeDir("conflict")
        let remoteDir = makeDir("conflict-remote")
        _ = try GitSync.runGit(["init", "--bare", remoteDir.path])

        let sync = GitSync(directory: working)
        try sync.initRepo()
        try "original".write(to: working.appendingPathComponent("note.md"), atomically: true, encoding: .utf8)
        try sync.commit(message: "base", name: "A", email: "a@x.com")
        try sync.addRemote(name: "origin", url: remoteDir.path)
        try sync.push(remote: "origin", branch: try sync.currentBranch(), setUpstream: true)

        // A clone diverges: rewrites note.md and pushes.
        let other = makeDir("other")
        _ = try GitSync.runGit(["clone", remoteDir.path, other.path])
        try "theirs version".write(to: other.appendingPathComponent("note.md"), atomically: true, encoding: .utf8)
        let otherSync = GitSync(directory: other)
        try otherSync.commit(message: "theirs", name: "B", email: "b@x.com")
        try otherSync.push(remote: "origin", branch: try otherSync.currentBranch(), setUpstream: false)

        // Local diverges too.
        try "mine version".write(to: working.appendingPathComponent("note.md"), atomically: true, encoding: .utf8)
        try sync.commit(message: "mine", name: "A", email: "a@x.com")

        #expect(throws: (any Error).self) {
            try sync.pull(remote: "origin", branch: try sync.currentBranch())
        }
        #expect(sync.hasMergeConflict())
        let conflicted = try String(contentsOf: working.appendingPathComponent("note.md"), encoding: .utf8)
        #expect(conflicted.contains("<<<<<<<"))
        #expect(conflicted.contains(">>>>>>>"))
        try sync.abortMerge()
        #expect(sync.hasMergeConflict() == false)
    }
}

@Suite("iCloud Conflicts")
struct iCloudConflictResolutionTests {
    private func makePair() throws -> (URL, URL) {
        let local = FileManager.default.temporaryDirectory
            .appendingPathComponent("conflict-local-\(UUID().uuidString).md")
        let remote = FileManager.default.temporaryDirectory
            .appendingPathComponent("conflict-remote-\(UUID().uuidString).md")
        try "local text".write(to: local, atomically: true, encoding: .utf8)
        try "remote text".write(to: remote, atomically: true, encoding: .utf8)
        return (local, remote)
    }

    @Test("keep-mine and keep-theirs replace the remote copy")
    func keepSides() throws {
        let (local, remote) = try makePair()
        defer { try? FileManager.default.removeItem(at: local) }
        defer { try? FileManager.default.removeItem(at: remote) }

        let mine = iCloudSync.resolve(local: local, remote: remote, strategy: .keepLocal)
        #expect(mine == .useLocal)
        #expect(try String(contentsOf: remote, encoding: .utf8) == "local text")

        let (local2, remote2) = try makePair()
        defer { try? FileManager.default.removeItem(at: local2) }
        defer { try? FileManager.default.removeItem(at: remote2) }
        let theirs = iCloudSync.resolve(local: local2, remote: remote2, strategy: .keepRemote)
        #expect(theirs == .useRemote)
        #expect(try String(contentsOf: local2, encoding: .utf8) == "remote text")
    }

    @Test("keep-both preserves the losing side as a conflict copy")
    func keepBoth() throws {
        let (local, remote) = try makePair()
        defer { try? FileManager.default.removeItem(at: local) }
        defer { try? FileManager.default.removeItem(at: remote) }

        let resolution = iCloudSync.resolve(local: local, remote: remote, strategy: .keepBoth)
        #expect(resolution == .merge)
        let sidecar = URL(fileURLWithPath: remote.path + ".conflict")
        defer { try? FileManager.default.removeItem(at: sidecar) }
        #expect(FileManager.default.fileExists(atPath: sidecar.path))
        let sidecarText = try String(contentsOf: sidecar, encoding: .utf8)
        #expect(sidecarText.contains("local text"))
        #expect(try String(contentsOf: remote, encoding: .utf8) == "remote text")
    }
}
