import SwiftUI

extension Color {
    static let pipBg      = Color(red: 0.10, green: 0.12, blue: 0.17)
    static let pipSurface = Color(red: 0.13, green: 0.16, blue: 0.22)
    static let pipBorder  = Color(red: 0.30, green: 0.35, blue: 0.46)
    static let pipText    = Color(red: 0.92, green: 0.92, blue: 0.90)
    static let pipMuted   = Color(red: 0.62, green: 0.67, blue: 0.75)
    static let pipOrange  = Color(red: 0.91, green: 0.33, blue: 0.16)
    static let pipLime    = Color(red: 0.82, green: 0.95, blue: 0.10)
    static let pipRed     = Color(red: 0.92, green: 0.32, blue: 0.32)
}

struct RootView: View {
    var body: some View {
        HStack(spacing: 0) {
            InboxView()
                .frame(minWidth: 340, maxWidth: 400)
            Rectangle().fill(Color.pipBorder).frame(width: 1)
            ScheduleView()
                .frame(minWidth: 280, maxWidth: 380)
            Rectangle().fill(Color.pipBorder).frame(width: 1)
            AIPane()
                .frame(minWidth: 280, maxWidth: .infinity)
        }
        .frame(minWidth: 960, minHeight: 480)
    }
}

struct InboxView: View {
    @Environment(TodoStore.self) private var store
    @State private var editingID: UUID? = nil
    @State private var isPaneTargeted = false

    private var pending: [TaskItem] {
        store.tasks.filter { !$0.isCompleted && !$0.isLater && $0.scheduledDate == nil && !$0.aiDelegated }
    }
    private var done: [TaskItem] {
        store.tasks.filter { $0.isCompleted && !$0.isLater && $0.scheduledDate == nil && !$0.aiDelegated }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle().fill(Color.pipBorder).frame(height: 1)
            taskList
            Rectangle().fill(Color.pipBorder).frame(height: 1)
            footer
        }
        .background(isPaneTargeted ? Color.pipSurface.opacity(0.3) : Color.pipBg)
        .dropDestination(for: TaskItem.self) { items, _ in
            guard let task = items.first else { return false }
            store.moveToInbox(task)
            return true
        } isTargeted: { isPaneTargeted = $0 }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Rectangle()
                .fill(Color.pipOrange)
                .frame(width: 4, height: 16)
            Text("PIP")
                .font(.system(.caption, design: .monospaced, weight: .bold))
                .foregroundStyle(Color.pipOrange)
            Text("·")
                .foregroundStyle(Color.pipMuted)
                .font(.system(.caption, design: .monospaced))
            Text("\(pending.count) open")
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(Color.pipMuted)
            Spacer()
            if store.tasks.contains(where: { $0.isCompleted }) {
                Button(action: { store.archive() }) {
                    Text("ARCHIVE")
                        .font(.system(.caption, design: .monospaced, weight: .bold))
                        .foregroundStyle(Color.pipMuted)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .overlay(Rectangle().stroke(Color.pipBorder, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
            Button(action: addTask) {
                Text("+ NEW")
                    .font(.system(.caption, design: .monospaced, weight: .bold))
                    .foregroundStyle(Color.pipBg)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Color.pipOrange)
            }
            .buttonStyle(.plain)
            .keyboardShortcut("n", modifiers: .command)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color.pipSurface)
    }

    private var taskList: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                if !pending.isEmpty {
                    sectionLabel("[OPEN]")
                    ForEach(Array(pending.enumerated()), id: \.element.id) { i, task in
                        TaskRowView(
                            task: task,
                            index: i + 1,
                            isEditing: editingID == task.id,
                            onToggle: { store.toggleComplete(task) },
                            onCommit: { commitEdit(task: task, newTitle: $0) },
                            onBeginEdit: { editingID = task.id }
                        )
                        .id("p-\(task.id)")
                        Rectangle().fill(Color.pipBorder.opacity(0.4)).frame(height: 1)
                            .padding(.leading, 16)
                    }
                }

                if !done.isEmpty {
                    sectionLabel("[DONE]")
                    ForEach(Array(done.enumerated()), id: \.element.id) { i, task in
                        TaskRowView(
                            task: task,
                            index: i + 1,
                            isEditing: editingID == task.id,
                            onToggle: { store.toggleComplete(task) },
                            onCommit: { commitEdit(task: task, newTitle: $0) },
                            onBeginEdit: { editingID = task.id }
                        )
                        .id("d-\(task.id)")
                        Rectangle().fill(Color.pipBorder.opacity(0.4)).frame(height: 1)
                            .padding(.leading, 16)
                    }
                }
            }
        }
        .background(Color.pipBg)
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(text)
            .font(.system(.caption2, design: .monospaced, weight: .bold))
            .foregroundStyle(Color.pipMuted)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 6)
    }

    private var footer: some View {
        HStack {
            Text("⌘N NEW  ·  CLICK TO EDIT  ·  ↩ SAVE  ·  EMPTY TO DELETE")
                .font(.system(.caption2, design: .monospaced))
                .foregroundStyle(Color.pipMuted)
            Spacer()
            Text("\(store.tasks.count) TOTAL")
                .font(.system(.caption2, design: .monospaced))
                .foregroundStyle(Color.pipMuted)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color.pipSurface)
    }

    private func addTask() {
        let task = TaskItem()
        store.add(task)
        editingID = task.id
    }

    private func commitEdit(task: TaskItem, newTitle: String) {
        let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty,
           let index = store.tasks.firstIndex(where: { $0.id == task.id }) {
            store.delete(at: IndexSet([index]))
        } else {
            var updated = task
            updated.updateDisplayTitle(trimmed)
            store.update(updated)
        }
        if editingID == task.id { editingID = nil }
    }
}

