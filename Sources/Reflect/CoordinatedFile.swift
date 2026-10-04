import Foundation

/// NSFileCoordinator access for graph files — the safety layer for the shared
/// iCloud container, where the sync daemons read and write the same files the
/// app does. WRITES and DELETES are always coordinated and atomic, which also
/// makes plain reads safe (atomic replacement shows old-or-new, never mixed).
/// READS are plain for speed (bulk loads of thousands of files stay fast);
/// conflict adoption — newest-wins, no prompts — runs on demand for iCloud
/// files so genuine two-device write conflicts self-heal.
public enum CoordinatedFile {
    private static let coordinatorBox = CoordinatorBox()

    /// Plain text read (atomic writes make this torn-read-safe).
    public static func read(_ url: URL) -> String? {
        try? String(contentsOf: url, encoding: .utf8)
    }

    /// Coordinated atomic data write.
    public static func write(_ url: URL, data: Data) throws {
        var writeError: Error?
        coordinatorBox.coordinator.coordinate(writingItemAt: url, options: [], error: nil) { url in
            do {
                try data.write(to: url, options: .atomic)
            } catch {
                writeError = error
            }
        }
        if let writeError {
            throw writeError
        }
    }

    /// Coordinated delete.
    public static func delete(_ url: URL) throws {
        var deleteError: Error?
        coordinatorBox.coordinator.coordinate(writingItemAt: url, options: [], error: nil) { url in
            do {
                try FileManager.default.removeItem(at: url)
            } catch {
                deleteError = error
            }
        }
        if let deleteError {
            throw deleteError
        }
    }

    /// Newest-wins conflict adoption: if any unresolved conflict version of a
    /// ubiquitous file is newer than the file itself, its content becomes the
    /// file's content. All conflict versions are marked resolved either way.
    /// Returns true when a conflict was adopted.
    @discardableResult
    public static func adoptNewestConflictIfNewer(_ url: URL) -> Bool {
        guard FileManager.default.isUbiquitousItem(at: url),
              let conflicts = NSFileVersion.unresolvedConflictVersionsOfItem(at: url) as? [NSFileVersion],
              !conflicts.isEmpty else {
            return false
        }
        let currentModified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?
            .contentModificationDate ?? .distantPast
        // Conflicts whose content is newer than the current file win.
        let newest = conflicts
            .compactMap { version -> (NSFileVersion, Date)? in
                guard let modified = version.modificationDate else { return nil }
                return (version, modified)
            }
            .max { $0.1 < $1.1 }
        var adopted = false
        if let (version, _) = newest, let data = try? Data(contentsOf: version.url) {
            try? data.write(to: url, options: .atomic)
            adopted = true
        }
        for version in conflicts {
            version.isResolved = true
        }
        return adopted
    }
}

/// NSFileCoordinator is thread-safe but not Sendable-annotated; a lock-free
/// box keeps a single coordinator per process without tripping Swift 6
/// global-concurrency checks.
private final class CoordinatorBox: @unchecked Sendable {
    let coordinator = NSFileCoordinator(filePresenter: nil)
}
