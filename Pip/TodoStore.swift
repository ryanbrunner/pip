import Foundation
import Observation

enum AIStatus {
    case pending, running, done, failed
}

@Observable
class TodoStore {
    var tasks: [TaskItem] = []
    var aiStatuses: [UUID: AIStatus] = [:]
    var aiLiveOutput: [UUID: String] = [:]

    private let fileURL: URL = FileManager.default
        .homeDirectoryForCurrentUser
        .appendingPathComponent("todo.txt")

    private let archiveURL: URL = FileManager.default
        .homeDirectoryForCurrentUser
        .appendingPathComponent("done.txt")

    let notesDir: URL = FileManager.default
        .homeDirectoryForCurrentUser
        .appendingPathComponent("notes")

    init() {
        try? FileManager.default.createDirectory(at: notesDir, withIntermediateDirectories: true)
        load()
        loadAIStatuses()
    }

    func add(_ task: TaskItem) {
        tasks.append(task)
        save()
    }

    func update(_ task: TaskItem) {
        guard let index = tasks.firstIndex(where: { $0.id == task.id }) else { return }
        tasks[index] = task
        save()
    }

    func delete(at offsets: IndexSet) {
        tasks.remove(atOffsets: offsets)
        save()
    }

    func toggleComplete(_ task: TaskItem) {
        guard let index = tasks.firstIndex(where: { $0.id == task.id }) else { return }
        var updated = tasks[index]
        updated.isCompleted.toggle()
        updated.completedAt = updated.isCompleted ? Date() : nil
        tasks[index] = updated
        save()
    }

    func archive() {
        let completed = tasks.filter { $0.isCompleted }
        guard !completed.isEmpty else { return }
        let lines = completed.map { $0.toTodoLine() }.joined(separator: "\n")
        let existing = (try? String(contentsOf: archiveURL, encoding: .utf8)) ?? ""
        let updated = existing.isEmpty ? lines : existing + "\n" + lines
        try? updated.write(to: archiveURL, atomically: true, encoding: .utf8)
        tasks.removeAll { $0.isCompleted }
        save()
    }

    // MARK: - Pane assignment

    func schedule(_ task: TaskItem, to date: Date) {
        guard let index = tasks.firstIndex(where: { $0.id == task.id }) else { return }
        var updated = tasks[index]
        updated.setScheduled(date)
        tasks[index] = updated
        aiStatuses.removeValue(forKey: task.id)
        save()
    }

    func setLater(_ task: TaskItem) {
        guard let index = tasks.firstIndex(where: { $0.id == task.id }) else { return }
        var updated = tasks[index]
        updated.setLater()
        tasks[index] = updated
        aiStatuses.removeValue(forKey: task.id)
        save()
    }

    func moveToInbox(_ task: TaskItem) {
        guard let index = tasks.firstIndex(where: { $0.id == task.id }) else { return }
        var updated = tasks[index]
        updated.clearToInbox()
        tasks[index] = updated
        aiStatuses.removeValue(forKey: task.id)
        save()
    }

    func delegate(_ task: TaskItem, prompt: String, taskType: AITaskType, repoPath: String?) {
        guard let index = tasks.firstIndex(where: { $0.id == task.id }) else { return }
        let noteID = String(task.id.uuidString.replacingOccurrences(of: "-", with: "").prefix(8)).lowercased()
        let noteContent = "PROMPT\n\(prompt)\n"
        let noteURL = notesDir.appendingPathComponent("\(noteID).txt")
        try? noteContent.write(to: noteURL, atomically: true, encoding: .utf8)
        var updated = tasks[index]
        updated.setAIDelegated(noteID: noteID, taskType: taskType, repoPath: repoPath)
        tasks[index] = updated
        aiStatuses[task.id] = .pending
        save()
    }