private struct TaskRowView: View {
    let task: TaskItem
    let index: Int
    let isEditing: Bool
    let onToggle: () -> Void
    let onCommit: (String) -> Void
    let onBeginEdit: () -> Void

    @State private var editText: String = ""
    @FocusState private var textFocused: Bool
    @State private var hovered: Bool = false

    var body: some View {
        HStack(spacing: 10) {
            Text(String(format: "%02d", index))
                .font(.system(.body, design: .monospaced, weight: .bold))
                .foregroundStyle(task.isCompleted ? Color.pipMuted : Color.pipOrange)
                .frame(width: 26, alignment: .leading)

            if let p = task.priority, !task.isCompleted {
                Text(String(p))
                    .font(.system(.caption2, design: .monospaced, weight: .bold))
                    .foregroundStyle(Color.pipBg)
                    .frame(width: 16, height: 16)
                    .background(Color.pipOrange)
            } else {
                Color.clear.frame(width: 16, height: 16)
            }

            if isEditing {
                TextField("new task", text: $editText, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.system(.body, design: .monospaced))
                    .foregroundStyle(Color.pipText)
                    .focused($textFocused)
                    .onSubmit { onCommit(editText) }
                    .onChange(of: textFocused) { _, focused in
                        if !focused { onCommit(editText) }
                    }
            } else {
                Text(task.displayTitle.isEmpty ? "new task" : task.displayTitle)
                    .font(.system(.body, design: .monospaced))
                    .foregroundStyle(task.isCompleted ? Color.pipMuted : Color.pipText)
                    .strikethrough(task.isCompleted, color: Color.pipMuted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: onBeginEdit)
            }

            Button(action: onToggle) {
                Image(systemName: task.isCompleted ? "checkmark.square.fill" : "square")
                    .foregroundStyle(task.isCompleted ? Color.pipLime : Color.pipBorder)
                    .font(.system(size: 13))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .background(hovered && !isEditing ? Color.pipSurface : Color.clear)
        .onHover { hovered = $0 }
        .draggable(task) {
            Text(task.displayTitle.isEmpty ? "task" : task.displayTitle)
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(Color.pipText)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color.pipSurface)
                .overlay(Rectangle().stroke(Color.pipBorder, lineWidth: 1))
        }
        .onAppear {
            editText = task.displayTitle
            if isEditing { textFocused = true }
        }
        .onChange(of: isEditing) { _, editing in
            if editing { editText = task.displayTitle; textFocused = true }
        }
    }
}

#Preview {
    RootView()
        .environment(TodoStore())
}
