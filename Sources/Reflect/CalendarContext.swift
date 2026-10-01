import Foundation

public struct GraphCalendarEvent: Sendable, Equatable, Identifiable {
    public let id: String
    public let title: String
    public let startsAt: Date
    public let endsAt: Date
    public let allDay: Bool
    public let canceled: Bool
    public let declinedByUser: Bool

    public init(
        id: String,
        title: String,
        startsAt: Date,
        endsAt: Date,
        allDay: Bool,
        canceled: Bool,
        declinedByUser: Bool
    ) {
        self.id = id
        self.title = title
        self.startsAt = startsAt
        self.endsAt = endsAt
        self.allDay = allDay
        self.canceled = canceled
        self.declinedByUser = declinedByUser
    }
}

public protocol CalendarProvider: Sendable {
    func events(from: Date, to: Date) async throws -> [GraphCalendarEvent]
}

public struct MockCalendarProvider: CalendarProvider {
    let eventsByDay: [Date: [GraphCalendarEvent]]

    public init(eventsByDay: [Date: [GraphCalendarEvent]]) {
        self.eventsByDay = eventsByDay
    }

    public func events(from: Date, to: Date) async throws -> [GraphCalendarEvent] {
        eventsByDay.values.flatMap { $0 }
            .filter { $0.startsAt >= from.addingTimeInterval(-1) && $0.startsAt <= to }
    }
}

public enum CalendarContext {
    private static let placeholderNames: Set<String> = ["block", "busy"]

    /// v1 display rules: drop all-day, canceled, declined, untitled events and
    /// busy-block placeholders; dedupe by id; sort by start then title.
    public static func displayEvents(_ events: [GraphCalendarEvent]) -> [GraphCalendarEvent] {
        var seen = Set<String>()
        return events
            .filter { event in
                let name = event.title.trimmingCharacters(in: .whitespaces).lowercased()
                if name.isEmpty || placeholderNames.contains(name) { return false }
                if event.allDay || event.canceled || event.declinedByUser { return false }
                return true
            }
            .filter { seen.insert($0.id).inserted }
            .sorted { lhs, rhs in
                if lhs.startsAt != rhs.startsAt {
                    return lhs.startsAt < rhs.startsAt
                }
                return lhs.title < rhs.title
            }
    }

    public struct MeetingBlock: Sendable, Equatable {
        public let title: String
        public let startsAt: Date
        public let attendees: [String]

        public init(title: String, startsAt: Date, attendees: [String]) {
            self.title = title
            self.startsAt = startsAt
            self.attendees = attendees
        }
    }

    @MainActor
    public static func insertMeeting(_ meeting: MeetingBlock, into daily: GraphNote, store: GraphStore) throws {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        var lines: [String] = ["", "- Meeting: \(meeting.title) at \(formatter.string(from: meeting.startsAt))"]
        for attendee in meeting.attendees where !attendee.trimmingCharacters(in: .whitespaces).isEmpty {
            lines.append("  - [[\(attendee)]]")
        }
        let split = Frontmatter.split(daily.source)
        var body = split.body
        body += lines.joined(separator: "\n") + "\n"
        let source = split.raw == nil ? body : "---\n\(split.raw!)\n---\n\n\(body)"
        try store.save(path: daily.path, source: source)
    }
}

public struct CalendarSettings: Codable, Sendable, Equatable {
    public var enabled: Bool
    public var calendarIDs: [String]

    public init(enabled: Bool = false, calendarIDs: [String] = []) {
        self.enabled = enabled
        self.calendarIDs = calendarIDs
    }
}

public final class CalendarSettingsStore: @unchecked Sendable {
    private static let key = "calendarSettings"
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public var settings: CalendarSettings {
        get {
            guard let data = defaults.data(forKey: Self.key),
                  let decoded = try? JSONDecoder().decode(CalendarSettings.self, from: data) else {
                return CalendarSettings()
            }
            return decoded
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                defaults.set(data, forKey: Self.key)
            }
        }
    }
}
