import Foundation

enum AIError: Error {
    case failed(String)
    case notFound
}

struct AIService {
    static func run(taskTitle: String, prompt: String, taskType: AITaskType, repoPath: String?) async throws -> String {
        let instructionsPart = prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? ""
            : "\nInstructions: \(prompt)"
        let fullPrompt = """
        You are completing a task from the user's task manager.

        Task: \(taskTitle)\(instructionsPart)

        Please complete this task and provide a thorough response.
        """

        return try await withCheckedThrowingContinuation { continuation in
            let process = Process()
            let home = FileManager.default.homeDirectoryForCurrentUser.path

            process.executableURL = URL(fileURLWithPath: "/usr/bin/env")

            var args = ["claude", "-p", fullPrompt]

            switch taskType {
            case .code:
                args += [
                    "--worktree",
                    "--dangerously-skip-permissions",
                    "--append-system-prompt",
                    "After completing all code changes, open a GitHub Pull Request using `gh pr create` with an appropriate title and body. Include the full PR URL in your final response.",
                ]
                if let repo = repoPath {
                    process.currentDirectoryURL = URL(fileURLWithPath: repo)
                }
            case .question:
                break
            case .doc:
                args += [
                    "--append-system-prompt",
                    "Your response must be a complete, well-formatted document. Unless a format is suppled, use Markdown. Begin directly with the document content — no conversational preamble or closing remarks.",
                ]
            }

            process.arguments = args

            var env = ProcessInfo.processInfo.environment
            let extraPaths = [
                "/usr/local/bin",
                "/opt/homebrew/bin",
                "\(home)/.local/bin",
                "\(home)/.npm-global/bin",
                "\(home)/.claude/local",
            ].joined(separator: ":")
            env["PATH"] = extraPaths + ":" + (env["PATH"] ?? "")
            process.environment = env

            let outPipe = Pipe()
            let errPipe = Pipe()
            process.standardOutput = outPipe
            process.standardError = errPipe

            let group = DispatchGroup()
            var outData = Data()
            var errData = Data()

            group.enter()
            DispatchQueue.global().async {
                outData = outPipe.fileHandleForReading.readDataToEndOfFile()
                group.leave()
            }

            group.enter()
            DispatchQueue.global().async {
                errData = errPipe.fileHandleForReading.readDataToEndOfFile()
                group.leave()
            }

            process.terminationHandler = { proc in
                group.wait()
                let output = String(data: outData, encoding: .utf8) ?? ""
                if proc.terminationStatus == 0 {
                    continuation.resume(returning: output.trimmingCharacters(in: .whitespacesAndNewlines))
                } else {
                    let stdoutMsg = output.trimmingCharacters(in: .whitespacesAndNewlines)
                    let stderrMsg = (String(data: errData, encoding: .utf8) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    let parts = [stdoutMsg, stderrMsg].filter { !$0.isEmpty }
                    let combined = parts.isEmpty ? "unknown error" : parts.joined(separator: "\n\nSTDERR:\n")
                    continuation.resume(throwing: AIError.failed(combined))
                }
            }

            do {
                try process.run()
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }
}
