import Foundation

public struct GraphNote: Sendable, Equatable, Identifiable {
    public var path: String
    public var id: String
    public var title: String
    public var source: String
    public var aliases: [String]
    public var isPrivate: Bool
    public var pinned: PinState
    public var isDaily: Bool
    public var isTemplate: Bool
    public var managed: Bool
    public var modifiedAt: Date
    public var createdAt: Date

    public var displayTitle: String {
        NoteSource.displayTitle(title)
    }
}

public enum GraphStoreError: Error, Equatable {
    case folderMissing(String)
    case noteNotFound(path: String)
    case writeFailed(String)
}

@MainActor
@Observable
public final class GraphStore {
    public let folder: URL
    public private(set) var notes: [GraphNote] = []

    private static let ulidShape = try! NSRegularExpression(pattern: #"^[0-7][0-9a-hjkmnp-tv-z]{25}$"#)

    public init(folder: URL) throws {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            throw GraphStoreError.folderMissing(folder.path)
        }
        self.folder = folder
        try reload()
    }

    public func note(path: String) -> GraphNote? {
        notes.first { $0.path == path }
    }

    public func note(id: String) -> GraphNote? {
        notes.first { $0.id == id }
    }

    public func reload() throws {
        try reload(preservingOrder: false)
    }

    /// Re-scan the folder. The initial load sorts by recency; watcher-driven
    /// reloads preserve the user's current ordering (updates in place, new
    /// notes at the top, deleted notes dropped) so neither selecting nor
    /// editing a note ever reshuffles the list.
    public func reload(preservingOrder: Bool) throws {
        var loaded: [GraphNote] = []
        let folderPath = folder.standardizedFileURL.resolvingSymlinksInPath().path
        let enumerator = FileManager.default.enumerator(
            at: folder,
            includingPropertiesForKeys: [.contentModificationDateKey, .isDirectoryKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        )
        while let element = enumerator?.nextObject() {
            let url = (element as! URL).standardizedFileURL.resolvingSymlinksInPath()
            let filePath = url.path
            guard filePath.hasPrefix(folderPath + "/") else { continue }
            let relative = String(filePath.dropFirst(folderPath.count + 1))
            guard GraphPaths.classifyGraphPath(relative) == .note else { continue }
            guard let note = try loadNote(path: relative, url: url) else { continue }
            loaded.append(note)
        }
        guard preservingOrder, !notes.isEmpty else {
            loaded.sort { $0.modifiedAt > $1.modifiedAt }
            notes = loaded
            return
        }
        var byID = Dictionary(uniqueKeysWithValues: loaded.map { ($0.id, $0) })
        var merged: [GraphNote] = []
        for existing in notes {
            if let updated = byID.removeValue(forKey: existing.id) {
                merged.append(updated)
            }
        }
        // New files surface at the top, newest first.
        let fresh = byID.values.sorted { $0.modifiedAt > $1.modifiedAt }
        notes = fresh + merged
    }

    private func url(for path: String) -> URL {
        folder.appendingPathComponent(path)
    }

    private func loadNote(path: String, url: URL? = nil) throws -> GraphNote? {
        let fileURL = url ?? self.url(for: path)
        guard let source = try? String(contentsOf: fileURL, encoding: .utf8) else {
            // iCloud placeholder (not yet downloaded): kick off the download;
            // the note appears on a later reload once materialized.
            if FileManager.default.isUbiquitousItem(at: fileURL) {
                try? FileManager.default.startDownloadingUbiquitousItem(at: fileURL)
            }
            return nil
        }
        let split = Frontmatter.split(source)
        let parsed = Frontmatter.parse(split.raw)
        let isDaily = GraphPaths.isDaily(path)
        let isTemplate = GraphPaths.isTemplatePath(path)
        let title: String
        if isDaily, let date = GraphPaths.dateFromDailyPath(path) {
            title = date
        } else {
            title = NoteSource.title(in: split.body, frontmatterTitle: parsed.data.title) ?? ""
        }
        var modified = Date.distantPast
        var created = Date.distantPast
        if let attributes = try? FileManager.default.attributesOfItem(atPath: fileURL.path) {
            if let date = attributes[.modificationDate] as? Date { modified = date }
            if let date = attributes[.creationDate] as? Date { created = date }
        }
        if created == .distantPast { created = modified }
        return GraphNote(
            path: path,
            id: parsed.data.id ?? path,
            title: title,
            source: source,
            aliases: parsed.data.aliases,
            isPrivate: parsed.data.isPrivate,
            pinned: parsed.pinned,
            isDaily: isDaily,
            isTemplate: isTemplate,
            managed: isManagedPath(path, id: parsed.data.id),
            modifiedAt: modified,
            createdAt: created
        )
    }

    // A rename away from the untitled placeholder is a birth rename, not a
    // retitle: the placeholder must not survive as an alias.
    private func isAliasWorthyTitle(_ title: String) -> Bool {
        title != "Untitled"
    }

    private func isManagedPath(_ path: String, id: String?) -> Bool {
        guard path.hasPrefix("\(GraphPaths.notesDir)/"),
              path.hasSuffix(".md"),
              let id,
              !id.isEmpty else {
            return false
        }
        let range = NSRange(location: 0, length: (id as NSString).length)
        return Self.ulidShape.firstMatch(in: id, range: range) != nil
    }

    // Display order is stable within a session: edits refresh in place and
    // new notes surface at the top; only reload() re-sorts by recency. Clicking
    // or editing a note must never reshuffle the list under the user.
    private func upsertNote(_ note: GraphNote) {
        if let index = notes.firstIndex(where: { $0.path == note.path || $0.id == note.id }) {
            notes[index] = note
        } else {
            notes.insert(note, at: 0)
        }
    }

    @discardableResult
    public func createNote(title: String, body: String = "") throws -> GraphNote {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let slug = Slug.forTitle(trimmedTitle)
        let path = try availablePath(forSlug: slug, excluding: nil)
        let markdown = trimmedTitle.isEmpty ? "" : "# \(trimmedTitle)\n"
        var source = markdown
        if !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            source += "\n\(body.trimmingCharacters(in: .whitespacesAndNewlines))\n"
        }
        let withID = Frontmatter.upsert(source, id: ULID.generate())
        try write(path: path, source: withID)
        guard let note = try loadNote(path: path) else {
            throw GraphStoreError.writeFailed(path)
        }
        upsertNote(note)
        return note
    }

