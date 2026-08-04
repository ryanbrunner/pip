import SwiftUI
import AppKit

struct AIPane: View {
    @Environment(TodoStore.self) private var store
    @State private var pendingDropTask: TaskItem? = nil
    @State private var promptText: String = ""
    @State private var isPaneTargeted = false

    private var aiTasks: [TaskItem] {
        store.tasks.filter { $0.aiDelegated }
    }

    var body: some View {
        VStack(spacing: 0) {
            paneHeader
            Rectangle().fill(Color.pipBorder).frame(height: 1)
            taskList
            Rectangle().fill(Color.pipBorder).frame(height: 1)
            paneFooter
        }
        .background(isPaneTargeted ? Color.pipSurface.opacity(0.5) : Color.pipBg)
        .dropDestination(for: TaskItem.self) { items, _ in
            guard let task = items.first, !task.aiDelegated else { return false }
            pendingDropTask = task
            return true
        } isTargeted: { isPaneTargeted = $0 }
        .sheet(item: $pendingDropTask) { task in
            PromptSheet(taskTitle: task.displayTitle, prompt: $promptText) { prompt, taskType, repoPath in
                store.delegate(task, prompt: prompt, taskType: taskType, repoPath: repoPath)
                Task { await store.runAI(task) }
                pendingDropTask = nil
                promptText = ""
            } onCancel: {
                pendingDropTask = nil
                promptText = ""
            }
        }
    }

    private var paneHeader: some View {
        HStack(spacing: 10) {
            Rectangle().fill(Color.pipOrange).frame(width: 4, height: 16)
            Text("DELEGATE TO AI")
                .font(.system(.caption, design: .monospaced, weight: .bold))
                .foregroundStyle(Color.pipOrange)
            Spacer()
            Text("\(aiTasks.count) tasks")
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(Color.pipMuted)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color.pipSurface)
    }

    private var taskList: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                if aiTasks.isEmpty {
                    VStack(spacing: 8) {
                        Text("DROP TASKS HERE")
                            .font(.system(.caption, design: .monospaced, weight: .bold))
                            .foregroundStyle(Color.pipMuted.opacity(0.5))
                        Text("Claude will complete them for you")
                            .font(.system(.caption2, design: .monospaced))
                            .foregroundStyle(Color.pipMuted.opacity(0.4))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 40)
                } else {
                    ForEach(aiTasks) { task in
                        AITaskRow(task: task)
                        Rectangle().fill(Color.pipBorder.opacity(0.4)).frame(height: 1)
                            .padding(.leading, 16)
                    }
                }
            }
        }
        .background(Color.pipBg)
    }

    private var paneFooter: some View {
        HStack {
            Text("DRAG TASKS TO DELEGATE")
                .font(.system(.caption2, design: .monospaced))
                .foregroundStyle(Color.pipMuted)
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color.pipSurface)
    }
}

private struct AITaskRow: View {
    let task: TaskItem
    @Environment(TodoStore.self) private var store
    @Environment(\.openWindow) private var openWindow
    @State private var hovered = false
    @State private var resultExpanded = false

    private var status: AIStatus {
        store.aiStatuses[task.id] ?? .pending
    }

    private var noteData: (prompt: String, result: String?, failure: String?)? {
        store.noteContent(for: task)
    }

    private var taskType: AITaskType {
        task.aiTaskType ?? .question
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(task.displayTitle.isEmpty ? "task" : task.displayTitle)
                            .font(.system(.body, design: .monospaced))
                            .foregroundStyle(task.isCompleted ? Color.pipMuted : Color.pipText)
                            .strikethrough(task.isCompleted, color: Color.pipMuted)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        typeBadge
                    }

