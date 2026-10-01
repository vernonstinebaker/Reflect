import SwiftUI
import Reflect

struct TasksView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        let tasks = appState.openTasks
        let groups = TaskEngine.grouped(tasks: tasks, today: Date())
        VStack(spacing: 0) {
            HStack {
                Text("Tasks")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(Theme.text)
                Spacer()
                Text("\(tasks.count { !$0.checked }) open")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textMuted)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
            Divider()

            if groups.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "checklist")
                        .font(.system(size: 36))
                        .foregroundStyle(Theme.textMuted)
                    Text("No tasks yet")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Theme.textSecondary)
                    Text("Tasks are checkboxes (- [ ]) inside any note.")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textMuted)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(groups, id: \.0) { group, items in
                            sectionHeader(group, count: items.count)
                            ForEach(items) { task in
                                taskRow(task)
                            }
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 12)
                }
            }
        }
        .background(Theme.surface)
    }

    private func sectionHeader(_ group: GraphTask.Group, count: Int) -> some View {
        HStack(spacing: 6) {
            Text(groupLabel(group).uppercased())
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.04)
                .foregroundStyle(headerColor(group))
            Text("\(count)")
                .font(.system(size: 10))
                .foregroundStyle(Theme.textMuted)
        }
        .padding(.top, 14)
        .padding(.bottom, 6)
    }

    private func taskRow(_ task: GraphTask) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Button {
                appState.toggleTask(task)
            } label: {
                Image(systemName: task.checked ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 14))
                    .foregroundStyle(task.checked ? Theme.accent : Theme.textMuted)
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 2) {
                Text(task.displayText)
                    .font(.system(size: 13))
                    .foregroundStyle(task.checked ? Theme.textMuted : Theme.text)
                    .strikethrough(task.checked)
                HStack(spacing: 8) {
                    if let scheduled = task.scheduledFor {
                        Text(scheduled)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(Theme.accentSoftText)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Theme.accentSoft))
                    }
                    Text(task.noteTitle)
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.textMuted)
                }
            }

            Spacer()

            Menu {
                Button("Schedule for today") {
                    appState.scheduleTask(task, date: Self.isoDate(Date()))
                }
                Button("Schedule for tomorrow") {
                    if let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Date()) {
                        appState.scheduleTask(task, date: Self.isoDate(tomorrow))
                    }
                }
                if task.scheduledFor != nil {
                    Button("Clear schedule") {
                        appState.scheduleTask(task, date: nil)
                    }
                }
            } label: {
                Image(systemName: "calendar.badge.plus")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textMuted)
            }
            .menuStyle(.borderlessButton)
            .frame(width: 20)
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .onTapGesture {
            appState.selectedPath = task.path
            appState.viewMode = .notes
        }
    }

    private func groupLabel(_ group: GraphTask.Group) -> String {
        switch group {
        case .overdue: return "Overdue"
        case .current: return "Current"
        case .upcoming: return "Upcoming"
        case .unscheduled: return "Other"
        case .completed: return "Completed"
        }
    }

    private func headerColor(_ group: GraphTask.Group) -> Color {
        group == .overdue ? Theme.indigo600 : Theme.textMuted
    }

    private static func isoDate(_ date: Date) -> String {
        let components = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", components.year ?? 1970, components.month ?? 1, components.day ?? 1)
    }
}