    @discardableResult
    public func ensureDaily(date: Date, calendar: Calendar = .current) throws -> GraphNote {
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        let iso = String(format: "%04d-%02d-%02d", components.year ?? 1970, components.month ?? 1, components.day ?? 1)
        let path = try GraphPaths.dailyPath(iso)
        if let existing = note(path: path) {
            return existing
        }
        let source = Frontmatter.upsert("", id: ULID.generate())
        try write(path: path, source: source)
        guard let note = try loadNote(path: path) else {
            throw GraphStoreError.writeFailed(path)
        }
        upsertNote(note)
        return note
    }

    public func save(path: String, source: String) throws {
        guard let current = note(path: path) else {
            throw GraphStoreError.noteNotFound(path: path)
        }
        var writePath = path
        var source = source
        let newTitle = NoteSource.title(
            in: Frontmatter.split(source).body,
            frontmatterTitle: Frontmatter.parse(Frontmatter.split(source).raw).data.title
        ) ?? ""
        if current.managed && !newTitle.isEmpty && newTitle != current.title {
            let parsed = Frontmatter.parse(Frontmatter.split(source).raw)
            if isAliasWorthyTitle(current.title) && !parsed.data.aliases.contains(current.title) {
                source = Frontmatter.upsert(source, aliases: parsed.data.aliases + [current.title])
            }
            let slug = Slug.forTitle(newTitle)
            writePath = try availablePath(forSlug: slug, excluding: path)
            if writePath != path {
                try FileManager.default.moveItem(at: url(for: path), to: url(for: writePath))
            }
        }
        try write(path: writePath, source: source)
        if writePath != path {
            notes.removeAll { $0.path == path }
        }
        guard let refreshed = try loadNote(path: writePath) else {
            throw GraphStoreError.writeFailed(writePath)
        }
        upsertNote(refreshed)
    }

    public func body(of path: String) -> String {
        guard let note = note(path: path) else { return "" }
        return Frontmatter.split(note.source).body
    }

    public func saveBody(path: String, body: String) throws {
        guard let current = note(path: path) else {
            throw GraphStoreError.noteNotFound(path: path)
        }
        let split = Frontmatter.split(current.source)
        let source = split.raw == nil ? body : "---\n\(split.raw!)\n---\n\n\(body)"
        try save(path: path, source: source)
    }

    public func retitle(path: String, to newTitle: String) throws {
        guard let current = note(path: path) else {
            throw GraphStoreError.noteNotFound(path: path)
        }
        let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        var source = NoteSource.retitle(current.source, to: trimmed)
        if !current.title.isEmpty && isAliasWorthyTitle(current.title) && current.title != trimmed {
            let parsed = Frontmatter.parse(Frontmatter.split(source).raw)
            if !parsed.data.aliases.contains(current.title) {
                source = Frontmatter.upsert(source, aliases: parsed.data.aliases + [current.title])
            }
        }
        var newPath = path
        if current.managed && !trimmed.isEmpty {
            let slug = Slug.forTitle(trimmed)
            newPath = try availablePath(forSlug: slug, excluding: path)
            if newPath != path {
                try FileManager.default.moveItem(at: url(for: path), to: url(for: newPath))
            }
        }
        try write(path: newPath, source: source)
        if newPath != path {
            notes.removeAll { $0.path == path }
        }
        guard let refreshed = try loadNote(path: newPath) else {
            throw GraphStoreError.writeFailed(newPath)
        }
        upsertNote(refreshed)
    }

