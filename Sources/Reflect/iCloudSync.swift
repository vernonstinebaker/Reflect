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

    /// Timestamp-based default: the newer side wins.
    public static func resolveConflict(local: URL, remote: URL) -> ConflictResult.Resolution {
        let fm = FileManager.default
        guard fm.fileExists(atPath: local.path) else { return .useRemote }
        guard fm.fileExists(atPath: remote.path) else { return .useLocal }
        let localContent = (try? Data(contentsOf: local)) ?? Data()
        let remoteContent = (try? Data(contentsOf: remote)) ?? Data()
        if localContent == remoteContent { return .none }
        let localDate = (try? fm.attributesOfItem(atPath: local.path)[.modificationDate] as? Date) ?? .distantPast
        let remoteDate = (try? fm.attributesOfItem(atPath: remote.path)[.modificationDate] as? Date) ?? .distantPast
        return localDate >= remoteDate ? .useLocal : .useRemote
    }

    public enum Strategy: Sendable, Equatable {
        case keepLocal
        case keepRemote
        case keepBoth
    }

    @discardableResult
    public static func resolve(local: URL, remote: URL, strategy: Strategy) -> ConflictResult.Resolution {
        let fm = FileManager.default
        if !fm.fileExists(atPath: local.path) { return .useRemote }
        if !fm.fileExists(atPath: remote.path) { return .useLocal }

        let localContent = (try? Data(contentsOf: local)) ?? Data()
        let remoteContent = (try? Data(contentsOf: remote)) ?? Data()
        if localContent == remoteContent { return .none }

        switch strategy {
        case .keepLocal:
            try? fm.removeItem(at: remote)
            try? localContent.write(to: remote, options: .atomic)
            return .useLocal
        case .keepRemote:
            try? remoteContent.write(to: local, options: .atomic)
            return .useRemote
        case .keepBoth:
            // The losing side is preserved beside the winner as `<name>.conflict`
            // so nothing is silently lost.
            try? localContent.write(to: URL(fileURLWithPath: remote.path + ".conflict"), options: .atomic)
            return .merge
        }
    }
}
