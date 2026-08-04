import Foundation
import SwiftUI
import UniformTypeIdentifiers

enum AITaskType: String, CaseIterable {
    case code = "code"
    case question = "question"
    case doc = "doc"

    var displayName: String {
        switch self {
        case .code: return "Code"
        case .question: return "Question"
        case .doc: return "Doc"
        }
    }
}

struct TaskItem: Identifiable {
    var id = UUID()
    var title: String
    var isCompleted: Bool
    var createdAt: Date?
    var completedAt: Date?
    var priority: Character?

    init(title: String = "", isCompleted: Bool = false, createdAt: Date? = Date(), completedAt: Date? = nil, priority: Character? = nil) {
        self.title = title
        self.isCompleted = isCompleted
        self.createdAt = createdAt
        self.completedAt = completedAt
        self.priority = priority
    }

    // MARK: - Display

    var displayTitle: String {
        var parts = title.components(separatedBy: " ")
        parts.removeAll { Self.isPaneTag($0) }
        return parts.joined(separator: " ").trimmingCharacters(in: .whitespaces)
    }

    mutating func updateDisplayTitle(_ newTitle: String) {
        let tags = title.components(separatedBy: " ").filter {
            Self.isPaneTag($0)
        }
        let allParts = newTitle.isEmpty ? tags : ([newTitle] + tags)
        title = allParts.joined(separator: " ").trimmingCharacters(in: .whitespaces)
    }

    // MARK: - Tag computed properties

    var scheduledDate: Date? {
        guard let part = title.components(separatedBy: " ").first(where: { $0.hasPrefix("due:") }) else { return nil }
        return Self.dateFormatter.date(from: String(part.dropFirst(4)))
    }

    var isLater: Bool {
        title.components(separatedBy: " ").contains("+later")
    }

    var aiDelegated: Bool {
        title.components(separatedBy: " ").contains("@ai")
    }

    var noteID: String? {
        guard let part = title.components(separatedBy: " ").first(where: { $0.hasPrefix("note:") }) else { return nil }
        return String(part.dropFirst(5))
    }

    var aiTaskType: AITaskType? {
        guard let part = title.components(separatedBy: " ").first(where: { $0.hasPrefix("aitype:") }) else { return nil }
        return AITaskType(rawValue: String(part.dropFirst(7)))
    }

    var aiRepo: String? {
        guard let part = title.components(separatedBy: " ").first(where: { $0.hasPrefix("repo:") }) else { return nil }
        let encoded = String(part.dropFirst(5))
        return encoded.removingPercentEncoding ?? encoded
    }

    // MARK: - Tag mutation

    mutating func setScheduled(_ date: Date?) {
        clearPaneTags()
        if let date = date {
            title += " due:\(Self.dateFormatter.string(from: date))"
        }
    }

    mutating func setLater() {
        clearPaneTags()
        title += " +later"
    }

    mutating func setAIDelegated(noteID: String, taskType: AITaskType, repoPath: String?) {
        clearPaneTags()
        var tags = "@ai note:\(noteID) aitype:\(taskType.rawValue)"
        if let repo = repoPath, !repo.isEmpty {
            var allowed = CharacterSet.alphanumerics
            allowed.insert(charactersIn: "-._~/")
            let encoded = repo.addingPercentEncoding(withAllowedCharacters: allowed) ?? repo
            tags += " repo:\(encoded)"
        }
        title += " " + tags
    }

    private static func isPaneTag(_ part: String) -> Bool {
        part.hasPrefix("due:") || part == "+later" || part == "@ai" ||
        part.hasPrefix("note:") || part.hasPrefix("aitype:") || part.hasPrefix("repo:")
    }

    private mutating func clearPaneTags() {
        var parts = title.components(separatedBy: " ")
        parts.removeAll { Self.isPaneTag($0) }
        title = parts.joined(separator: " ").trimmingCharacters(in: .whitespaces)
    }

    mutating func clearToInbox() {
        clearPaneTags()
    }

    // MARK: - todo.txt serialization

    func toTodoLine() -> String {
        var parts: [String] = []
        if isCompleted {
            parts.append("x")
            if let completedAt { parts.append(Self.dateFormatter.string(from: completedAt)) }
            if let createdAt { parts.append(Self.dateFormatter.string(from: createdAt)) }
        } else {
            if let priority { parts.append("(\(priority))") }
            if let createdAt { parts.append(Self.dateFormatter.string(from: createdAt)) }
        }
        parts.append(title)
        return parts.joined(separator: " ")
    }

    static func from(line: String) -> TaskItem? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        var remaining = trimmed
        var isCompleted = false
        var completedAt: Date? = nil
        var createdAt: Date? = nil
        var priority: Character? = nil
        if remaining.hasPrefix("x ") {
            isCompleted = true
            remaining = String(remaining.dropFirst(2))
            if let date = parseLeadingDate(from: &remaining) { completedAt = date }
            if let date = parseLeadingDate(from: &remaining) { createdAt = date }
        } else {
            if remaining.hasPrefix("("), remaining.count >= 4,
               remaining[remaining.index(remaining.startIndex, offsetBy: 2)] == ")",
               remaining[remaining.index(remaining.startIndex, offsetBy: 3)] == " " {
                let char = remaining[remaining.index(remaining.startIndex, offsetBy: 1)]
                if char.isLetter && char.isUppercase {
                    priority = char
                    remaining = String(remaining.dropFirst(4))
                }
            }
            if let date = parseLeadingDate(from: &remaining) { createdAt = date }
        }
        return TaskItem(title: remaining, isCompleted: isCompleted, createdAt: createdAt, completedAt: completedAt, priority: priority)
    }

    private static func parseLeadingDate(from string: inout String) -> Date? {
        guard string.count >= 10 else { return nil }
        let candidate = String(string.prefix(10))
        guard candidate.count == 10,
              let date = dateFormatter.date(from: candidate),
              string.count == 10 || string[string.index(string.startIndex, offsetBy: 10)] == " "
        else { return nil }
        string = string.count > 10 ? String(string.dropFirst(11)) : ""
        return date
    }

    static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()
}

// MARK: - Codable

extension TaskItem: Codable {
    enum CodingKeys: CodingKey {
        case id, title, isCompleted, createdAt, completedAt, priority
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        isCompleted = try c.decode(Bool.self, forKey: .isCompleted)
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt)
        completedAt = try c.decodeIfPresent(Date.self, forKey: .completedAt)
        let p = try c.decodeIfPresent(String.self, forKey: .priority)
        priority = p.flatMap { $0.first }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(title, forKey: .title)
        try c.encode(isCompleted, forKey: .isCompleted)
        try c.encodeIfPresent(createdAt, forKey: .createdAt)
        try c.encodeIfPresent(completedAt, forKey: .completedAt)
        try c.encodeIfPresent(priority.map { String($0) }, forKey: .priority)
    }
}

// MARK: - Transferable

extension TaskItem: Transferable {
    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .json)
    }
}