    @discardableResult
    public func importNote(source: String, preferredPath: String?) throws -> GraphNote {
        var finalSource = source
        let parsed = Frontmatter.parse(Frontmatter.split(finalSource).raw)
        if parsed.data.id == nil {
            finalSource = Frontmatter.upsert(finalSource, id: ULID.generate())
        }
        let finalParsed = Frontmatter.parse(Frontmatter.split(finalSource).raw)
        let id = finalParsed.data.id ?? ULID.generate()

        if let existingID = finalParsed.data.id, let existing = note(id: existingID) {
            return existing
        }

        let path: String
        if let preferredPath, GraphPaths.isNotePath(preferredPath) {
            path = preferredPath
        } else {
            let title = NoteSource.title(
                in: Frontmatter.split(finalSource).body,
                frontmatterTitle: finalParsed.data.title
            )
            let slug = Slug.forTitle(title ?? "imported")
            path = try availablePath(forSlug: slug, excluding: nil)
        }
        try write(path: path, source: finalSource)
        guard let note = try loadNote(path: path) else {
            throw GraphStoreError.writeFailed(path)
        }
        upsertNote(note)
        return note
    }

    /// macOS moves the file to the user's Trash; iOS has no user-visible
    /// Trash — `trashItem` there either fails or parks the file where it
    /// resurfaces on the next launch — so the file is removed outright and
    /// nil is returned.
    @discardableResult
    public func deleteNote(path: String) throws -> URL? {
        guard note(path: path) != nil else {
            throw GraphStoreError.noteNotFound(path: path)
        }
        let fileURL = url(for: path)
        #if os(macOS)
        var trashed: NSURL?
        try FileManager.default.trashItem(at: fileURL, resultingItemURL: &trashed)
        notes.removeAll { $0.path == path }
        if let nsURL = trashed {
            return nsURL as URL
        }
        throw GraphStoreError.writeFailed("trash failed for \(path)")
        #else
        try FileManager.default.removeItem(at: fileURL)
        notes.removeAll { $0.path == path }
        return nil
        #endif
    }

    public func resolve(title: String) -> GraphNote? {
        func keys(for note: GraphNote, folded: (String) -> String) -> [String] {
            [note.title] + note.aliases + NoteSource.subjectAliases(note.title)
        }
        func matches(_ note: GraphNote, key: String, fold: (String) -> String) -> Bool {
            keys(for: note, folded: fold).contains { fold($0) == key && !key.isEmpty }
        }
        let key = NoteSource.foldKey(title)
        if let exact = notes.first(where: { matches($0, key: key, fold: NoteSource.foldKey) }) {
            return exact
        }
        let fallback = NoteSource.foldKey(fallbackFolded(title))
        let loose = notes.filter { matches($0, key: fallback, fold: { NoteSource.foldKey(fallbackFolded($0)) }) }
        return loose.count == 1 ? loose[0] : nil
    }

    private static let leadingEmoji = try? NSRegularExpression(
        pattern: #"^(?:\\p{Extended_Pictographic}[\\uFE0F\\u200D\\p{Emoji_Modifier}]*[ \\t]*)+"#
    )

    private func fallbackFolded(_ value: String) -> String {
        var folded = value.precomposedStringWithCanonicalMapping
            .trimmingCharacters(in: .whitespaces)
            .lowercased()
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
        if let leadingEmoji = Self.leadingEmoji {
            let ns = folded as NSString
            folded = leadingEmoji.stringByReplacingMatches(
                in: folded,
                range: NSRange(location: 0, length: ns.length),
                withTemplate: ""
            )
        }
        return folded.trimmingCharacters(in: .whitespaces)
    }

    private func availablePath(forSlug slug: String, excluding: String?) throws -> String {
        var attempt = 1
        while true {
            let candidate = GraphPaths.notePath(Slug.withCollisionSuffix(slug, attempt: attempt))
            if candidate == excluding {
                return candidate
            }
            let existsInStore = notes.contains { $0.path == candidate }
            let existsOnDisk = FileManager.default.fileExists(atPath: url(for: candidate).path)
            if !existsInStore && !existsOnDisk {
                return candidate
            }
            attempt += 1
        }
    }

    private func write(path: String, source: String) throws {
        let fileURL = url(for: path)
        let directory = fileURL.deletingLastPathComponent()
        if !FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        do {
            try source.write(to: fileURL, atomically: true, encoding: .utf8)
        } catch {
            throw GraphStoreError.writeFailed("\(path): \(error.localizedDescription)")
        }
    }
}
