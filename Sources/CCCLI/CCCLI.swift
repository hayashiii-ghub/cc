import CCCore
import Foundation

@main
struct CCCLI {
    @MainActor
    static func main() async {
        do {
            try await run(Array(CommandLine.arguments.dropFirst()))
        } catch {
            let failure = error as? CCRepositoryError
                ?? CCRepositoryError(code: "io_error", message: error.localizedDescription)
            emit(ErrorEnvelope(ok: false, error: failure), to: .standardError)
            exit(1)
        }
    }

    @MainActor
    private static func run(_ arguments: [String]) async throws {
        guard let command = arguments.first else { throw usage() }
        let repository = CCRepository()
        let arguments = Array(arguments.dropFirst())
        switch command {
        case "list":
            guard arguments.isEmpty else { throw usage() }
            let items = try repository.list().map { CLIItem(record: $0, path: nil, includesText: false) }
            emit(ItemsEnvelope(ok: true, items: items))
        case "request":
            let records = try repository.request(requestID(arguments))
            let items = try records.map {
                CLIItem(record: $0, path: try repository.contentURL(for: $0)?.path, includesText: true)
            }
            emit(ItemsEnvelope(ok: true, items: items))
        case "add", "reply":
            let reply = command == "reply" ? try requestID(Array(arguments.prefix(1))) : nil
            var options = try AddOptions(reply == nil ? arguments : Array(arguments.dropFirst()), replyingTo: reply)
            if let id = options.replyTo {
                _ = try repository.request(id)
                options.note = CCHandoff(.reply, id: id, label: options.note ?? "").note
            } else if let note = options.note, CCHandoff.isReserved(note) {
                throw CCRepositoryError(code: "invalid_note", message: "Use cc-shelf reply REQUEST_UUID to return a result.")
            }
            let record: CCRecord
            if let path = options.path {
                record = try repository.addFile(URL(fileURLWithPath: path), source: options.source, note: options.note)
            } else {
                let text: String
                if options.stdin {
                    guard let value = String(data: FileHandle.standardInput.readDataToEndOfFile(), encoding: .utf8) else {
                        throw CCRepositoryError(code: "invalid_input", message: "Standard input must contain UTF-8 text.")
                    }
                    text = value
                } else {
                    text = options.text ?? ""
                }
                record = try repository.addText(text, title: options.title, source: options.source, note: options.note)
            }
            let path = try repository.contentURL(for: record)?.path
            emit(ItemEnvelope(ok: true, item: CLIItem(record: record, path: path)))
        case "get":
            let options = try GetOptions(arguments)
            let record = try repository.get(options.id)
            let contentURL = try repository.contentURL(for: record)
            if options.text {
                guard let text = record.text else {
                    throw CCRepositoryError(code: "not_text", message: "This item is a file or folder. Use cc-shelf get or cc-shelf get --output instead.")
                }
                FileHandle.standardOutput.write(Data(text.utf8))
            } else {
                if let output = options.output {
                    try export(record: record, contentURL: contentURL, to: URL(fileURLWithPath: output))
                }
                emit(ItemEnvelope(ok: true, item: CLIItem(record: record, path: contentURL?.path)))
            }
        case "open":
            let id = try itemID(arguments)
            try await CLIItemOpener().open(id, in: repository)
            emit(OpenEnvelope(ok: true, id: id, status: "requested"))
        case "remove":
            let id = try itemID(arguments)
            try repository.remove(id)
            emit(RemoveEnvelope(ok: true, id: id))
        case "--help", "help", "-h":
            let help = """
            cc-shelf — local files and messages for cc:

            Work on one request
              cc-shelf request REQUEST_UUID
              cc-shelf reply REQUEST_UUID PATH --source NAME [--note TEXT]
              cc-shelf reply REQUEST_UUID --stdin|--text TEXT --source NAME [--title TEXT] [--note TEXT]

            Use the UUID from the user's request. Read items[0].text for the instruction, then
            items[1...] in order. Use text for text and links, path for the saved copy of a file.
            Replies are separate from the inputs. Verify item.handoff.requestId and item.id.

            Individual items

            cc-shelf list
            cc-shelf add PATH [--source NAME] [--note TEXT] [--reply-to UUID]
            cc-shelf add --text TEXT|--stdin [--title TEXT] [--source NAME] [--note TEXT] [--reply-to UUID]
            cc-shelf get UUID [--text | --output PATH]
            cc-shelf open UUID
            cc-shelf remove UUID

            Use add for independent items. The earlier add --reply-to REQUEST_UUID syntax still works.
            Use get UUID --text for raw text or --output for a new file or folder.
            JSON goes to stdout on success or stderr on error (nonzero exit). Help and raw text are plain text.
            Open requests cc: to open the saved copy with the macOS default app. Stored text is copied to the clipboard.
            Open requires the app's standard data directory. Its receipt confirms the request, not the final opening.
            Remove deletes only the selected shelf item and its saved copy. Original files stay unchanged.

            Source names: human (default), codex, claude, grokbot, or your own name.
            Names support spaces and Unicode, up to 64 characters / 256 UTF-8 bytes, without control characters or surrounding whitespace.
            """
            FileHandle.standardOutput.write(Data((help + "\n").utf8))
        default:
            throw CCRepositoryError(code: "unknown_command", message: "Unknown command. Use cc-shelf --help.")
        }
    }