                    if let prompt = noteData?.prompt {
                        Text(prompt)
                            .font(.system(.caption2, design: .monospaced))
                            .foregroundStyle(Color.pipMuted)
                            .lineLimit(1)
                    }
                }

                statusBadge

                if status == .pending && !task.isCompleted {
                    Button(action: {
                        Task { await store.runAI(task) }
                    }) {
                        Text("RUN")
                            .font(.system(.caption2, design: .monospaced, weight: .bold))
                            .foregroundStyle(Color.pipBg)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.pipOrange)
                    }
                    .buttonStyle(.plain)
                }

                if status == .done && !task.isCompleted {
                    if taskType == .doc, let docPath = noteData?.result, !docPath.isEmpty {
                        Button(action: { NSWorkspace.shared.open(URL(fileURLWithPath: docPath)) }) {
                            Text("OPEN")
                                .font(.system(.caption2, design: .monospaced, weight: .bold))
                                .foregroundStyle(Color.pipLime)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .overlay(Rectangle().stroke(Color.pipLime.opacity(0.5), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    } else if let result = noteData?.result, !result.isEmpty {
                        Button(action: { resultExpanded.toggle() }) {
                            Image(systemName: resultExpanded ? "chevron.up" : "chevron.down")
                                .font(.system(size: 13))
                                .foregroundStyle(Color.pipMuted)
                                .frame(width: 28, height: 28)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }

                Button(action: { store.toggleComplete(task) }) {
                    Image(systemName: task.isCompleted ? "checkmark.square.fill" : "square")
                        .foregroundStyle(task.isCompleted ? Color.pipLime : Color.pipBorder)
                        .font(.system(size: 13))
                }
                .buttonStyle(.plain)
                if status == .failed, let failure = noteData?.failure, !failure.isEmpty {
                    Button(action: { resultExpanded.toggle() }) {
                        Image(systemName: resultExpanded ? "chevron.up" : "chevron.down")
                            .font(.system(size: 13))
                            .foregroundStyle(Color.pipRed)
                            .frame(width: 28, height: 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }

                Button(action: { store.moveToInbox(task) }) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10))
                        .foregroundStyle(Color.pipMuted)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 9)

            if resultExpanded, let result = noteData?.result, !result.isEmpty {
                ScrollView {
                    Text(result)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(Color.pipText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                }
                .frame(maxHeight: 200)
                .background(Color.pipSurface)
                .overlay(Rectangle().stroke(Color.pipBorder, lineWidth: 1))
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
            }

            if resultExpanded, let failure = noteData?.failure, !failure.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("FAILURE OUTPUT")
                        .font(.system(.caption2, design: .monospaced, weight: .bold))
                        .foregroundStyle(Color.pipRed)
                        .padding(.horizontal, 12)
                        .padding(.top, 8)

                    ScrollView {
                        Text(failure)
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(Color.pipText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                    }
                    .frame(maxHeight: 200)
                }
                .background(Color.pipSurface)
                .overlay(Rectangle().stroke(Color.pipRed.opacity(0.4), lineWidth: 1))
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
            }
        }
        .background(hovered ? Color.pipSurface : Color.clear)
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
    }

    private var typeBadge: some View {
        Text(taskType.rawValue.uppercased())
            .font(.system(.caption2, design: .monospaced, weight: .bold))
            .foregroundStyle(Color.pipMuted)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .overlay(Rectangle().stroke(Color.pipBorder, lineWidth: 1))
    }

    @ViewBuilder
    private var statusBadge: some View {
        switch status {
        case .running:
            RunningBadge {
                openWindow(id: "task-output", value: task.id)
            }
        default:
            let (label, color): (String, Color) = switch status {
            case .pending: ("PENDING", Color.pipMuted)
            case .done:    ("DONE", Color.pipLime)
            case .failed:  ("FAILED", Color.pipRed)
            default: ("", .clear)
            }
            Text(label)
                .font(.system(.caption2, design: .monospaced, weight: .bold))
                .foregroundStyle(color)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .overlay(Rectangle().stroke(color.opacity(0.4), lineWidth: 1))
        }
    }
}

private struct RunningBadge: View {
    let onDoubleTap: () -> Void
    @State private var pulsing = false

    var body: some View {
        Text("RUNNING")
            .font(.system(.caption2, design: .monospaced, weight: .bold))
            .foregroundStyle(Color.pipOrange)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Color.pipOrange.opacity(pulsing ? 0.18 : 0.0))
            .overlay(Rectangle().stroke(Color.pipOrange.opacity(pulsing ? 1.0 : 0.25), lineWidth: 1))
            .onAppear {
                withAnimation(.easeInOut(duration: 0.75).repeatForever(autoreverses: true)) {
                    pulsing = true
                }
            }
            .onTapGesture(count: 2) {
                onDoubleTap()
            }
            .help("Double-click to view live output")
    }
}

