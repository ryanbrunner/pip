import SwiftUI

struct AIOutputView: View {
    let taskID: UUID
    @Environment(TodoStore.self) private var store

    private var task: TaskItem? {
        store.tasks.first { $0.id == taskID }
    }

    private var liveOutput: String {
        store.aiLiveOutput[taskID] ?? ""
    }

    private var status: AIStatus {
        store.aiStatuses[taskID] ?? .pending
    }

    private var displayText: String {
        if !liveOutput.isEmpty {
            return liveOutput
        }
        guard let t = task, let noteData = store.noteContent(for: t) else {
            return status == .running ? "Waiting for output..." : "No output available."
        }
        if let failure = noteData.failure {
            return "FAILURE:\n\(failure)"
        }
        if let result = noteData.result {
            return result
        }
        return "Waiting for output..."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Rectangle().fill(Color.pipBorder).frame(height: 1)
            outputArea
        }
        .background(Color.pipBg)
        .frame(minWidth: 600, minHeight: 400)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Rectangle().fill(Color.pipOrange).frame(width: 4, height: 16)
            Text(task?.displayTitle.isEmpty == false ? task!.displayTitle.uppercased() : "AI OUTPUT")
                .font(.system(.caption, design: .monospaced, weight: .bold))
                .foregroundStyle(Color.pipOrange)
                .lineLimit(1)
            Spacer()
            statusBadge
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color.pipSurface)
    }

    @ViewBuilder
    private var statusBadge: some View {
        let (label, color): (String, Color) = switch status {
        case .pending: ("PENDING", Color.pipMuted)
        case .running: ("RUNNING", Color.pipOrange)
        case .done:    ("DONE", Color.pipLime)
        case .failed:  ("FAILED", Color.pipRed)
        }
        Text(label)
            .font(.system(.caption2, design: .monospaced, weight: .bold))
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .overlay(Rectangle().stroke(color.opacity(0.4), lineWidth: 1))
    }

    private var outputArea: some View {
        ScrollViewReader { proxy in
            ScrollView {
                Text(displayText)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(Color.pipText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .textSelection(.enabled)

                Color.clear.frame(height: 1).id("bottom")
            }
            .onChange(of: liveOutput) { _, _ in
                proxy.scrollTo("bottom")
            }
        }
        .background(Color.pipBg)
    }
}
