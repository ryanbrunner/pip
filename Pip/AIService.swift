import Foundation

enum AIError: Error {
    case failed(String)
    case notFound
}

struct AIService {
    static func run(
        taskTitle: String,
        prompt: String,
        taskType: AITaskType,
        repoPath: String?,
        onOutput: @escaping (String) -> Void = { _ in }
    ) async throws -> String {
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

            var args = ["claude", "--output-format", "stream-json", "--verbose", "-p", fullPrompt]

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

            var lineBuffer = ""
            var finalResult = ""
            var isErrorResult = false
            let stateLock = NSLock()
            let outGroup = DispatchGroup()
            let errGroup = DispatchGroup()
            var errData = Data()

            errGroup.enter()
            DispatchQueue.global().async {
                errData = errPipe.fileHandleForReading.readDataToEndOfFile()
                errGroup.leave()
            }

            outGroup.enter()
            outPipe.fileHandleForReading.readabilityHandler = { handle in
                let chunk = handle.availableData
                if chunk.isEmpty {
                    handle.readabilityHandler = nil
                    outGroup.leave()
                    return
                }
                guard let text = String(data: chunk, encoding: .utf8) else { return }

                stateLock.lock()
                lineBuffer += text
                let components = lineBuffer.components(separatedBy: "\n")
                lineBuffer = components.last ?? ""
                let completeLines = components.dropLast()
                stateLock.unlock()

                for line in completeLines {
                    guard !line.isEmpty,
                          let data = line.data(using: .utf8),
                          let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
                    else { continue }

                    let eventType = json["type"] as? String ?? ""

                    if eventType == "assistant" {
                        let message = json["message"] as? [String: Any]
                        let content = message?["content"] as? [[String: Any]] ?? []
                        for block in content {
                            let blockType = block["type"] as? String ?? ""
                            if blockType == "text", let blockText = block["text"] as? String, !blockText.isEmpty {
                                onOutput(blockText)
                            } else if blockType == "tool_use", let toolName = block["name"] as? String {
                                onOutput("\n[\(toolName.uppercased())]\n")
                            }
                        }
                    } else if eventType == "result" {
                        stateLock.lock()
                        finalResult = (json["result"] as? String) ?? ""
                        isErrorResult = (json["is_error"] as? Bool) ?? false
                        stateLock.unlock()
                    }
                }
            }

            process.terminationHandler = { proc in
                outGroup.wait()
                errGroup.wait()

                stateLock.lock()
                let result = finalResult.trimmingCharacters(in: .whitespacesAndNewlines)
                let isError = isErrorResult
                stateLock.unlock()

                if proc.terminationStatus == 0 && !isError {
                    continuation.resume(returning: result)
                } else {
                    let stderrMsg = (String(data: errData, encoding: .utf8) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    let parts = [result, stderrMsg].filter { !$0.isEmpty }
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