    func runAI(_ task: TaskItem) async {
        guard let index = tasks.firstIndex(where: { $0.id == task.id }),
              let noteID = tasks[index].noteID else { return }

        let noteURL = notesDir.appendingPathComponent("\(noteID).txt")
        guard let content = try? String(contentsOf: noteURL, encoding: .utf8) else { return }

        let prompt = content
            .components(separatedBy: "\n\nRESULT\n").first?
            .replacingOccurrences(of: "PROMPT\n", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        let taskTitle = tasks[index].displayTitle
        let taskType = tasks[index].aiTaskType ?? .question
        let repoPath = tasks[index].aiRepo
        aiStatuses[task.id] = .running
        aiLiveOutput[task.id] = ""

        let taskID = task.id
        let store = self
        let runResult = await Task.detached(priority: .userInitiated) {
            await Result {
                try await AIService.run(
                    taskTitle: taskTitle,
                    prompt: prompt,
                    taskType: taskType,
                    repoPath: repoPath,
                    onOutput: { chunk in
                        DispatchQueue.main.async {
                            store.aiLiveOutput[taskID, default: ""] += chunk
                        }
                    }
                )
            }
        }.value

        switch runResult {
        case .success(let result):
            var finalResult = result

            if taskType == .doc {
                let docDir = FileManager.default.homeDirectoryForCurrentUser
                    .appendingPathComponent("Documents/Pip")
                try? FileManager.default.createDirectory(at: docDir, withIntermediateDirectories: true)
                let docURL = docDir.appendingPathComponent("\(noteID).md")
                try? result.write(to: docURL, atomically: true, encoding: .utf8)
                finalResult = docURL.path
            }

            let updatedNote = content.trimmingCharacters(in: .whitespacesAndNewlines) + "\n\nRESULT\n\(finalResult)"
            try? updatedNote.write(to: noteURL, atomically: true, encoding: .utf8)
            aiStatuses[task.id] = .done

        case .failure(let error):
            let errorMsg: String
            if case AIError.failed(let msg) = error {
                errorMsg = msg
            } else {
                errorMsg = error.localizedDescription
            }
            let updatedNote = content.trimmingCharacters(in: .whitespacesAndNewlines) + "\n\nFAILURE\n\(errorMsg)"
            try? updatedNote.write(to: noteURL, atomically: true, encoding: .utf8)
            aiStatuses[task.id] = .failed
        }
    }

    // MARK: - Note content

    func noteContent(for task: TaskItem) -> (prompt: String, result: String?, failure: String?)? {
        guard let noteID = task.noteID else { return nil }
        let noteURL = notesDir.appendingPathComponent("\(noteID).txt")
        guard let content = try? String(contentsOf: noteURL, encoding: .utf8) else { return nil }

        if let failureRange = content.range(of: "\n\nFAILURE\n") {
            let prompt = String(content[..<failureRange.lowerBound])
                .replacingOccurrences(of: "PROMPT\n", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let failure = String(content[failureRange.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
            return (prompt: prompt, result: nil, failure: failure)
        }

        let parts = content.components(separatedBy: "\n\nRESULT\n")
        let prompt = parts[0].replacingOccurrences(of: "PROMPT\n", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        let result = parts.count > 1 ? parts[1].trimmingCharacters(in: .whitespacesAndNewlines) : nil
        return (prompt: prompt, result: result, failure: nil)
    }

    // MARK: - Persistence

    private func load() {
        guard let content = try? String(contentsOf: fileURL, encoding: .utf8) else { return }
        tasks = content
            .components(separatedBy: .newlines)
            .compactMap { TaskItem.from(line: $0) }
    }

    private func save() {
        let content = tasks.map { $0.toTodoLine() }.joined(separator: "\n")
        try? content.write(to: fileURL, atomically: true, encoding: .utf8)
    }

    private func loadAIStatuses() {
        for task in tasks where task.aiDelegated {
            if let note = noteContent(for: task) {
                if note.failure != nil {
                    aiStatuses[task.id] = .failed
                } else if note.result != nil {
                    aiStatuses[task.id] = .done
                } else {
                    aiStatuses[task.id] = .pending
                }
            } else {
                aiStatuses[task.id] = .pending
            }
        }
    }
}