private struct PromptSheet: View {
    let taskTitle: String
    @Binding var prompt: String
    let onConfirm: (String, AITaskType, String?) -> Void
    let onCancel: () -> Void

    @State private var selectedType: AITaskType = .question
    @State private var repoPath: String = ""
    @FocusState private var promptFocused: Bool

    private var canDelegate: Bool {
        selectedType != .code || !repoPath.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("DELEGATE TO AI")
                .font(.system(.caption, design: .monospaced, weight: .bold))
                .foregroundStyle(Color.pipOrange)

            VStack(alignment: .leading, spacing: 4) {
                Text("TASK")
                    .font(.system(.caption2, design: .monospaced, weight: .bold))
                    .foregroundStyle(Color.pipMuted)
                Text(taskTitle)
                    .font(.system(.body, design: .monospaced))
                    .foregroundStyle(Color.pipText)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("TYPE")
                    .font(.system(.caption2, design: .monospaced, weight: .bold))
                    .foregroundStyle(Color.pipMuted)
                HStack(spacing: 0) {
                    ForEach(AITaskType.allCases, id: \.self) { type in
                        Button(action: { selectedType = type }) {
                            Text(type.displayName.uppercased())
                                .font(.system(.caption2, design: .monospaced, weight: .bold))
                                .foregroundStyle(selectedType == type ? Color.pipBg : Color.pipMuted)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 5)
                                .background(selectedType == type ? Color.pipOrange : Color.clear)
                        }
                        .buttonStyle(.plain)
                        if type != AITaskType.allCases.last {
                            Rectangle().fill(Color.pipBorder).frame(width: 1)
                        }
                    }
                }
                .overlay(Rectangle().stroke(Color.pipBorder, lineWidth: 1))
            }

            if selectedType == .code {
                VStack(alignment: .leading, spacing: 4) {
                    Text("REPOSITORY")
                        .font(.system(.caption2, design: .monospaced, weight: .bold))
                        .foregroundStyle(Color.pipMuted)
                    HStack(spacing: 8) {
                        TextField("/path/to/repo", text: $repoPath)
                            .textFieldStyle(.plain)
                            .font(.system(.body, design: .monospaced))
                            .foregroundStyle(Color.pipText)
                            .padding(6)
                            .background(Color.pipBg)
                            .overlay(Rectangle().stroke(Color.pipBorder, lineWidth: 1))

                        Button(action: browseForRepo) {
                            Text("BROWSE")
                                .font(.system(.caption2, design: .monospaced, weight: .bold))
                                .foregroundStyle(Color.pipMuted)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .overlay(Rectangle().stroke(Color.pipBorder, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("INSTRUCTIONS FOR CLAUDE")
                    .font(.system(.caption2, design: .monospaced, weight: .bold))
                    .foregroundStyle(Color.pipMuted)
                TextEditor(text: $prompt)
                    .font(.system(.body, design: .monospaced))
                    .foregroundStyle(Color.pipText)
                    .scrollContentBackground(.hidden)
                    .background(Color.pipBg)
                    .frame(height: 100)
                    .focused($promptFocused)
                    .overlay(Rectangle().stroke(Color.pipBorder, lineWidth: 1))
            }

            HStack {
                Spacer()
                Button("Cancel", action: onCancel)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(Color.pipMuted)
                    .buttonStyle(.plain)
                    .padding(.trailing, 12)

                Button(action: {
                    let repo = selectedType == .code ? repoPath.trimmingCharacters(in: .whitespaces) : nil
                    onConfirm(prompt, selectedType, repo?.isEmpty == true ? nil : repo)
                }) {
                    Text("DELEGATE")
                        .font(.system(.caption, design: .monospaced, weight: .bold))
                        .foregroundStyle(Color.pipBg)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(canDelegate ? Color.pipOrange : Color.pipMuted)
                }
                .buttonStyle(.plain)
                .disabled(!canDelegate)
            }
        }
        .padding(24)
        .background(Color.pipSurface)
        .frame(width: 440)
        .onAppear { promptFocused = true }
    }

    private func browseForRepo() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Select Repository"
        if panel.runModal() == .OK, let url = panel.url {
            repoPath = url.path
        }
    }
}
