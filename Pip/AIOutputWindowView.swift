import SwiftUI

struct AIOutputWindowView: View {
    let taskID: UUID
    @Environment(TodoStore.self) private var store

    private var task: TaskItem? {
        store.tasks.first { $0.id == taskID }
    }

    private var output: String {
        store.aiOutputs[taskID] ?? ""
    }

    private var status: AIStatus {
        store.aiStatuses[taskID] ?? .pending
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle().fill(Color.pipBorder).frame(height: 1)
            outputArea
        }
        .background(Color.pipBg)
        .frame(minWidth: 600, minHeight: 400)
        .navigationTitle(task?.displayTitle ?? "AI Output")
    }

    private var header: some View {
        HStack(spacing: 10) {
            Rectangle().fill(Color.pipOrange).frame(width: 4, height: 16)
            Text(task?.displayTitle ?? "AI Task")
                .font(.system(.caption, design: .monospaced, weight: .bold))
                .foregroundStyle(Color.pipText)
                .lineLimit(1)
            Spacer()
            statusIndicator
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color.pipSurface)
    }

    @ViewBuilder
    private var statusIndicator: some View {
        switch status {
        case .running:
            RunningIndicator()
        case .done:
            Text("DONE")
                .font(.system(.caption2, design: .monospaced, weight: .bold))
                .foregroundStyle(Color.pipLime)
        case .failed:
            Text("FAILED")
                .font(.system(.caption2, design: .monospaced, weight: .bold))
                .foregroundStyle(Color(red: 0.8, green: 0.2, blue: 0.2))
        case .pending:
            Text("PENDING")
                .font(.system(.caption2, design: .monospaced, weight: .bold))
                .foregroundStyle(Color.pipMuted)
        }
    }

    private var outputArea: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if output.isEmpty {
                        Text(status == .running ? "Waiting for output..." : "No output available.")
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(Color.pipMuted)
                            .padding(16)
                    } else {
                        Text(output)
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(Color.pipText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(16)
                            .textSelection(.enabled)
                    }
                    Color.clear.frame(height: 1).id("bottom")
                }
            }
            .onChange(of: output) {
                proxy.scrollTo("bottom")
            }
        }
    }
}

private struct RunningIndicator: View {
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
