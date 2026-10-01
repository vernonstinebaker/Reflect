import Foundation

public struct ConflictResult: Sendable, Equatable {
    public enum Resolution: Sendable, Equatable {
        case none
        case useLocal
        case useRemote
        case merge
    }

    public var hasConflict: Bool
    public var resolution: Resolution

    public init(hasConflict: Bool, resolution: Resolution) {
        self.hasConflict = hasConflict
        self.resolution = resolution
    }
}

public final class iCloudSync: @unchecked Sendable {
    public var containerURL: URL? {
        FileManager.default.url(
            forUbiquityContainerIdentifier: "iCloud.reflect-app"
        )
    }

    public init() {}

    public func notesDirectory(in container: URL) -> URL {
        container.appendingPathComponent("Notes", isDirectory: true)
    }

    public static func detectConflict(local: URL, remote: URL) -> ConflictResult {
        let fm = FileManager.default
        let localExists = fm.fileExists(atPath: local.path)
        let remoteExists = fm.fileExists(atPath: remote.path)

        if !localExists && !remoteExists {
            return ConflictResult(hasConflict: false, resolution: .none)
        }
        if !localExists {
            return ConflictResult(hasConflict: false, resolution: .useRemote)
        }
        if !remoteExists {
            return ConflictResult(hasConflict: false, resolution: .useLocal)
        }

        let localContent = (try? Data(contentsOf: local))
        let remoteContent = (try? Data(contentsOf: remote))

        if localContent == remoteContent {
            return ConflictResult(hasConflict: false, resolution: .none)
        }

        return ConflictResult(hasConflict: true, resolution: .merge)
    }

    public static func resolveConflict(local: URL, remote: URL) -> ConflictResult.Resolution {
        let fm = FileManager.default
        let localExists = fm.fileExists(atPath: local.path)
        let remoteExists = fm.fileExists(atPath: remote.path)

        if !localExists { return .useRemote }
        if !remoteExists { return .useLocal }

        let localContent = (try? Data(contentsOf: local))
        let remoteContent = (try? Data(contentsOf: remote))
        if localContent == remoteContent { return .none }

        let localDate = (try? fm.attributesOfItem(atPath: local.path)[.modificationDate] as? Date) ?? .distantPast
        let remoteDate = (try? fm.attributesOfItem(atPath: remote.path)[.modificationDate] as? Date) ?? .distantPast

        if localDate >= remoteDate { return .useLocal }
        return .useRemote
    }
}
