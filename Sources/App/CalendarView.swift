import SwiftUI
#if canImport(AppKit)
import AppKit
#endif
import EventKit
import Reflect

/// EventKit-backed calendar provider for macOS. Authorization is requested on
/// first use; without it the provider yields no events and the daily view
/// simply shows nothing.
@MainActor
final class EventKitCalendarProvider: CalendarProvider {
    private let store = EKEventStore()
    private let settingsStore = CalendarSettingsStore()
    private var accessGranted: Bool?

    var accessState: Bool? {
        let status = EKEventStore.authorizationStatus(for: .event)
        switch status {
        case .fullAccess, .writeOnly: return true
        case .denied, .restricted: return false
        default: return nil
        }
    }

    var authorizationDenied: Bool {
        EKEventStore.authorizationStatus(for: .event) == .denied
            || EKEventStore.authorizationStatus(for: .event) == .restricted
    }

    func requestAccess() async -> Bool {
        let granted = await requestAccessIfNeeded()
        accessGranted = granted
        return granted
    }

    func events(from start: Date, to end: Date) async throws -> [GraphCalendarEvent] {
        let settings = settingsStore.settings
        guard settings.enabled else { return [] }

        if accessGranted == nil {
            accessGranted = EKEventStore.authorizationStatus(for: .event) == .fullAccess
        }
        guard accessGranted == true else { return [] }

        let calendars = store.calendars(for: .event).filter { event in
            settings.calendarIDs.isEmpty || settings.calendarIDs.contains(event.calendarIdentifier)
        }
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: calendars)
        let ekEvents = store.events(matching: predicate)

        return ekEvents.map { event in
            GraphCalendarEvent(
                id: event.eventIdentifier ?? UUID().uuidString,
                title: event.title ?? "",
                startsAt: event.startDate,
                endsAt: event.endDate,
                allDay: event.isAllDay,
                canceled: event.status == .canceled,
                declinedByUser: participantStatus(for: event) == .declined
            )
        }
    }

    nonisolated private func participantStatus(for event: EKEvent) -> EKParticipantStatus? {
        event.attendees?
            .first(where: { $0.isCurrentUser })?
            .participantStatus
    }

    private func requestAccessIfNeeded() async -> Bool {
        if #available(macOS 14.0, *) {
            return await withCheckedContinuation { continuation in
                store.requestFullAccessToEvents { granted, _ in
                    continuation.resume(returning: granted)
                }
            }
        } else {
            return await withCheckedContinuation { continuation in
                store.requestAccess(to: .event) { granted, _ in
                    continuation.resume(returning: granted)
                }
            }
        }
    }
}

struct CalendarSectionView: View {
    @Environment(AppState.self) private var appState
    @State private var events: [GraphCalendarEvent] = []
    @State private var provider: EventKitCalendarProvider?
    @State private var granted: Bool?
    @State private var loadTask: Task<Void, Never>?
    @State private var calendarSettings = CalendarSettingsStore()

    var body: some View {
        Group {
            if !calendarSettings.settings.enabled {
                EmptyView()
            } else if provider?.authorizationDenied == true {
                VStack(alignment: .leading, spacing: 6) {
                    Text("CALENDAR")
                        .font(.system(size: 10, weight: .semibold))
                        .tracking(0.04)
                        .foregroundStyle(Theme.textMuted)
                    Text("Access denied in System Settings.")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textSecondary)
                    Button("Open Privacy Settings") {
                        #if canImport(AppKit)
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
                            NSWorkspace.shared.open(url)
                        }
                        #else
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                        #endif
                    }
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.accent)
                    .buttonStyle(.plain)
                }
            } else if granted != true {
                VStack(alignment: .leading, spacing: 6) {
                    Text("CALENDAR")
                        .font(.system(size: 10, weight: .semibold))
                        .tracking(0.04)
                        .foregroundStyle(Theme.textMuted)
                    Button("Allow Calendar Access") {
                        Task {
                            granted = await provider?.requestAccess() == true
                            await loadEvents()
                        }
                    }
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.accent)
                    .buttonStyle(.plain)
                }
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Text("TODAY'S EVENTS")
                        .font(.system(size: 10, weight: .semibold))
                        .tracking(0.04)
                        .foregroundStyle(Theme.textMuted)
                    if shownEvents.isEmpty {
                        Text("No events")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.textMuted)
                    }
                    ForEach(shownEvents) { event in
                        eventRow(event)
                    }
                }
            }
        }
        .task(id: appState.selectedDate) {
            while !Task.isCancelled {
                if provider == nil {
                    provider = EventKitCalendarProvider()
                }
                let wasGranted = granted == true
                granted = provider?.accessState
                if granted == true && (!wasGranted || events.isEmpty) {
                    await loadEvents()
                }
                try? await Task.sleep(for: .seconds(3))
            }
        }
        .onDisappear { loadTask?.cancel() }
    }

    private var shownEvents: [GraphCalendarEvent] {
        CalendarContext.displayEvents(events)
    }

    private func loadEvents() async {
        guard let provider, granted == true else { return }
        loadTask?.cancel()
        let start = appState.selectedDate
        let end = start.addingTimeInterval(86_400)
        loadTask = Task {
            let fetched = (try? await provider.events(from: start, to: end)) ?? []
            events = fetched
        }
        await loadTask?.value
    }

    private func eventRow(_ event: GraphCalendarEvent) -> some View {
        HStack(spacing: 8) {
            Text(Self.timeText(event.startsAt))
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(Theme.textMuted)
            Text(event.title)
                .font(.system(size: 12))
                .foregroundStyle(Theme.text)
                .lineLimit(1)
            Spacer()
            Button {
                let meeting = CalendarContext.MeetingBlock(
                    title: event.title,
                    startsAt: event.startsAt,
                    attendees: []
                )
                if let daily = appState.selectedNote {
                    try? CalendarContext.insertMeeting(meeting, into: daily, store: appState.store)
                }
            } label: {
                Image(systemName: "plus.circle")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textMuted)
            }
            .buttonStyle(.plain)
            .help("Insert into the daily note")
        }
    }

    private static func timeText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }
}
