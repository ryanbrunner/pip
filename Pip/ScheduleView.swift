import SwiftUI

struct ScheduleView: View {
    @Environment(TodoStore.self) private var store
    @State private var laterExpanded = true

    private var calendar: Calendar { .current }

    private var days: [Date] {
        (0..<7).map { i in
            calendar.date(byAdding: .day, value: i, to: calendar.startOfDay(for: Date()))!
        }
    }

    private func tasks(for day: Date) -> [TaskItem] {
        store.tasks.filter { task in
            guard let scheduled = task.scheduledDate else { return false }
            return calendar.isDate(scheduled, inSameDayAs: day)
        }
    }

    private var laterTasks: [TaskItem] {
        store.tasks.filter { $0.isLater }
    }

    var body: some View {
        VStack(spacing: 0) {
            paneHeader
            Rectangle().fill(Color.pipBorder).frame(height: 1)
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(days, id: \.self) { day in
                        DaySection(day: day, tasks: tasks(for: day)) { task in
                            store.schedule(task, to: day)
                        }
                    }
                    LaterSection(tasks: laterTasks, isExpanded: $laterExpanded) { task in
                        store.setLater(task)
                    }
                }
            }
            .background(Color.pipBg)
            Rectangle().fill(Color.pipBorder).frame(height: 1)
            scheduleFooter
        }
        .background(Color.pipBg)
    }

    private var paneHeader: some View {
        HStack(spacing: 10) {
            Rectangle().fill(Color.pipOrange).frame(width: 4, height: 16)
            Text("SCHEDULE")
                .font(.system(.caption, design: .monospaced, weight: .bold))
                .foregroundStyle(Color.pipOrange)
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color.pipSurface)
    }

    private var scheduleFooter: some View {
        HStack {
            Text("DRAG TASKS TO SCHEDULE")
                .font(.system(.caption2, design: .monospaced))
                .foregroundStyle(Color.pipMuted)
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color.pipSurface)
    }
}

private struct DaySection: View {
    let day: Date
    let tasks: [TaskItem]
    let onDrop: (TaskItem) -> Void

    @Environment(TodoStore.self) private var store
    @State private var isTargeted = false

    private var calendar: Calendar { .current }

    private var dayLabel: String {
        if calendar.isDateInToday(day) { return "TODAY" }
        if calendar.isDateInTomorrow(day) { return "TOMORROW" }
        let fmt = DateFormatter()
        fmt.dateFormat = "EEE MMM d"
        return fmt.string(from: day).uppercased()
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(dayLabel)
                    .font(.system(.caption2, design: .monospaced, weight: .bold))
                    .foregroundStyle(calendar.isDateInToday(day) ? Color.pipOrange : Color.pipMuted)
                Spacer()
                if !tasks.isEmpty {
                    Text("\(tasks.count)")
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundStyle(Color.pipMuted)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 6)

            if tasks.isEmpty {
                Text("nothing yet")
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(Color.pipMuted.opacity(0.5))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
            } else {
                ForEach(tasks) { task in
                    ScheduledTaskRow(task: task)
                    Rectangle().fill(Color.pipBorder.opacity(0.4)).frame(height: 1)
                        .padding(.leading, 16)
                }
            }
        }
        .background(isTargeted ? Color.pipSurface : Color.clear)
        .dropDestination(for: TaskItem.self) { items, _ in
            guard let task = items.first else { return false }
            onDrop(task)
            return true
        } isTargeted: { isTargeted = $0 }
    }
}

private struct LaterSection: View {
    let tasks: [TaskItem]
    @Binding var isExpanded: Bool
    let onDrop: (TaskItem) -> Void

    @Environment(TodoStore.self) private var store
    @State private var isTargeted = false

    var body: some View {
        VStack(spacing: 0) {
            Button(action: { isExpanded.toggle() }) {
                HStack {
                    Text("LATER")
                        .font(.system(.caption2, design: .monospaced, weight: .bold))
                        .foregroundStyle(Color.pipMuted)
                    Text("[\(tasks.count)]")
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundStyle(Color.pipMuted)
                    Spacer()
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9))
                        .foregroundStyle(Color.pipMuted)
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 6)
            }
            .buttonStyle(.plain)

            if isExpanded {
                if tasks.isEmpty {
                    Text("nothing here")
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(Color.pipMuted.opacity(0.5))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 8)
                } else {
                    ForEach(tasks) { task in
                        ScheduledTaskRow(task: task)
                        Rectangle().fill(Color.pipBorder.opacity(0.4)).frame(height: 1)
                            .padding(.leading, 16)
                    }
                }
            }
        }
        .background(isTargeted ? Color.pipSurface : Color.clear)
        .dropDestination(for: TaskItem.self) { items, _ in
            guard let task = items.first else { return false }
            onDrop(task)
            return true
        } isTargeted: { isTargeted = $0 }
    }
}

private struct ScheduledTaskRow: View {
    let task: TaskItem
    @Environment(TodoStore.self) private var store
    @State private var hovered = false

    var body: some View {
        HStack(spacing: 10) {
            Text(task.displayTitle.isEmpty ? "task" : task.displayTitle)
                .font(.system(.body, design: .monospaced))
                .foregroundStyle(task.isCompleted ? Color.pipMuted : Color.pipText)
                .strikethrough(task.isCompleted, color: Color.pipMuted)
                .frame(maxWidth: .infinity, alignment: .leading)

            Button(action: { store.toggleComplete(task) }) {
                Image(systemName: task.isCompleted ? "checkmark.square.fill" : "square")
                    .foregroundStyle(task.isCompleted ? Color.pipLime : Color.pipBorder)
                    .font(.system(size: 13))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .background(hovered ? Color.pipSurface : Color.clear)
        .onHover { hovered = $0 }
        .draggable(task) { dragPreview(task.displayTitle) }
    }
}

private func dragPreview(_ title: String) -> some View {
    Text(title.isEmpty ? "task" : title)
        .font(.system(.caption, design: .monospaced))
        .foregroundStyle(Color.pipText)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color.pipSurface)
        .overlay(Rectangle().stroke(Color.pipBorder, lineWidth: 1))
}
