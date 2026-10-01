import Foundation
import os

public struct Note: Codable, Identifiable, Sendable, Equatable {
    public let id: String
    public var title: String
    public var content: String
    public let createdAt: Date
    public var modifiedAt: Date

    public init(id: String, title: String, content: String, createdAt: Date, modifiedAt: Date) {
        self.id = id
        self.title = title
        self.content = content
        self.createdAt = createdAt
        self.modifiedAt = modifiedAt
    }
}

@MainActor
public final class NotesStore: ObservableObject {
    private let directory: URL
    private let log = Logger(subsystem: "Reflect", category: "NotesStore")
    @Published private(set) var notes: [Note] = []

    public init(directory: URL) {
        self.directory = directory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        self.notes = (try? loadAll()) ?? []
    }

    public func createNote(title: String, content: String) throws -> Note {
        let now = Date()
        let note = Note(id: UUID().uuidString, title: title, content: content, createdAt: now, modifiedAt: now)
        try save(note)
        notes.insert(note, at: 0)
        return note
    }

    public func note(id: String) -> Note? {
        notes.first { $0.id == id }
    }

    public func updateNote(id: String, title: String? = nil, content: String? = nil) throws {
        guard let index = notes.firstIndex(where: { $0.id == id }) else {
            throw NotesStoreError.noteNotFound(id: id)
        }
        if let title { notes[index].title = title }
        if let content { notes[index].content = content }
        notes[index].modifiedAt = Date()
        try save(notes[index])
    }

    public func deleteNote(id: String) throws {
        guard let index = notes.firstIndex(where: { $0.id == id }) else {
            throw NotesStoreError.noteNotFound(id: id)
        }
        try FileManager.default.removeItem(at: noteFileURL(id: id))
        notes.remove(at: index)
    }

    public var allNotes: [Note] { notes }

    public func dailyNote(for date: Date) throws -> Note {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        let dayString = formatter.string(from: date)

        if let existing = notes.first(where: { $0.title == dayString }) {
            return existing
        }
        return try createNote(title: dayString, content: "")
    }

    private func noteFileURL(id: String) -> URL {
        directory.appendingPathComponent("\(id).json")
    }

    private func save(_ note: Note) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(note)
        try data.write(to: noteFileURL(id: note.id), options: .atomic)
    }

    private func loadAll() throws -> [Note] {
        let files = try FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ).filter { $0.pathExtension == "json" }

        let decoder = JSONDecoder()
        var result: [Note] = []
        for file in files {
            let data = try Data(contentsOf: file)
            result.append(try decoder.decode(Note.self, from: data))
        }
        return result.sorted { $0.modifiedAt > $1.modifiedAt }
    }
}

public enum NotesStoreError: Error, Equatable {
    case noteNotFound(id: String)
}
