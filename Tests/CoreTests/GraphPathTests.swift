import Testing
import Foundation
@testable import Reflect

@Suite("GraphPaths")
struct GraphPathTests {
    @Test("dailyPath builds daily/YYYY-MM-DD.md for a real calendar date")
    func dailyPathBuilds() throws {
        #expect(try GraphPaths.dailyPath("2026-06-12") == "daily/2026-06-12.md")
    }

    @Test("dailyPath rejects non-ISO and impossible dates")
    func dailyPathRejects() {
        #expect(throws: (any Error).self) { _ = try GraphPaths.dailyPath("2026-2-12") }
        #expect(throws: (any Error).self) { _ = try GraphPaths.dailyPath("2026-13-01") }
        #expect(throws: (any Error).self) { _ = try GraphPaths.dailyPath("2026-02-31") }
        #expect(throws: (any Error).self) { _ = try GraphPaths.dailyPath("hello") }
    }

    @Test("isDaily and dateFromDailyPath roundtrip")
    func dailyRoundtrip() {
        #expect(GraphPaths.isDaily("daily/2026-06-12.md"))
        #expect(!GraphPaths.isDaily("daily/2026-06-12.txt"))
        #expect(!GraphPaths.isDaily("notes/2026-06-12.md"))
        #expect(GraphPaths.dateFromDailyPath("daily/2026-06-12.md") == "2026-06-12")
        #expect(GraphPaths.dateFromDailyPath("notes/x.md") == nil)
    }

    @Test("impossible daily-shaped date is a plain note, not a daily")
    func impossibleDateIsPlainNote() {
        #expect(!GraphPaths.isDaily("daily/2026-02-31.md"))
        #expect(GraphPaths.dateFromDailyPath("daily/2026-02-31.md") == nil)
    }

    @Test("classifyGraphPath sorts notes, attachments, and rejects the rest")
    func classify() {
        #expect(GraphPaths.classifyGraphPath("notes/meeting-notes.md") == .note)
        #expect(GraphPaths.classifyGraphPath("daily/2026-06-12.md") == .note)
        #expect(GraphPaths.classifyGraphPath("templates/journal.md") == .note)
        #expect(GraphPaths.classifyGraphPath("deep/nested/note.md") == .note)
        #expect(GraphPaths.classifyGraphPath("assets/photo.png") == .attachment)
        #expect(GraphPaths.classifyGraphPath("audio-memos/memo.m4a") == .attachment)
        #expect(GraphPaths.classifyGraphPath("assets/IMAGE.PNG") == .attachment)
        #expect(GraphPaths.classifyGraphPath("assets/image.PNG") == .attachment)
        #expect(GraphPaths.classifyGraphPath("notes/extract.txt") == .attachment)
        #expect(GraphPaths.classifyGraphPath("notes/extract.swift") == nil)
        #expect(GraphPaths.classifyGraphPath(".hidden/note.md") == nil)
        #expect(GraphPaths.classifyGraphPath("/absolute/note.md") == nil)
        #expect(GraphPaths.classifyGraphPath("notes/../evil.md") == nil)
        #expect(GraphPaths.classifyGraphPath("assets/thing.md") == nil)
        #expect(GraphPaths.classifyGraphPath("note.md") == .note)
    }

    @Test("foldGraphPath is NFC + ASCII-only lowering")
    func foldGraphPath() {
        #expect(GraphPaths.foldGraphPath("Notes/Café.md") == "notes/café.md")
        #expect(GraphPaths.foldGraphPath("NOTES/X.md") == "notes/x.md")
    }

    @Test("mayContainNotes prunes reserved trees")
    func prune() {
        #expect(GraphPaths.mayContainNotes("notes/a/b.md"))
        #expect(!GraphPaths.mayContainNotes("assets/sub/dir"))
        #expect(!GraphPaths.mayContainNotes(".git/objects"))
    }

    @Test("date validation via Date components")
    func calendarDate() {
        #expect(GraphPaths.isCalendarDate("2026-06-12"))
        #expect(!GraphPaths.isCalendarDate("2026-02-31"))
        #expect(!GraphPaths.isCalendarDate("26-02-31"))
    }
}
