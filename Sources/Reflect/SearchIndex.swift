import Foundation
import SQLite3

public struct SearchResult: Sendable, Equatable, Identifiable {
    public let id: String
    public let note: GraphNote
    public let snippet: String

    public init(id: String, note: GraphNote, snippet: String) {
        self.id = id
        self.note = note
        self.snippet = snippet
    }
}

public final class SearchIndex: @unchecked Sendable {
    private var db: OpaquePointer?
    private let dbPath: URL

    public init(directory: URL) {
        self.dbPath = directory.appendingPathComponent("reflect.sqlite")
        let cPath = dbPath.path as NSString
        var handle: OpaquePointer?
        sqlite3_open(cPath.utf8String, &handle)
        self.db = handle
        guard let db else { return }
        let createSQL = "CREATE VIRTUAL TABLE IF NOT EXISTS notes_fts USING fts5(note_id UNINDEXED, title, content)"
        sqlite3_exec(db, createSQL, nil, nil, nil)
    }

    deinit {
        if let db { sqlite3_close(db) }
    }

    private func errMsg(_ db: OpaquePointer) -> String {
        guard let ptr = sqlite3_errmsg(db) else { return "unknown error" }
        return String(cString: ptr)
    }

    public func index(note: GraphNote) throws {
        guard let db else { throw SearchIndexError.dbNotOpen }
        try execute("DELETE FROM notes_fts WHERE note_id = ?", bindings: [note.id])
        try execute(
            "INSERT INTO notes_fts (note_id, title, content) VALUES (?, ?, ?)",
            bindings: [note.id, note.title, note.source]
        )
    }

    public func reindexAll(notes: [GraphNote]) throws {
        guard let db else { throw SearchIndexError.dbNotOpen }
        try execute("BEGIN TRANSACTION", bindings: [])
        do {
            try execute("DELETE FROM notes_fts", bindings: [])
            for note in notes {
                try execute(
                    "INSERT INTO notes_fts (note_id, title, content) VALUES (?, ?, ?)",
                    bindings: [note.id, note.title, note.source]
                )
            }
            try execute("COMMIT", bindings: [])
        } catch {
            try? execute("ROLLBACK", bindings: [])
            throw error
        }
    }

    public func removeNote(id: String) throws {
        guard let db else { throw SearchIndexError.dbNotOpen }
        try execute("DELETE FROM notes_fts WHERE note_id = ?", bindings: [id])
    }

    public func search(_ query: String, notes: [GraphNote]) throws -> [SearchResult] {
        guard let db else { throw SearchIndexError.dbNotOpen }
        let terms = query.components(separatedBy: .whitespaces).filter { !$0.isEmpty }
        guard !terms.isEmpty else { return [] }
        let escapedQuery = terms.map { "\"\($0)\"" }.joined(separator: " ")

        var stmt: OpaquePointer?
        let sql = "SELECT note_id, snippet(notes_fts, 2, '<b>', '</b>', '...', 32) FROM notes_fts WHERE notes_fts MATCH ? ORDER BY rank LIMIT 20"
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            return []
        }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, (escapedQuery as NSString).utf8String, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))

        var results: [SearchResult] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let noteIDPtr = sqlite3_column_text(stmt, 0) else { continue }
            let noteID = String(cString: noteIDPtr)
            let snippetPtr = sqlite3_column_text(stmt, 1)
            let snippet = snippetPtr.map { String(cString: $0) } ?? ""
            if let note = notes.first(where: { $0.id == noteID }) {
                results.append(SearchResult(id: "\(noteID)-\(results.count)", note: note, snippet: snippet))
            }
        }
        return results
    }

    private func execute(_ sql: String, bindings: [String]) throws {
        guard let db else { throw SearchIndexError.dbNotOpen }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            throw SearchIndexError.sqlError(errMsg(db))
        }
        defer { sqlite3_finalize(stmt) }
        for (offset, binding) in bindings.enumerated() {
            sqlite3_bind_text(stmt, Int32(offset + 1), (binding as NSString).utf8String, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        }
        guard sqlite3_step(stmt) == SQLITE_DONE else {
            throw SearchIndexError.sqlError(errMsg(db))
        }
    }
}

public enum SearchIndexError: Error, Equatable {
    case dbNotOpen
    case sqlError(String)
}
