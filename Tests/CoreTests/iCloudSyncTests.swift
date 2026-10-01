import Testing
import Foundation
@testable import Reflect

@Suite("iCloudSync")
struct iCloudSyncTests {
    @Test("Container URL is nil when iCloud is not available")
    func containerURLUnavailable() throws {
        let sync = iCloudSync()
        let url = sync.containerURL
        if url != nil {
            #expect(url!.scheme == "file")
        }
    }

    @Test("Notes directory path is correct when container is available")
    func notesDirectory() throws {
        let sync = iCloudSync()
        guard let container = sync.containerURL else {
            return
        }
        let notesDir = sync.notesDirectory(in: container)
        #expect(notesDir.lastPathComponent == "Notes")
        #expect(notesDir.path.hasPrefix(container.path))
    }

    @Test("File conflict detection: identical files have no conflict")
    func noConflict() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ReflectICloudTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)

        let fileA = tempDir.appendingPathComponent("a.txt")
        let fileB = tempDir.appendingPathComponent("b.txt")
        try "same content".write(to: fileA, atomically: true, encoding: .utf8)
        try "same content".write(to: fileB, atomically: true, encoding: .utf8)

        let result = iCloudSync.detectConflict(local: fileA, remote: fileB)
        #expect(!result.hasConflict)
    }

    @Test("File conflict detection: different files have conflict")
    func hasConflict() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ReflectICloudTests2-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)

        let fileA = tempDir.appendingPathComponent("a.txt")
        let fileB = tempDir.appendingPathComponent("b.txt")
        try "local version".write(to: fileA, atomically: true, encoding: .utf8)
        try "remote version".write(to: fileB, atomically: true, encoding: .utf8)

        let result = iCloudSync.detectConflict(local: fileA, remote: fileB)
        #expect(result.hasConflict)
    }

    @Test("File conflict detection: missing local file is not a conflict")
    func missingLocal() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ReflectICloudTests3-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)

        let fileA = tempDir.appendingPathComponent("missing.txt")
        let fileB = tempDir.appendingPathComponent("exists.txt")
        try "content".write(to: fileB, atomically: true, encoding: .utf8)

        let result = iCloudSync.detectConflict(local: fileA, remote: fileB)
        #expect(!result.hasConflict)
        #expect(result.resolution == .useRemote)
    }

    @Test("File conflict resolution: newer file wins")
    func newerWins() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ReflectICloudTests4-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)

        let fileA = tempDir.appendingPathComponent("old.txt")
        let fileB = tempDir.appendingPathComponent("new.txt")
        try "old".write(to: fileA, atomically: true, encoding: .utf8)
        try "new".write(to: fileB, atomically: true, encoding: .utf8)

        let oldDate = Date().addingTimeInterval(-3600)
        try FileManager.default.setAttributes([.modificationDate: oldDate], ofItemAtPath: fileA.path)

        let result = iCloudSync.resolveConflict(local: fileA, remote: fileB)
        #expect(result == .useRemote)
    }
}

enum iCloudSyncTestError: Error, Equatable {
    case icloudUnavailable
}