    private static func export(record: CCRecord, contentURL: URL?, to output: URL) throws {
        do {
            _ = try FileManager.default.attributesOfItem(atPath: output.path)
            throw CCRepositoryError(code: "output_exists", message: "The output path already exists. cc-shelf will not overwrite it.")
        } catch let error as CocoaError where error.code == .fileNoSuchFile || error.code == .fileReadNoSuchFile {
            // The output must be a new path so existing documents remain untouched.
        }
        if let contentURL {
            try FileManager.default.copyItem(at: contentURL, to: output)
        } else if let text = record.text {
            try Data(text.utf8).write(to: output, options: .withoutOverwriting)
        } else {
            throw CCRepositoryError(code: "missing_content", message: "The registered item has no content to copy.")
        }
    }

    private static func usage() -> CCRepositoryError {
        CCRepositoryError(code: "usage", message: "Invalid arguments. Use cc-shelf --help.")
    }

    private static func requestID(_ arguments: [String]) throws -> UUID {
        guard arguments.count == 1, let id = UUID(uuidString: arguments[0]) else {
            throw CCRepositoryError(code: "invalid_id", message: "Use the request UUID supplied by the user.")
        }
        return id
    }

    private static func itemID(_ arguments: [String]) throws -> UUID {
        guard arguments.count == 1 else { throw usage() }
        guard let id = UUID(uuidString: arguments[0]) else {
            throw CCRepositoryError(code: "invalid_id", message: "The item ID must be a UUID from cc-shelf list.")
        }
        return id
    }

    private static func emit<T: Encodable>(_ value: T, to handle: FileHandle = .standardOutput) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        do {
            var data = try encoder.encode(value)
            data.append(10)
            handle.write(data)
        } catch {
            FileHandle.standardError.write(Data("{\"ok\":false,\"error\":{\"code\":\"encoding_error\",\"message\":\"Could not encode cc-shelf response.\"}}\n".utf8))
            exit(1)
        }
    }

    private struct AddOptions {
        var path: String?
        var text: String?
        var stdin = false
        var title: String?
        var source = "human"
        var note: String?
        var replyTo: UUID?

        init(_ arguments: [String], replyingTo: UUID?) throws {
            replyTo = replyingTo
            var index = 0
            var positionalOnly = false
            var seen = Set<String>()
            while index < arguments.count {
                let argument = arguments[index]
                index += 1
                if !positionalOnly, argument == "--" { positionalOnly = true; continue }
                if !positionalOnly, argument.hasPrefix("--") {
                    guard seen.insert(argument).inserted else { throw usage() }
                    if argument == "--stdin" { stdin = true; continue }
                    guard ["--text", "--title", "--source", "--note", "--reply-to"].contains(argument),
                          index < arguments.count else { throw usage() }
                    let value = arguments[index]
                    index += 1
                    switch argument {
                    case "--text": text = value
                    case "--title": title = value
                    case "--source": source = value
                    case "--note": note = value
                    case "--reply-to":
                        guard replyingTo == nil else { throw usage() }
                        replyTo = try requestID([value])
                    default: break
                    }
                } else {
                    guard path == nil else { throw usage() }
                    path = argument
                }
            }
            let inputCount = (path == nil ? 0 : 1) + (text == nil ? 0 : 1) + (stdin ? 1 : 0)
            guard inputCount == 1, path == nil || title == nil else { throw usage() }
            if replyingTo != nil, !seen.contains("--source") {
                throw CCRepositoryError(code: "missing_source", message: "Include --source NAME to identify who is replying.")
            }
        }
    }

    private struct GetOptions {
        let id: UUID
        var text = false
        var output: String?

        init(_ arguments: [String]) throws {
            guard let value = arguments.first else { throw usage() }
            guard let id = UUID(uuidString: value) else {
                throw CCRepositoryError(code: "invalid_id", message: "The item ID must be a UUID from cc-shelf list.")
            }
            self.id = id
            var index = 1
            while index < arguments.count {
                let argument = arguments[index]
                index += 1
                if argument == "--text", !text, output == nil {
                    text = true
                } else if argument == "--output", !text, output == nil, index < arguments.count {
                    output = arguments[index]
                    index += 1
                } else {
                    throw usage()
                }
            }
        }
    }

    private struct CLIItem: Encodable {
        let record: CCRecord
        let path: String?
        var includesText = false

        enum CodingKeys: String, CodingKey {
            case id, kind, title, text, source, note, createdAt, originalPath, relativePath, path, handoff
        }

        enum HandoffKeys: String, CodingKey { case role, requestId, label }

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(record.id, forKey: .id)
            try container.encode(record.kind, forKey: .kind)
            try container.encode(record.title, forKey: .title)
            if includesText { try container.encodeIfPresent(record.text, forKey: .text) }
            try container.encode(record.source, forKey: .source)
            try container.encodeIfPresent(record.note, forKey: .note)
            if let handoff = record.handoff {
                var link = container.nestedContainer(keyedBy: HandoffKeys.self, forKey: .handoff)
                try link.encode(handoff.role.rawValue, forKey: .role)
                try link.encode(handoff.id, forKey: .requestId)
                if !handoff.label.isEmpty { try link.encode(handoff.label, forKey: .label) }
            }
            try container.encode(record.createdAt, forKey: .createdAt)
            try container.encodeIfPresent(record.originalPath, forKey: .originalPath)
            try container.encodeIfPresent(record.relativePath, forKey: .relativePath)
            try container.encodeIfPresent(path, forKey: .path)
        }
    }

    private struct ItemEnvelope: Encodable {
        let ok: Bool
        let item: CLIItem
    }

    private struct ItemsEnvelope: Encodable {
        let ok: Bool
        let items: [CLIItem]
    }

    private struct OpenEnvelope: Encodable {
        let ok: Bool
        let id: UUID
        let status: String
    }

    private struct RemoveEnvelope: Encodable {
        let ok: Bool
        let id: UUID
    }

    private struct ErrorEnvelope: Encodable {
        let ok: Bool
        let error: CCRepositoryError
    }
}
