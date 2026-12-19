import AppKit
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
        let args = Array(arguments.dropFirst())
        let box = CCBox.configured
        switch command {
        case "path":
            guard args.isEmpty else { throw usage() }
            try box.prepare()
            emit(FolderResult(path: box.root.path))
        case "list":
            guard args.count <= 1 else { throw usage() }
            emit(BoxList(items: try box.list(in: args.first.map(folder))))
        case "add":
            let options = try AddOptions(args, replyingTo: nil, finder: true)
            guard options.replyTo == nil, CCSource.isValid(options.source) else { throw usage() }
            let saved: CCBox.Item
            if let path = options.path {
                saved = try box.add(URL(fileURLWithPath: path), to: options.destination)
            } else {
                let text = try options.inputText()
                saved = try box.addText(text, title: options.title, to: options.destination)
            }
            emit(BoxResult(item: saved))
        case "replace":
            guard args.count == 2 else { throw usage() }
            emit(BoxResult(item: try box.add(URL(fileURLWithPath: args[1]), replacing: args[0])))
        case "get":
            guard let name = args.first, args.count == 1 || args.count == 2 && args[1] == "--text"
                    || args.count == 3 && args[1] == "--output" else { throw usage() }
            let item = try box.get(name)
            let url = URL(fileURLWithPath: item.path)
            if args.count == 2 {
                guard item.kind == "file", let text = try? String(contentsOf: url, encoding: .utf8) else {
                    throw CCRepositoryError(code: "not_text", message: "Choose a UTF-8 text file.")
                }
                FileHandle.standardOutput.write(Data(text.utf8))
                return
            }
            if args.count == 3 {
                let output = URL(fileURLWithPath: args[2]).standardizedFileURL
                guard !output.resolvingSymlinksInPath().path.hasPrefix(box.root.resolvingSymlinksInPath().path + "/") else {
                    throw CCRepositoryError(code: "overlap", message: "Export to a new path outside cc:.")
                }
                try FileManager.default.copyItem(at: url, to: output)
            }
            emit(BoxResult(item: item))
        case "open":
            guard args.count <= 1 else { throw usage() }
            if let name = args.first {
                let item = try box.get(name)
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: item.path)])
            } else {
                try box.prepare()
                guard NSWorkspace.shared.open(box.root) else {
                    throw CCRepositoryError(code: "open_failed", message: "Finder could not open the folder.")
                }
            }
            emit(BoxAction(id: args.first, status: "requested"))
        case "remove":
            guard args.count == 1 else { throw usage() }
            try box.trash(args[0])
            emit(BoxAction(id: args[0], status: "trashed"))
        case "shelf":
            try await runShelf(args)
        case "request", "reply":
            try await runShelf(arguments)
        case "--help", "help", "-h":
            print("""
            cc-box — share ordinary files through the Finder folder selected in cc:

              cc-box path
              cc-box list [Pinned|Snippets]
              cc-box add PATH [--to Pinned|Snippets]
              cc-box add --text TEXT|--stdin [--title NAME] [--to Pinned|Snippets]
              cc-box get ID [--text | --output NEW_PATH]
              cc-box replace ID SOURCE_PATH
              cc-box remove ID
              cc-box open [ID]

            List and add use the main folder by default. Use Pinned for reusable files
            and Snippets for text. Use the exact item ID from list, e.g. Snippets/Reply.txt.
            Add always copies. The two built-in folders cannot be replaced or removed.
            Legacy --source and --note flags on add are accepted without storing metadata.
            Duplicate names fail. Replace and remove send the previous item to the Trash.
            Open reveals the item in Finder. JSON on stdout or errors on stderr.
            Legacy shelf data stays separate. Use cc-box shelf --help to list or copy old items.
            """)
        default:
            throw CCRepositoryError(code: "unknown_command", message: "Unknown command. Use cc-box --help.")
        }
    }

    private struct FolderResult: Encodable { let ok = true; let path: String }
    private struct BoxResult: Encodable { let ok = true; let item: CCBox.Item }
    private struct BoxList: Encodable { let ok = true; let items: [CCBox.Item] }
    private struct BoxAction: Encodable { let ok = true; let id: String?; let status: String }

    private static func folder(_ name: String) throws -> CCBox.Folder {
        guard let folder = CCBox.Folder(rawValue: name) else {
            throw CCRepositoryError(code: "invalid_folder", message: "Choose Pinned or Snippets.")
        }
        return folder
    }

    @MainActor
    private static func runShelf(_ arguments: [String]) async throws {
        guard let command = arguments.first else { throw shelfUsage() }
        let repository = CCRepository()
        let arguments = Array(arguments.dropFirst())
        switch command {
        case "list":
            guard arguments.isEmpty else { throw shelfUsage() }
            let items = try repository.list().map { CLIItem(record: $0, path: nil, includesText: false) }
            emit(ItemsEnvelope(ok: true, items: items))
        case "copy":
            guard arguments.count == 1 || arguments.count == 3 && arguments[1] == "--to" else { throw shelfUsage() }
            let id = try itemID([arguments[0]])
            let destination = arguments.count == 3 ? try folder(arguments[2]) : nil
            emit(BoxResult(item: try CCBox.configured.copyFromShelf(id, in: repository, to: destination)))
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
                throw CCRepositoryError(code: "invalid_note", message: "Use cc-box reply REQUEST_UUID to return a result.")
            }
            let record: CCRecord
            if let path = options.path {
                record = try repository.addFile(URL(fileURLWithPath: path), source: options.source, note: options.note)
            } else {
                let text = try options.inputText()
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
                    throw CCRepositoryError(code: "not_text", message: "This item is a file or folder. Use cc-box shelf get UUID --output NEW_PATH.")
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
            cc-box shelf — items saved by the previous version of cc:

              cc-box shelf list
              cc-box shelf copy UUID [--to Pinned|Snippets]
              cc-box shelf get UUID [--text | --output NEW_PATH]
              cc-box shelf open UUID
              cc-box shelf remove UUID

            Use a UUID from cc-box shelf list. Copy adds one saved item to the Finder
            folder. Text and links become .txt files. Existing names are never replaced.
            Get reads the saved item or exports a copy to a new path.
            Open asks cc: to open a saved file or link, or copy text to the clipboard.
            It requires the standard data directory and only confirms the request.
            Remove deletes the shelf item and its saved copy. Originals stay unchanged.

            Work on one request
              cc-box request REQUEST_UUID
              cc-box reply REQUEST_UUID PATH --source NAME [--note TEXT]
              cc-box reply REQUEST_UUID --stdin|--text TEXT --source NAME [--title TEXT] [--note TEXT]

            Use the UUID from the user's request. Read items[0].text for the instruction, then
            items[1...] in order. Use text for text and links, path for the saved copy of a file.
            Replies are separate from the inputs. Verify item.handoff.requestId and item.id.

            Save to the old shelf
              cc-box shelf add PATH [--source NAME] [--note TEXT] [--reply-to UUID]
              cc-box shelf add --text TEXT|--stdin [--title TEXT] [--source NAME] [--note TEXT] [--reply-to UUID]

            JSON goes to stdout on success or stderr on error (nonzero exit). Help and raw text are plain text.

            Source names: human (default), codex, claude, antigravity, grok, grokbot, or your own name.
            Names support spaces and Unicode, up to 64 characters / 256 UTF-8 bytes, without control characters or surrounding whitespace.
            """
            print(help)
        default:
            throw CCRepositoryError(code: "unknown_command", message: "Unknown shelf command. Use cc-box shelf --help.")
        }
    }

    private static func export(record: CCRecord, contentURL: URL?, to output: URL) throws {
        do {
            _ = try FileManager.default.attributesOfItem(atPath: output.path)
            throw CCRepositoryError(code: "output_exists", message: "The output path already exists. cc-box will not overwrite it.")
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
        CCRepositoryError(code: "usage", message: "Invalid arguments. Use cc-box --help.")
    }

    private static func shelfUsage() -> CCRepositoryError {
        CCRepositoryError(code: "usage", message: "Invalid shelf arguments. Use cc-box shelf --help.")
    }

    private static func requestID(_ arguments: [String]) throws -> UUID {
        guard arguments.count == 1, let id = UUID(uuidString: arguments[0]) else {
            throw CCRepositoryError(code: "invalid_id", message: "Use the request UUID supplied by the user.")
        }
        return id
    }

    private static func itemID(_ arguments: [String]) throws -> UUID {
        guard arguments.count == 1 else { throw shelfUsage() }
        guard let id = UUID(uuidString: arguments[0]) else {
            throw CCRepositoryError(code: "invalid_id", message: "Use a UUID from cc-box shelf list.")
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
            FileHandle.standardError.write(Data("{\"ok\":false,\"error\":{\"code\":\"encoding_error\",\"message\":\"Could not encode cc-box response.\"}}\n".utf8))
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
        var destination: CCBox.Folder?

        func inputText() throws -> String {
            guard stdin else { return text ?? "" }
            guard let value = String(data: FileHandle.standardInput.readDataToEndOfFile(), encoding: .utf8) else {
                throw CCRepositoryError(code: "invalid_input", message: "Standard input must contain UTF-8 text.")
            }
            return value
        }

        init(_ arguments: [String], replyingTo: UUID?, finder: Bool = false) throws {
            let invalidArguments = finder ? usage() : shelfUsage()
            replyTo = replyingTo
            var index = 0
            var positionalOnly = false
            var seen = Set<String>()
            while index < arguments.count {
                let argument = arguments[index]
                index += 1
                if !positionalOnly, argument == "--" { positionalOnly = true; continue }
                if !positionalOnly, argument.hasPrefix("--") {
                    guard seen.insert(argument).inserted else { throw invalidArguments }
                    if argument == "--stdin" { stdin = true; continue }
                    guard index < arguments.count else { throw invalidArguments }
                    let value = arguments[index]
                    index += 1
                    switch argument {
                    case "--text": text = value
                    case "--title": title = value
                    case "--source": source = value
                    case "--note": note = value
                    case "--to" where finder: destination = try folder(value)
                    case "--reply-to":
                        guard replyingTo == nil else { throw invalidArguments }
                        replyTo = try requestID([value])
                    default: throw invalidArguments
                    }
                } else {
                    guard path == nil else { throw invalidArguments }
                    path = argument
                }
            }
            let inputCount = (path == nil ? 0 : 1) + (text == nil ? 0 : 1) + (stdin ? 1 : 0)
            guard inputCount == 1, path == nil || title == nil else { throw invalidArguments }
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
            id = try itemID(Array(arguments.prefix(1)))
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
                    throw shelfUsage()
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
