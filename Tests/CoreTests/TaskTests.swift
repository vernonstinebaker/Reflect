import Testing
import Foundation
@testable import Reflect

@Suite("TaskEngine")
@MainActor
struct TaskEngineTests {
    private func makeGraph() throws -> (GraphStore, URL) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("reflect-tasks-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return (try GraphStore(folder: dir), dir)
    }

    @Test("extraction parses checkbox markers and skips plain bullets")
    func extraction() throws {
        let (store, dir) = try makeGraph()
        let note = try store.createNote(title: "Work", body: """
        - [ ] open item
        - [x] done item
        - [X] also done
        - plain bullet
        Just a paragraph
        """)
        let tasks = TaskEngine.extract(from: note)
        #expect(tasks.count == 3)
        #expect(tasks[0].text == "open item")
        #expect(tasks[0].checked == false)
        #expect(tasks[1].checked == true)
        #expect(tasks[2].checked == true)
        #expect(tasks[0].path == note.path)
        let expectedLine = note.source.components(separatedBy: "\n").firstIndex { $0.contains("- [ ] open item") }
        #expect(tasks[0].lineNumber == expectedLine)
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("nested tasks carry a breadcrumb from their parent bullet")
    func breadcrumb() throws {
        let (store, dir) = try makeGraph()
        let note = try store.createNote(title: "Project", body: """
        - Launch plan
          - [ ] write spec
          - [ ] review spec
        - Admin
        """)
        let tasks = TaskEngine.extract(from: note)
        #expect(tasks.count == 2)
        #expect(tasks[0].breadcrumb == "Launch plan")
        #expect(tasks[1].breadcrumb == "Launch plan")
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("toggle rewrites the marker and preserves everything else")
    func toggleRoundtrip() {
        #expect(TaskEngine.toggleMarker(line: "- [ ] the task [[2026-06-12]]") == "- [x] the task [[2026-06-12]]")
        #expect(TaskEngine.toggleMarker(line: "- [x] done thing") == "- [ ] done thing")
        #expect(TaskEngine.toggleMarker(line: "- [X] done upper") == "- [ ] done upper")
        #expect(TaskEngine.toggleMarker(line: "- plain bullet") == nil)
        #expect(TaskEngine.toggleMarker(line: "no bullet") == nil)
    }

    @Test("toggle in the store flips checked state on disk")
    func toggleInStore() throws {
        let (store, dir) = try makeGraph()
        let note = try store.createNote(title: "Store", body: "- [ ] flip me")
        let task = try #require(TaskEngine.extract(from: note).first)
        try TaskEngine.toggle(task: task, store: store)

        let updated = try #require(store.note(path: note.path))
        let toggled = try #require(TaskEngine.extract(from: updated).first)
        #expect(toggled.checked == true)

        try TaskEngine.toggle(task: toggled, store: store)
        let revertedNote = try #require(store.note(path: note.path))
        let reverted = try #require(TaskEngine.extract(from: revertedNote).first)
        #expect(reverted.checked == false)
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("scheduled date parses daily links only")
    func scheduledDate() {
        #expect(TaskEngine.scheduledDate(in: "task [[2026-06-12]] later") == "2026-06-12")
        #expect(TaskEngine.scheduledDate(in: "no link") == nil)
        #expect(TaskEngine.scheduledDate(in: "not a date [[meeting notes]]") == nil)
        #expect(TaskEngine.scheduledDate(in: "impossible [[2026-02-31]]") == nil)
    }

    @Test("scheduling links and unlinks daily notes")
    func scheduling() throws {
        let (store, dir) = try makeGraph()
        let note = try store.createNote(title: "Sched", body: "- [ ] plan the thing")
        let task = try #require(TaskEngine.extract(from: note).first)

        try TaskEngine.schedule(task: task, date: "2026-06-12", store: store)
        let scheduledNote = try #require(store.note(path: note.path))
        let scheduled = try #require(TaskEngine.extract(from: scheduledNote).first)
        #expect(scheduled.scheduledFor == "2026-06-12")

        try TaskEngine.schedule(task: scheduled, date: "2026-07-01", store: store)
        let movedNote = try #require(store.note(path: note.path))
        let moved = try #require(TaskEngine.extract(from: movedNote).first)
        #expect(moved.scheduledFor == "2026-07-01")
        #expect(moved.text.contains("2026-06-12") == false)

        try TaskEngine.schedule(task: moved, date: nil, store: store)
        let clearedNote = try #require(store.note(path: note.path))
        let cleared = try #require(TaskEngine.extract(from: clearedNote).first)
        #expect(cleared.scheduledFor == nil)
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("grouping splits by schedule and completion")
    func grouping() throws {
        var day = DateComponents()
        day.year = 2026; day.month = 6; day.day = 12
        let today = Calendar.current.date(from: day)!
        let calendar = Calendar.current

        func task(_ text: String, checked: Bool = false) -> GraphTask {
            GraphTask(
                id: text, path: "notes/x.md", noteTitle: "x", lineNumber: 0,
                text: text, checked: checked, breadcrumb: nil,
                scheduledFor: TaskEngine.scheduledDate(in: text)
            )
        }

        let tasks: [GraphTask] = [
            task("overdue one [[2026-06-10]]"),
            task("current one [[2026-06-12]]"),
            task("upcoming one [[2026-06-20]]"),
            task("unscheduled one"),
            task("finished one", checked: true),
        ]
        let groups = TaskEngine.grouped(tasks: tasks, today: today, calendar: calendar)
        let names = groups.map(\.0)
        #expect(names == [.overdue, .current, .upcoming, .unscheduled, .completed])
        for (group, items) in groups {
            #expect(items.count == 1)
            #expect(!items[0].text.isEmpty)
            _ = group
        }
    }
}
