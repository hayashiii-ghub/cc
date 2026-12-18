import Foundation

// Older cc-shelf versions rewrite the index on every change. A readable note
// keeps the link intact when the old CLI adds an unrelated item.
public struct CCHandoff: Equatable, Sendable {
    public enum Role: String, Sendable { case request, input, reply }
    public let id: UUID
    public let role: Role
    public let label: String

    public init(_ role: Role, id: UUID, label: String = "") {
        self.id = id
        self.role = role
        self.label = label
    }

    public var note: String {
        "cc: \(role.rawValue) \(id.uuidString)" + (label.isEmpty ? "" : "\n" + label)
    }

    public static func isReserved(_ note: String) -> Bool {
        let words = note.prefix { !$0.isNewline }.split(separator: " ", maxSplits: 2)
        return words.count == 3 && words[0] == "cc:" && Role(rawValue: String(words[1])) != nil
    }

    init?(note: String?) {
        guard let note, note.hasPrefix("cc: ") else { return nil }
        let lines = note.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false)
        let parts = lines[0].split(separator: " ")
        guard parts.count == 3, let role = Role(rawValue: String(parts[1])),
              let id = UUID(uuidString: String(parts[2])) else { return nil }
        self.init(role, id: id, label: lines.count == 2 ? String(lines[1]) : "")
    }
}

extension CCRecord {
    public var handoff: CCHandoff? {
        guard let value = CCHandoff(note: note) else { return nil }
        if value.role == .request && (id != value.id || kind != .text || source != "human") { return nil }
        if value.role == .input && (source != "human" || Int(value.label) == nil) { return nil }
        return value
    }
}

public enum CCInput: Sendable {
    case file(URL)
    case text(String)
    case link(URL)
    case image(Data, String)
}
