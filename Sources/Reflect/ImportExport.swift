import Foundation

public struct ImportReport: Sendable, Equatable {
    public var imported: Int
    public var skipped: Int
}

public enum ExportServiceError: Error, Equatable {
    case exportFailed(String)
}

@MainActor
public enum ExportService {
    struct ExportedNote: Codable {
        let path: String
        let id: String
        let title: String
        let source: String
    }

    /// Reflect-JSON export: a portable document of the whole graph.
    public static func exportJSON(store: GraphStore) throws -> Data {
        let notes = store.notes
            .filter { !$0.isTemplate }
            .map { ExportedNote(path: $0.path, id: $0.id, title: $0.title, source: $0.source) }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(notes)
    }

    /// Markdown ZIP of the graph folder, written by ZipWriter (pure Swift —
    /// works on iOS, where there is no ditto to shell out to). The archive
    /// keeps the graph folder name as the top-level directory; `.git` is
    /// excluded (device-local history is not part of the notes export).
    public static func exportZip(store: GraphStore, to destination: URL) throws {
        let fm = FileManager.default
        // Standardize: temp paths go through /var → /private/var symlinks,
        // and the enumerator hands back resolved URLs.
        let rootPath = store.folder.standardizedFileURL.path
        let enumerator = fm.enumerator(
            at: store.folder,
            includingPropertiesForKeys: [.isDirectoryKey])
        var files: [(path: String, data: Data)] = []
        while let item = enumerator?.nextObject() as? URL {
            let values = try? item.resourceValues(forKeys: [.isDirectoryKey])
            if values?.isDirectory == true { continue }
            let itemPath = item.standardizedFileURL.path
            guard itemPath.hasPrefix(rootPath + "/") else { continue }
            let relative = String(itemPath.dropFirst(rootPath.count + 1))
            if relative == ".git" || relative.hasPrefix(".git/") { continue }
            guard let data = try? Data(contentsOf: item) else { continue }
            files.append(("ReflectGraph/" + relative, data))
        }
        guard !files.isEmpty else {
            throw ExportServiceError.exportFailed("The graph folder is empty")
        }
        try ZipWriter.write(containing: files, to: destination)
    }
}

@MainActor
public enum ImportService {
    @discardableResult
    public static func importJSON(_ data: Data, into store: GraphStore) throws -> ImportReport {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let notes = try? decoder.decode([ExportService.ExportedNote].self, from: data) else {
            throw ExportServiceError.exportFailed("unrecognized export format")
        }
        var report = ImportReport(imported: 0, skipped: 0)
        for note in notes {
            if store.note(id: note.id) != nil {
                report.skipped += 1
                continue
            }
            _ = try store.importNote(source: note.source, preferredPath: note.path)
            report.imported += 1
        }
        return report
    }

    @discardableResult
    public static func importFolder(at source: URL, into store: GraphStore) throws -> ImportReport {
        var report = ImportReport(imported: 0, skipped: 0)
        let enumerator = FileManager.default.enumerator(
            at: source,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        )
        while let element = enumerator?.nextObject() {
            let url = (element as! URL).standardizedFileURL
            guard url.pathExtension == "md" else { continue }
            guard let raw = try? String(contentsOf: url, encoding: .utf8) else { continue }

            let parsed = Frontmatter.parse(Frontmatter.split(raw).raw)
            if let existingID = parsed.data.id, store.note(id: existingID) != nil {
                report.skipped += 1
                continue
            }
            let incomingTitle = parsed.data.title ?? NoteSource.title(in: raw)
            if let incomingTitle, store.resolve(title: incomingTitle) != nil {
                report.skipped += 1
                continue
            }
            var withID = raw
            if parsed.data.id == nil {
                withID = Frontmatter.upsert(raw, id: ULID.generate())
            }
            _ = try store.importNote(source: withID, preferredPath: nil)
            report.imported += 1
        }
        return report
    }

    @discardableResult
    public static func importZip(at zip: URL, into store: GraphStore) throws -> ImportReport {
        let staging = FileManager.default.temporaryDirectory
            .appendingPathComponent("reflect-unzip-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: staging) }

        #if os(macOS)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = ["-x", "-k", zip.path, staging.path]
        process.standardOutput = Pipe()
        process.standardError = Pipe()
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw ExportServiceError.exportFailed("ditto extraction failed")
        }
        #else
        throw ExportServiceError.exportFailed("ZIP import requires macOS")
        #endif

        // The archive may contain the graph folder itself or its contents.
        let entries = (try? FileManager.default.contentsOfDirectory(
            at: staging, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
        if let inner = entries.first(where: { $0.hasDirectoryPath && !$0.lastPathComponent.hasPrefix("__") }) {
            return try importFolder(at: inner, into: store)
        }
        return try importFolder(at: staging, into: store)
    }
}

@MainActor
public enum BackupService {
    /// Snapshot the graph into its hidden `.reflect-backups/<timestamp>/` tree.
    @discardableResult
    public static func backup(store: GraphStore) throws -> URL {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        let destination = store.folder
            .appendingPathComponent(".reflect-backups", isDirectory: true)
            .appendingPathComponent(formatter.string(from: Date()), isDirectory: true)
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)

        for note in store.notes {
            let target = destination.appendingPathComponent(note.path)
            try FileManager.default.createDirectory(
                at: target.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try note.source.write(to: target, atomically: true, encoding: .utf8)
        }
        return destination
    }
}
