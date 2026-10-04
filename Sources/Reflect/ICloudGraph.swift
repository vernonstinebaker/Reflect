import Foundation

/// The shared iCloud ubiquity container both apps use as their default
/// graph location. Files placed here sync automatically between the Mac
/// and iPhone; the one-time reconcile unions the pre-iCloud copies
/// (Mac's iCloud Drive folder, iPhone's sandbox graph) newest-wins per
/// file so nothing diverged is lost.
public enum ICloudGraph {
    public static let containerID = "iCloud.plus.agility.Reflect"
    public static let graphSubdirectory = "ReflectGraph"
    public static let reconciledDefaultsKey = "icloudGraphReconciled-v1"

    /// Nil when iCloud is unavailable (no account, no entitlement, or the
    /// container hasn't been provisioned yet).
    public static func containerURL(
        using provider: (String?) -> URL? = { FileManager.default.url(forUbiquityContainerIdentifier: $0) }
    ) -> URL? {
        provider(nil)
    }

    /// The graph folder inside the container.
    public static func graphURL(in container: URL) -> URL {
        container.appendingPathComponent(graphSubdirectory, isDirectory: true)
    }

    /// Pre-container default locations that should be migrated into the
    /// container and then abandoned.
    public static func isLegacyDefault(_ path: String) -> Bool {
        if path.contains("com~apple~CloudDocs/ReflectGraph") { return true }
        if path.hasSuffix("Documents/ReflectGraph") { return true }
        return false
    }

    /// Union merge of `sources` into `target/ReflectGraph`, newest-wins per
    /// file: missing files are copied, existing files are replaced only when
    /// the source copy is strictly newer. Idempotent. Hidden directories
    /// (.git) are skipped.
    public static func reconcile(sources: [URL], into target: URL) throws {
        let fm = FileManager.default
        let graph = graphURL(in: target)
        try fm.createDirectory(at: graph, withIntermediateDirectories: true)

        for source in sources {
            let sourcePath = source.standardizedFileURL.resolvingSymlinksInPath().path
            let enumerator = fm.enumerator(
                at: source,
                includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey],
                options: [.skipsHiddenFiles, .skipsPackageDescendants])
            while let element = enumerator?.nextObject() {
                let item = (element as! URL).standardizedFileURL.resolvingSymlinksInPath()
                let values = try? item.resourceValues(forKeys: [.isDirectoryKey])
                if values?.isDirectory == true { continue }
                guard item.path.hasPrefix(sourcePath + "/") else { continue }
                let relative = String(item.path.dropFirst(sourcePath.count + 1))
                if relative == ".git" || relative.hasPrefix(".git/") { continue }
                let destination = graph.appendingPathComponent(relative)
                try fm.createDirectory(
                    at: destination.deletingLastPathComponent(),
                    withIntermediateDirectories: true)
                if fm.fileExists(atPath: destination.path) {
                    let sourceDate = (try? item.resourceValues(forKeys: [.contentModificationDateKey]))?
                        .contentModificationDate ?? .distantPast
                    let targetDate = (try? destination.resourceValues(forKeys: [.contentModificationDateKey]))?
                        .contentModificationDate ?? .distantPast
                    guard sourceDate > targetDate else { continue }
                    // Replace in place — don't copy over a live file.
                    try? fm.removeItem(at: destination)
                }
                try? fm.copyItem(at: item, to: destination)
            }
        }
    }

    /// Kick off downloads for iCloud placeholder files in the graph so notes
    /// materialize quickly instead of failing reads one by one. No-op for a
    /// plain local folder (everything is already "current").
    @discardableResult
    public static func primeDownloads(in graphFolder: URL) -> Int {
        let fm = FileManager.default
        let enumerator = fm.enumerator(
            at: graphFolder,
            includingPropertiesForKeys: [.ubiquitousItemDownloadingStatusKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants])
        var primed = 0
        while let element = enumerator?.nextObject() as? URL {
            guard fm.isUbiquitousItem(at: element) else { continue }
            let status = try? element.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey])
                .ubiquitousItemDownloadingStatus
            if status != .current {
                try? fm.startDownloadingUbiquitousItem(at: element)
                primed += 1
            }
        }
        return primed
    }

    /// One-time per device: union the pre-container graphs into the iCloud
    /// container, then mark the device reconciled so later deletions (which
    /// iCloud propagates) are never resurrected by a re-reconcile.
    public static func prepareDefaultGraph(
        defaults: UserDefaults,
        container: URL?,
        sources: [URL]
    ) {
        guard let container, !defaults.bool(forKey: reconciledDefaultsKey) else { return }
        let existing = sources.filter { FileManager.default.fileExists(atPath: $0.path) }
        do {
            try reconcile(sources: existing, into: container)
            defaults.set(true, forKey: reconciledDefaultsKey)
        } catch {
            // Leave the flag unset: the next launch retries the merge.
        }
    }
}
