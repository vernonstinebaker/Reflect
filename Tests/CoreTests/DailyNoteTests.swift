import Testing
import Foundation
@testable import Reflect

@Suite("DailyNote")
struct DailyNoteTests {
    private var tempDir: URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("ReflectDailyTests-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @MainActor
    private func makeStore() -> NotesStore {
        NotesStore(directory: tempDir)
    }

    @Test("Daily note filename follows YYYY-MM-DD format")
    @MainActor
    func dailyNoteNaming() throws {
        let s = makeStore()
        let note = try s.dailyNote(for: Date())
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        let expectedName = formatter.string(from: Date())
        #expect(note.title == expectedName)
    }

    @Test("Same day returns same daily note (idempotent)")
    @MainActor
    func dailyNoteIdempotent() throws {
        let s = makeStore()
        let first = try s.dailyNote(for: Date())
        let second = try s.dailyNote(for: Date())
        #expect(first.id == second.id)
    }

    @Test("Different days return different daily notes")
    @MainActor
    func dailyNoteDifferentDays() throws {
        let s = makeStore()
        let today = Date()
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: today)!
        let todayNote = try s.dailyNote(for: today)
        let yesterdayNote = try s.dailyNote(for: yesterday)
        #expect(todayNote.id != yesterdayNote.id)
        #expect(todayNote.title != yesterdayNote.title)
    }

    @Test("Daily note content is empty on creation")
    @MainActor
    func dailyNoteEmptyContent() throws {
        let s = makeStore()
        let note = try s.dailyNote(for: Date())
        #expect(note.content == "")
    }
}
