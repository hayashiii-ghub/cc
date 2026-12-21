import AppKit
import CCCore
import Foundation

@main
struct CCCLI {
    @MainActor
    static func main() {
        do {
            try run(Array(CommandLine.arguments.dropFirst()))
        } catch {
            let failure = error as? CCBoxError
                ?? CCBoxError(code: "io_error", message: error.localizedDescription)
            emit(ErrorEnvelope(ok: false, error: failure), to: .standardError)
            exit(1)
        }
    }

    @MainActor
    static func run(_ arguments: [String]) throws {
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
            let options = try AddOptions(args)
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
                    throw CCBoxError(code: "not_text", message: "Choose a UTF-8 text file.")
                }
                FileHandle.standardOutput.write(Data(text.utf8))
                return
            }
            if args.count == 3 {
                let output = URL(fileURLWithPath: args[2]).standardizedFileURL
                guard !output.resolvingSymlinksInPath().path.hasPrefix(box.root.resolvingSymlinksInPath().path + "/") else {
                    throw CCBoxError(code: "overlap", message: "Export to a new path outside cc:.")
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
                    throw CCBoxError(code: "open_failed", message: "Finder could not open the folder.")
                }
            }
            emit(BoxAction(id: args.first, status: "requested"))
        case "remove":
            guard args.count == 1 else { throw usage() }
            try box.trash(args[0])
            emit(BoxAction(id: args[0], status: "trashed"))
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
            """)
        default:
            throw CCBoxError(code: "unknown_command", message: "Unknown command. Use cc-box --help.")
        }
    }

    private struct FolderResult: Encodable { let ok = true; let path: String }
    private struct BoxResult: Encodable { let ok = true; let item: CCBox.Item }
    private struct BoxList: Encodable { let ok = true; let items: [CCBox.Item] }
    private struct BoxAction: Encodable { let ok = true; let id: String?; let status: String }

    private static func folder(_ name: String) throws -> CCBox.Folder {
        guard let folder = CCBox.Folder(rawValue: name) else {
            throw CCBoxError(code: "invalid_folder", message: "Choose Pinned or Snippets.")
        }
        return folder
    }

    private static func usage() -> CCBoxError {
        CCBoxError(code: "usage", message: "Invalid arguments. Use cc-box --help.")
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
        var destination: CCBox.Folder?

        func inputText() throws -> String {
            guard stdin else { return text ?? "" }
            guard let value = String(data: FileHandle.standardInput.readDataToEndOfFile(), encoding: .utf8) else {
                throw CCBoxError(code: "invalid_input", message: "Standard input must contain UTF-8 text.")
            }
            return value
        }

        init(_ arguments: [String]) throws {
            let invalidArguments = usage()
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
                    case "--to": destination = try folder(value)
                    case "--source":
                        guard CCSource.isValid(value) else { throw invalidArguments }
                    case "--note": break
                    default: throw invalidArguments
                    }
                } else {
                    guard path == nil else { throw invalidArguments }
                    path = argument
                }
            }
            let inputCount = (path == nil ? 0 : 1) + (text == nil ? 0 : 1) + (stdin ? 1 : 0)
            guard inputCount == 1, path == nil || title == nil else { throw invalidArguments }
        }
    }

    private struct ErrorEnvelope: Encodable {
        let ok: Bool
        let error: CCBoxError
    }
}
