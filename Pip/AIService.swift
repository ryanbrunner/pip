import Foundation

enum AIError: Error {
    case failed(String)
    case notFound
}

private final class StreamState {
    var buffer = ""
    var finalResult: String? = nil
    var errorMessage: String? = nil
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

            var args = [
                "claude", "-p",
                "--output-format", "stream-json",
                "--verbose",
                "--include-partial-messages",
            ]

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

            args.append(fullPrompt)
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

            let state = StreamState()
            let readGroup = DispatchGroup()
            var errData = Data()

            // Stream stdout via readabilityHandler, parsing stream-json lines
            readGroup.enter()
            outPipe.fileHandleForReading.readabilityHandler = { handle in
                let data = handle.availableData
                if data.isEmpty {
                    handle.readabilityHandler = nil
                    readGroup.leave()
                    return
                }
                guard let chunk = String(data: data, encoding: .utf8) else { return }
                state.buffer += chunk

                while let newlineRange = state.buffer.range(of: "\n") {
                    let line = String(state.buffer[..<newlineRange.lowerBound])
                    state.buffer = String(state.buffer[newlineRange.upperBound...])
                    parseStreamLine(line, state: state, onOutput: onOutput)
                }
            }

            // Collect stderr separately (no conflict with stdout readabilityHandler)
            readGroup.enter()
            DispatchQueue.global().async {
                errData = errPipe.fileHandleForReading.readDataToEndOfFile()
                readGroup.leave()
            }

            process.terminationHandler = { proc in
                readGroup.wait()
                // Flush any remaining buffered content
                if !state.buffer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    parseStreamLine(state.buffer, state: state, onOutput: onOutput)
                }

                if let result = state.finalResult {
                    continuation.resume(returning: result.trimmingCharacters(in: .whitespacesAndNewlines))
                } else if let errMsg = state.errorMessage {
                    continuation.resume(throwing: AIError.failed(errMsg))
                } else if proc.terminationStatus != 0 {
                    let errStr = String(data: errData, encoding: .utf8)?
                        .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    continuation.resume(throwing: AIError.failed(
                        errStr.isEmpty ? "Process exited with status \(proc.terminationStatus)" : errStr
                    ))
                } else {
                    continuation.resume(throwing: AIError.failed("No result received from claude"))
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

private func parseStreamLine(_ line: String, state: StreamState, onOutput: ((String) -> Void)?) {
    guard !line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
          let data = line.data(using: .utf8),
          let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let type = json["type"] as? String else { return }

    switch type {
    case "stream_event":
        guard let event = json["event"] as? [String: Any],
              let eventType = event["type"] as? String else { return }

        if eventType == "content_block_delta",
           let delta = event["delta"] as? [String: Any],
           delta["type"] as? String == "text_delta",
           let text = delta["text"] as? String {
            DispatchQueue.main.async { onOutput?(text) }
        }

        if eventType == "content_block_start",
           let block = event["content_block"] as? [String: Any],
           block["type"] as? String == "tool_use",
           let name = block["name"] as? String {
            DispatchQueue.main.async { onOutput?("\n[→ \(name)]\n") }
        }

    case "result":
        let isError = json["is_error"] as? Bool == true
        if let result = json["result"] as? String {
            if isError {
                state.errorMessage = result
            } else {
                state.finalResult = result
            }
        }

    default:
        break
    }
}
