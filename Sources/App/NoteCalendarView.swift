import SwiftUI
import Reflect

/// Always-visible month grid in the context pane. Dates with associated
/// content (a daily note, or any note referencing `[[YYYY-MM-DD]]` via links
/// or scheduled tasks) are highlighted; clicking a date filters the notes
/// list to that day. Clicking the selected date again clears the filter.
struct NoteCalendarView: View {
    @Environment(AppState.self) private var appState
    @State private var monthAnchor: Date = {
        let now = Date()
        let components = Calendar.current.dateComponents([.year, .month], from: now)
        return Calendar.current.date(from: components) ?? now
    }()

    private var calendar: Calendar { Calendar.current }

    /// Compact in the macOS context pane, Apple-Calendar-scale on iOS.
    private struct Metrics {
        let monthTitleSize: CGFloat
        let chevronSize: CGFloat
        let chevronHit: CGFloat
        let weekdaySize: CGFloat
        let daySize: CGFloat
        let cellHeight: CGFloat
        let circleDiameter: CGFloat
        let chipSize: CGFloat

        static let mac = Metrics(
            monthTitleSize: 11, chevronSize: 9, chevronHit: 18,
            weekdaySize: 8, daySize: 10, cellHeight: 26, circleDiameter: 24, chipSize: 10)
        static let ios = Metrics(
            monthTitleSize: 17, chevronSize: 14, chevronHit: 34,
            weekdaySize: 11, daySize: 17, cellHeight: 40, circleDiameter: 34, chipSize: 13)
    }

    #if os(iOS)
    private var metrics = Metrics.ios
    #else
    private var metrics = Metrics.mac
    #endif

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(monthTitle)
                    .font(.system(size: metrics.monthTitleSize, weight: .semibold))
                    .foregroundStyle(Theme.text)
                Spacer()
                Button {
                    moveMonth(-1)
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: metrics.chevronSize, weight: .semibold))
                        .foregroundStyle(Theme.textMuted)
                        .frame(width: metrics.chevronHit, height: metrics.chevronHit)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Button {
                    moveMonth(1)
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: metrics.chevronSize, weight: .semibold))
                        .foregroundStyle(Theme.textMuted)
                        .frame(width: metrics.chevronHit, height: metrics.chevronHit)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            weekdayRow
            dayGrid

            if let day = appState.selectedDayFilter {
                Button {
                    appState.selectedDayFilter = nil
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: metrics.chipSize))
                        Text("Notes on \(day)")
                            .font(.system(size: metrics.chipSize, weight: .medium))
                        Spacer()
                    }
                    .foregroundStyle(Theme.accentSoftText)
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Data

    private var markedDates: Set<String> {
        var dates = Set<String>()
        for note in appState.store.notes {
            if note.isDaily, let day = GraphPaths.dateFromDailyPath(note.path) {
                dates.insert(day)
            }
            for link in WikiLink.parseAll(from: note.source)
            where GraphPaths.isCalendarDate(link.target) {
                dates.insert(link.target)
            }
        }
        return dates
    }

    private var monthTitle: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMMM yyyy"
        return formatter.string(from: monthAnchor)
    }

    private func moveMonth(_ delta: Int) {
        monthAnchor = calendar.date(byAdding: .month, value: delta, to: monthAnchor) ?? monthAnchor
    }

    // MARK: - Grid

    private var weekdayRow: some View {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let firstWeekday = calendar.firstWeekday
        var ordered: [String] = []
        for offset in 0..<symbols.count {
            let index = (firstWeekday - 1 + offset) % symbols.count
            ordered.append(symbols[index])
        }
        return HStack(spacing: 0) {
            ForEach(ordered, id: \.self) { symbol in
                Text(symbol.uppercased())
                    .font(.system(size: metrics.weekdaySize, weight: .semibold))
                    .foregroundStyle(Theme.textMuted)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private var dayGrid: some View {
        let marked = markedDates
        let days = daysInMonth(anchor: monthAnchor)
        let today = Self.iso(calendar.startOfDay(for: Date()))
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 2) {
            ForEach(Array(days.enumerated()), id: \.offset) { _, day in
                if let day {
                    dayCell(iso: Self.iso(day), dayNumber: calendar.component(.day, from: day), marked: marked, today: today)
                } else {
                    Color.clear.frame(height: metrics.cellHeight)
                }
            }
        }
    }

    private func daysInMonth(anchor: Date) -> [Date?] {
        guard
            let range = calendar.range(of: .day, in: .month, for: anchor),
            let firstOfMonth = calendar.date(from: calendar.dateComponents([.year, .month], from: anchor))
        else { return [] }
        let leading = (calendar.component(.weekday, from: firstOfMonth) - calendar.firstWeekday + 7) % 7
        var cells: [Date?] = Array(repeating: nil, count: leading)
        for day in 0..<range.count {
            cells.append(calendar.date(byAdding: .day, value: day, to: firstOfMonth))
        }
        return cells
    }

    private func dayCell(iso: String, dayNumber: Int, marked: Set<String>, today: String) -> some View {
        let isSelected = appState.selectedDayFilter == iso
        let isToday = iso == today
        let hasNotes = marked.contains(iso)

        return Button {
            appState.selectedDayFilter = isSelected ? nil : iso
        } label: {
            ZStack {
                if isSelected {
                    Circle().fill(Theme.accent)
                        .frame(width: metrics.circleDiameter, height: metrics.circleDiameter)
                } else if hasNotes {
                    Circle().fill(Theme.accentSoft)
                        .frame(width: metrics.circleDiameter, height: metrics.circleDiameter)
                }
                Text("\(dayNumber)")
                    .font(.system(size: metrics.daySize, weight: isSelected || hasNotes ? .semibold : .regular))
                    .foregroundStyle(
                        isSelected ? Color.white
                        : isToday ? Theme.accentSoftText
                        : hasNotes ? Theme.accentSoftText
                        : Theme.textMuted
                    )
                if isToday && !isSelected && !hasNotes {
                    Circle()
                        .stroke(Theme.accent.opacity(0.6), lineWidth: 1)
                        .frame(width: metrics.circleDiameter, height: metrics.circleDiameter)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: metrics.cellHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // Empty days and future days are not navigable — future days must
        // not spawn empty daily notes.
        .disabled(!hasNotes && !isToday || iso > today)
    }

    private static func iso(_ date: Date) -> String {
        let components = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", components.year ?? 1970, components.month ?? 1, components.day ?? 1)
    }
}
