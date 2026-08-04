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
        onOutput: ((String) -> Void)? = nil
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

            var args = ["claude", "-p", fullPrompt, "--output-format", "stream-json", "--verbose"]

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

            let queue = DispatchQueue(label: "com.pip.aistream")
            var lineBuffer = ""
            var finalResult: String? = nil
            var accumulatedOutput = ""

            func processLine(_ line: String) {
                guard !line.isEmpty,
                      let data = line.data(using: .utf8),
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let type = json["type"] as? String else { return }

                switch type {
                case "assistant":
                    guard let message = json["message"] as? [String: Any],
                          let content = message["content"] as? [[String: Any]] else { return }
                    var texts: [String] = []
                    for item in content {
                        guard let itemType = item["type"] as? String else { continue }
                        if itemType == "text", let text = item["text"] as? String {
                            texts.append(text)
                        } else if itemType == "tool_use", let name = item["name"] as? String {
                            if let input = item["input"] as? [String: Any],
                               let command = input["command"] as? String {
                                texts.append("[\(name): \(command.prefix(120))]")
                            } else {
                                texts.append("[\(name)]")
                            }
                        }
                    }
                    if !texts.isEmpty {
                        let chunk = texts.joined(separator: "\n")
                        accumulatedOutput += chunk + "\n"
                        onOutput?(chunk)
                    }
                case "result":
                    if let result = json["result"] as? String {
                        finalResult = result
                    }
                default:
                    break
                }
            }

            outPipe.fileHandleForReading.readabilityHandler = { handle in
                let data = handle.availableData
                guard !data.isEmpty, let chunk = String(data: data, encoding: .utf8) else { return }
                queue.async {
                    lineBuffer += chunk
                    while let nlRange = lineBuffer.range(of: "\n") {
                        let line = String(lineBuffer[..<nlRange.lowerBound])
                        lineBuffer = String(lineBuffer[nlRange.upperBound...])
                        processLine(line)
                    }
                }
            }

            process.terminationHandler = { proc in
                outPipe.fileHandleForReading.readabilityHandler = nil

                queue.sync {
                    // Drain any data that arrived after the last readabilityHandler call
                    let remaining = outPipe.fileHandleForReading.readDataToEndOfFile()
                    if !remaining.isEmpty, let str = String(data: remaining, encoding: .utf8) {
                        lineBuffer += str
                    }
                    // Process all remaining lines
                    while let nlRange = lineBuffer.range(of: "\n") {
                        let line = String(lineBuffer[..<nlRange.lowerBound])
                        lineBuffer = String(lineBuffer[nlRange.upperBound...])
                        processLine(line)
                    }
                    if !lineBuffer.isEmpty {
                        processLine(lineBuffer)
                        lineBuffer = ""
                    }
                }

                let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
                let stderrMsg = (String(data: errData, encoding: .utf8) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

                if proc.terminationStatus == 0, let result = finalResult {
                    continuation.resume(returning: result.trimmingCharacters(in: .whitespacesAndNewlines))
                } else {
                    let parts = [accumulatedOutput.trimmingCharacters(in: .whitespacesAndNewlines), stderrMsg]
                        .filter { !$0.isEmpty }
                    continuation.resume(throwing: AIError.failed(
                        parts.isEmpty ? "unknown error" : parts.joined(separator: "\n\nSTDERR:\n")
                    ))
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
