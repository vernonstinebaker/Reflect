import Testing
import Foundation
@testable import Reflect

@Suite("CalendarContext")
@MainActor
struct CalendarContextTests {
    private func event(
        id: String = "e1",
        title: String,
        startsAt: Double,
        allDay: Bool = false,
        canceled: Bool = false,
        declined: Bool = false
    ) -> GraphCalendarEvent {
        GraphCalendarEvent(
            id: id,
            title: title,
            startsAt: Date(timeIntervalSince1970: startsAt),
            endsAt: Date(timeIntervalSince1970: startsAt + 1800),
            allDay: allDay,
            canceled: canceled,
            declinedByUser: declined
        )
    }

    private let dayStart = Date(timeIntervalSince1970: 1_780_000_000)

    @Test("display rules drop placeholders, all-day, canceled, and declined")
    func displayRules() {
        let events = [
            event(id: "busy", title: "BUSY", startsAt: 0),
            event(id: "block", title: "block", startsAt: 1),
            event(id: "untitled", title: "   ", startsAt: 2),
            event(id: "allday", title: "OOO", startsAt: 3, allDay: true),
            event(id: "canceled", title: "Retro", startsAt: 4, canceled: true),
            event(id: "declined", title: "Lunch", startsAt: 5, declined: true),
            event(id: "real", title: "Real Meeting", startsAt: 6),
        ]
        let shown = CalendarContext.displayEvents(events)
        #expect(shown.count == 1)
        #expect(shown[0].id == "real")
    }

    @Test("events sort by start time then title, deduped by id")
    func sorting() {
        let events = [
            event(id: "b", title: "Zeta", startsAt: 200),
            event(id: "a", title: "Alpha", startsAt: 100),
            event(id: "c", title: "Beta", startsAt: 200),
            event(id: "a", title: "Alpha", startsAt: 100),
        ]
        let shown = CalendarContext.displayEvents(events)
        #expect(shown.map(\.id) == ["a", "c", "b"])
    }

    @Test("insert-meeting appends a formatted block with attendee backlinks")
    func insertMeeting() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("reflect-cal-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let store = try GraphStore(folder: dir)
        let daily = try store.ensureDaily(date: Date())

        let meeting = CalendarContext.MeetingBlock(
            title: "Roadmap Review",
            startsAt: dayStart,
            attendees: ["Ada Lovelace", "Grace Hopper"]
        )
        try CalendarContext.insertMeeting(meeting, into: daily, store: store)

        let updated = try #require(store.note(path: daily.path))
        #expect(updated.source.contains("- Meeting: Roadmap Review"))
        #expect(updated.source.contains("[[Ada Lovelace]]"))
        #expect(updated.source.contains("[[Grace Hopper]]"))
        try? FileManager.default.removeItem(at: dir)
    }
}

@Suite("EventKitProvider")
@MainActor
struct EventKitProviderTests {
    @Test("disabled by default until the setting is enabled")
    func defaultDisabled() {
        let defaults = UserDefaults(suiteName: "reflect-cal-test-\(UUID().uuidString)")!
        let store = CalendarSettingsStore(defaults: defaults)
        #expect(store.settings.enabled == false)
    }

    @Test("settings persist enabled flag and calendar ids")
    func settingsPersistence() {
        let suite = "reflect-cal-test-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        let store = CalendarSettingsStore(defaults: defaults)
        store.settings = CalendarSettings(enabled: true, calendarIDs: ["work", "home"])
        let reopened = CalendarSettingsStore(defaults: UserDefaults(suiteName: suite)!)
        #expect(reopened.settings.enabled)
        #expect(reopened.settings.calendarIDs == ["work", "home"])
    }

    @Test("mock provider fetches events for a day range")
    func mockFetch() async throws {
        let day = Calendar.current.startOfDay(for: Date())
        let provider = MockCalendarProvider(eventsByDay: [day: [
            GraphCalendarEvent(
                id: "m1", title: "Standup",
                startsAt: day.addingTimeInterval(3600),
                endsAt: day.addingTimeInterval(5400),
                allDay: false, canceled: false, declinedByUser: false
            ),
        ]])
        let events = try await provider.events(from: day, to: day.addingTimeInterval(86_400))
        #expect(events.count == 1)
        #expect(events[0].title == "Standup")
    }
}
