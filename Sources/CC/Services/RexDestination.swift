import CCCore
import Foundation

struct RexDestination: Identifiable, Equatable, Sendable {
    let session: String
    let block: String
    let process: Int
    let agent: String
    let title: String
    let state: String

    var id: String { "\(session)/\(block)/\(process)/\(agent)" }
    var name: String { "\(title) · \(agent) · \(block.suffix(6))" }
    var idle: Bool { process > 0 && ["idle", "waiting_for_input"].contains(state) }

    static var executable: URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let paths = [
            home.appendingPathComponent("Library/Application Support/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app/Contents/MacOS/rex"),
            URL(fileURLWithPath: "/opt/homebrew/bin/rex"),
            URL(fileURLWithPath: "/usr/local/bin/rex")
        ]
        return paths.first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    private static func run(_ args: [String]) throws -> Data {
        guard let executable else { throw CocoaError(.fileNoSuchFile) }
        let process = Process(), output = Pipe()
        process.executableURL = executable
        process.arguments = ["--autostart=false", "--timeout", "2s"] + args
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw CocoaError(.fileReadUnknown) }
        return data
    }

    private static func rows(_ key: String, _ args: [String]) throws -> [[String: Any]] {
        let json = try JSONSerialization.jsonObject(with: run(args)) as? [String: Any]
        return json?[key] as? [[String: Any]] ?? []
    }

    static func discover() -> [Self] {
        guard let sessions = try? rows("sessions", ["ls", "--json"]) else { return [] }
        var result: [Self] = []
        for entry in sessions {
            guard let session = entry["session_id"] as? String,
                  let windows = try? rows("windows", ["session", "inspect", session, "--json"]),
                  let blocks = try? rows("blocks", ["block", "ls", "-s", session, "--json"]) else { continue }
            for block in blocks {
                guard block["creator_name"] as? String == "com.superlogical.terminal",
                      let id = block["block_id"] as? String, let window = block["window_id"] as? String else { continue }
                let windowName = windows.first { $0["window_id"] as? String == window }?["label"] as? String
                let labels = [entry["label"] as? String, windowName, block["label"] as? String]
                    .compactMap { $0 }.filter { !$0.isEmpty }
                if let route = try? status(session, id, labels.joined(separator: " / ")) {
                    result.append(route)
                }
            }
        }
        return result
    }

    private static func status(_ session: String, _ block: String, _ title: String) throws -> Self? {
        let records = try rows("records", ["block", "call", "-s", session, "-b", block, "program_status"])
        return destination(session: session, block: block, title: title, records: records)
    }

    static func destination(session: String, block: String, title: String, records: [[String: Any]]) -> Self? {
        // A worker can report idle while the program accepting terminal input is still busy.
        guard let record = records.first(where: { $0["id"] == nil || $0["id"] as? String == "" }),
           let app = record["effective_app"] as? String ?? record["app"] as? String,
           let source = ["codex": "codex", "claude-code": "claude", "claude": "claude",
                         "grok": "grok", "grok-build": "grok"][app],
           let owner = record["owner"] as? [String: Any], let pid = owner["pid"] as? Int,
           let state = record["state"] as? String else { return nil }
        return Self(session: session, block: block, process: pid, agent: CCSource.displayName(for: source),
                    title: title, state: state)
    }

    func place(reference: String) throws {
        guard idle, !reference.contains(where: \.isNewline),
              let current = try Self.status(session, block, title), current.id == id, current.idle
        else { throw CocoaError(.userCancelled) }
        // Only the generated reference goes to the chosen pane. Return stays with the user.
        _ = try Self.run(["send", "-s", session, "-b", block, reference])
    }
}
