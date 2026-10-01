import Foundation

public struct GraphTask: Sendable, Equatable, Identifiable {
    public enum Group: String, CaseIterable, Sendable {
        case overdue
        case current
        case upcoming
        case unscheduled
        case completed
    }

    public let id: String
    public let path: String
    public let noteTitle: String
    public let lineNumber: Int
    public let text: String
    public let checked: Bool
    public let breadcrumb: String?
    public let scheduledFor: String?

    public var displayText: String {
        breadcrumb == nil ? text : "\(breadcrumb!) — \(text)"
    }
}

public enum TaskEngine {
    static let taskLineRegex = try! NSRegularExpression(
        pattern: #"^(?<indent>\s*)[-*+]\s+\[(?<marker>[ xX])\]\s+(?<text>.+?)\s*$"#
    )

    @MainActor
    public static func tasks(in store: GraphStore) -> [GraphTask] {
        store.notes
            .filter { !$0.isTemplate }
            .flatMap { extract(from: $0) }
    }

    public static func extract(from note: GraphNote) -> [GraphTask] {
        let lines = note.source.components(separatedBy: "\n")
        var tasks: [GraphTask] = []
        var breadcrumbs: [Int: String] = [:]   // indent -> breadcrumb text
        for (index, line) in lines.enumerated() {
            let nsLine = line as NSString
            guard let match = taskLineRegex.firstMatch(
                in: line,
                range: NSRange(location: 0, length: nsLine.length)
            ), let indentRange = Range(match.range(withName: "indent"), in: line),
                let markerRange = Range(match.range(withName: "marker"), in: line),
                let textRange = Range(match.range(withName: "text"), in: line) else {
                if let bullet = bulletBreadcrumbs(line) {
                    let indent = line.count - line.drop { $0 == " " || $0 == "\t" }.count
                    breadcrumbs[indent] = bullet
                }
                continue
            }
            let indent = line.distance(from: line.startIndex, to: indentRange.lowerBound)
            let marker = line[markerRange]
            let text = String(line[textRange])
            let breadcrumb = breadcrumbs[max(0, indent - 2)]
            tasks.append(GraphTask(
                id: "\(note.path):\(index)",
                path: note.path,
                noteTitle: note.title,
                lineNumber: index,
                text: text,
                checked: marker != " ",
                breadcrumb: breadcrumb,
                scheduledFor: scheduledDate(in: text)
            ))
        }
        return tasks
    }

    private static func bulletBreadcrumbs(_ line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty || trimmed.hasPrefix("#") || trimmed.hasPrefix("```") { return nil }
        if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") || trimmed.hasPrefix("+ ") {
            let body = trimmed.dropFirst(2).trimmingCharacters(in: .whitespaces)
            return body.isEmpty ? nil : body
        }
        return nil
    }

    public static func toggleMarker(line: String) -> String? {
        let nsLine = line as NSString
        guard let match = taskLineRegex.firstMatch(
            in: line,
            range: NSRange(location: 0, length: nsLine.length)
        ), let markerRange = Range(match.range(withName: "marker"), in: line) else {
            return nil
        }
        let marker = line[markerRange]
        let replacement: Character = marker == " " ? "x" : " "
        return line.replacingCharacters(in: markerRange, with: String(replacement))
    }

    @MainActor
    public static func toggle(task: GraphTask, store: GraphStore) throws {
        guard let note = store.note(path: task.path) else {
            throw GraphStoreError.noteNotFound(path: task.path)
        }
        var lines = note.source.components(separatedBy: "\n")
        guard task.lineNumber < lines.count,
              let toggled = toggleMarker(line: lines[task.lineNumber]) else {
            throw GraphStoreError.noteNotFound(path: task.path)
        }
        lines[task.lineNumber] = toggled
        try store.saveBody(path: task.path, body: lines.joined(separator: "\n"))
    }

    public static func scheduledDate(in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: #"\[\[(\d{4}-\d{2}-\d{2})\]\]"#) else { return nil }
        let ns = text as NSString
        guard let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)),
              match.numberOfRanges > 1,
              let range = Range(match.range(at: 1), in: text) else {
            return nil
        }
        let date = String(text[range])
        return GraphPaths.isCalendarDate(date) ? date : nil
    }

    @MainActor
    public static func schedule(task: GraphTask, date: String?, store: GraphStore) throws {
        guard let note = store.note(path: task.path) else {
            throw GraphStoreError.noteNotFound(path: task.path)
        }
        var lines = note.source.components(separatedBy: "\n")
        guard task.lineNumber < lines.count else {
            throw GraphStoreError.noteNotFound(path: task.path)
        }
        var line = lines[task.lineNumber]
        if let existing = task.scheduledFor {
            line = line.replacingOccurrences(of: "[[\(existing)]]", with: "").trimmingCharacters(in: .whitespaces)
        }
        if let date {
            line = "\(line) [[\(date)]]"
        }
        lines[task.lineNumber] = line
        try store.saveBody(path: task.path, body: lines.joined(separator: "\n"))
    }

    @MainActor
    public static func grouped(
        tasks: [GraphTask],
        today: Date,
        calendar: Calendar = .current
    ) -> [(GraphTask.Group, [GraphTask])] {
        let todayComponents = calendar.dateComponents([.year, .month, .day], from: today)
        func dayNumber(_ iso: String) -> Int? {
            let parts = iso.split(separator: "-").compactMap { Int($0) }
            guard parts.count == 3 else { return nil }
            return parts[0] * 10000 + parts[1] * 100 + parts[2]
        }
        let todayNumber = (todayComponents.year ?? 0) * 10000 + (todayComponents.month ?? 0) * 100 + (todayComponents.day ?? 0)

        var buckets: [GraphTask.Group: [GraphTask]] = [:]
        for task in tasks {
            let group: GraphTask.Group
            if task.checked {
                group = .completed
            } else if let scheduled = task.scheduledFor, let number = dayNumber(scheduled) {
                if number < todayNumber {
                    group = .overdue
                } else if number == todayNumber {
                    group = .current
                } else {
                    group = .upcoming
                }
            } else {
                group = .unscheduled
            }
            buckets[group, default: []].append(task)
        }
        return GraphTask.Group.allCases.compactMap { group in
            guard let items = buckets[group], !items.isEmpty else { return nil }
            return (group, items)
        }
    }
}
