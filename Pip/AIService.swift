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
        let fullPrompt = """
        You are completing a task from the user's task manager.

        Task: \(taskTitle)
        Instructions: \(prompt)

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
                    "Your response must be a complete, well-formatted Markdown document. Begin directly with the document content — no conversational preamble or closing remarks.",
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
            var lineBuffer = ""

            func extractDisplayText(from line: String) -> String {
                let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty,
                      let data = trimmed.data(using: .utf8),
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let type = json["type"] as? String,
                      type == "assistant",
                      let message = json["message"] as? [String: Any],
                      let content = message["content"] as? [[String: Any]]
                else { return "" }

                var parts: [String] = []
                for block in content {
                    guard let blockType = block["type"] as? String else { continue }
                    if blockType == "text", let text = block["text"] as? String, !text.isEmpty {
                        parts.append(text)
                    } else if blockType == "tool_use", let name = block["name"] as? String {
                        parts.append("[→ \(name)]")
                    }
                }
                return parts.joined(separator: "\n")
            }

            group.enter()
            outPipe.fileHandleForReading.readabilityHandler = { handle in
                let data = handle.availableData
                if data.isEmpty {
                    if !lineBuffer.isEmpty {
                        let text = extractDisplayText(from: lineBuffer)
                        if !text.isEmpty { onOutput?(text) }
                    }
                    handle.readabilityHandler = nil
                    group.leave()
                } else {
                    outData.append(data)
                    if let chunk = String(data: data, encoding: .utf8) {
                        lineBuffer += chunk
                        var lines = lineBuffer.components(separatedBy: "\n")
                        lineBuffer = lines.removeLast()
                        for line in lines {
                            let text = extractDisplayText(from: line)
                            if !text.isEmpty { onOutput?(text) }
                        }
                    }
                }
            }

            group.enter()
            DispatchQueue.global().async {
                errData = errPipe.fileHandleForReading.readDataToEndOfFile()
                group.leave()
            }

            process.terminationHandler = { proc in
                group.wait()
                let allOutput = String(data: outData, encoding: .utf8) ?? ""
                if proc.terminationStatus == 0 {
                    let result = extractFinalResult(from: allOutput) ?? allOutput.trimmingCharacters(in: .whitespacesAndNewlines)
                    continuation.resume(returning: result)
                } else {
                    let errMsg = String(data: errData, encoding: .utf8) ?? "unknown error"
                    continuation.resume(throwing: AIError.failed(errMsg))
                }
            }

            do {
                try process.run()
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }

    private static func extractFinalResult(from output: String) -> String? {
        for line in output.components(separatedBy: "\n").reversed() {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty,
                  let data = trimmed.data(using: .utf8),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let type = json["type"] as? String,
                  type == "result",
                  let resultText = json["result"] as? String
            else { continue }
            return resultText.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return nil
    }
}
