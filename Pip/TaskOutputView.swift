import SwiftUI

struct TaskOutputView: View {
    let taskID: UUID
    @Environment(TodoStore.self) private var store

    private var output: String {
        if let live = store.aiOutputs[taskID], !live.isEmpty {
            return live
        }
        if let note = store.tasks.first(where: { $0.id == taskID }).flatMap({ store.noteContent(for: $0) }) {
            if let failure = note.failure { return failure }
            if let result = note.result { return result }
        }
        return ""
    }

    private var status: AIStatus {
        store.aiStatuses[taskID] ?? .pending
    }

    private var taskTitle: String {
        store.tasks.first(where: { $0.id == taskID })?.displayTitle ?? "AI Task"
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle().fill(Color.pipBorder).frame(height: 1)
            outputArea
        }
        .background(Color.pipBg)
        .navigationTitle(taskTitle)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Rectangle().fill(Color.pipOrange).frame(width: 4, height: 16)
            VStack(alignment: .leading, spacing: 2) {
                Text(taskTitle)
                    .font(.system(.caption, design: .monospaced, weight: .bold))
                    .foregroundStyle(Color.pipText)
                    .lineLimit(1)
                Text("AI OUTPUT")
                    .font(.system(.caption2, design: .monospaced))
                    .foregroundStyle(Color.pipMuted)
            }
            Spacer()
            statusBadge
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color.pipSurface)
    }

    private var outputArea: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if output.isEmpty {
                        Text(status == .running ? "Waiting for output…" : "No output available.")
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(Color.pipMuted)
                            .padding(16)
                    } else {
                        Text(output)
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(Color.pipText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                            .padding(16)
                    }
                    Color.clear.frame(height: 1).id("bottom")
                }
            }
            .background(Color.pipBg)
            .onChange(of: output) { _, _ in
                proxy.scrollTo("bottom", anchor: .bottom)
            }
        }
    }

    @ViewBuilder
    private var statusBadge: some View {
        switch status {
        case .running:
            OutputRunningBadge()
        case .done:
            Text("DONE")
                .font(.system(.caption2, design: .monospaced, weight: .bold))
                .foregroundStyle(Color.pipLime)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .overlay(Rectangle().stroke(Color.pipLime.opacity(0.4), lineWidth: 1))
        case .failed:
            Text("FAILED")
                .font(.system(.caption2, design: .monospaced, weight: .bold))
                .foregroundStyle(Color(red: 0.8, green: 0.2, blue: 0.2))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .overlay(Rectangle().stroke(Color(red: 0.8, green: 0.2, blue: 0.2).opacity(0.4), lineWidth: 1))
        case .pending:
            Text("PENDING")
                .font(.system(.caption2, design: .monospaced, weight: .bold))
                .foregroundStyle(Color.pipMuted)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .overlay(Rectangle().stroke(Color.pipMuted.opacity(0.4), lineWidth: 1))
        }
    }
}

private struct OutputRunningBadge: View {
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
    }
}
