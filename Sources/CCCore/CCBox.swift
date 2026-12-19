import Darwin
import Foundation

/// IDs follow Finder names, including moves between the box and its two folders.
public struct CCBox: Sendable {
    public enum Folder: String, CaseIterable, Sendable {
        case pinned = "Pinned"
        case snippets = "Snippets"
    }

    public struct Item: Codable, Sendable {
        public let id: String
        public let kind: String
        public let path: String
        public let modifiedAt: Date?
    }

    public static var defaultURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("cc", isDirectory: true)
    }

    private static let folderKey = "cc.boxFolder"
    private static let appID = "work.hayashigoto.cc"
    private static var preferences: UserDefaults {
        // The host cannot add its own standard preferences as a separate suite.
        if Bundle.main.bundleIdentifier == appID { return .standard }
        return UserDefaults(suiteName: appID) ?? .standard
    }

    public static var configured: CCBox {
        let saved = preferences.string(forKey: folderKey)
        let path = ProcessInfo.processInfo.environment["CC_BOX_DIR"] ?? saved
        return CCBox(root: path.map { URL(fileURLWithPath: $0, isDirectory: true) } ?? defaultURL)
    }

    public let root: URL
    private var files: FileManager { .default }

    public init(root: URL) {
        self.root = root.standardizedFileURL
    }

    public func select() throws {
        try requireSeparateFolder(from: CCRepository.applicationRootURL)
        try prepare()
        Self.preferences.set(root.path, forKey: Self.folderKey)
    }

    private func requireSeparateFolder(from shelf: URL) throws {
        let path = root.resolvingSymlinksInPath().path
        let legacy = shelf.resolvingSymlinksInPath().path
        guard path != legacy, !path.hasPrefix(legacy + "/"), !legacy.hasPrefix(path + "/") else {
            throw CCRepositoryError(code: "invalid_box", message: "Keep the Finder folder separate from the original shelf.")
        }
    }

    private func validateRoot(createIfMissing: Bool) throws {
        let home = files.homeDirectoryForCurrentUser
        let excluded = [home, home.appendingPathComponent("Documents"), home.appendingPathComponent("Library"),
                        CCRepository.applicationRootURL]
        guard root.isFileURL, root.path != "/", !excluded.contains(where: { $0.path == root.path }) else {
            throw CCRepositoryError(code: "invalid_box", message: "Choose a dedicated folder for cc:.")
        }
        if createIfMissing, !files.fileExists(atPath: root.path) {
            try files.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        }
        guard try files.attributesOfItem(atPath: root.path)[.type] as? FileAttributeType == .typeDirectory else {
            throw CCRepositoryError(code: "invalid_box", message: "Choose a folder, not a file or symbolic link.")
        }
    }

    public func prepare() throws {
        try validateRoot(createIfMissing: true)
        for folder in Folder.allCases {
            let url = root.appendingPathComponent(folder.rawValue, isDirectory: true)
            // A name collision must leave the existing entry and the rest of the box usable.
            if mkdir(url.path, 0o700) != 0, errno != EEXIST {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
        }
    }

    public func list(in folder: Folder? = nil) throws -> [Item] {
        try prepare()
        return try items(in: folder).sorted { $0.id.localizedStandardCompare($1.id) == .orderedAscending }
    }

    public func transferCount() throws -> Int {
        // A background refresh must not recreate a folder moved or removed in Finder.
        try validateRoot(createIfMissing: false)
        return try items(in: nil).count
    }

    private func items(in folder: Folder?) throws -> [Item] {
        let urls = try files.contentsOfDirectory(at: directory(folder), includingPropertiesForKeys: [.isAliasFileKey],
                                                options: [.skipsHiddenFiles])
        return try urls.compactMap { url -> Item? in
            let name = url.lastPathComponent
            guard Self.isName(name) else { return nil }
            let id = Self.id(name, in: folder)
            guard let item = try metadata(url, id: id), !isBuiltInFolder(item) else { return nil }
            return item
        }
    }

    public func get(_ name: String) throws -> Item {
        let url = try child(name)
        do {
            guard let item = try metadata(url, id: name) else {
                throw CCRepositoryError(code: "unsafe_path", message: "Choose a regular file or folder in cc:.")
            }
            guard !isBuiltInFolder(item) else {
                throw CCRepositoryError(code: "reserved_folder", message: "Choose an item inside Pinned or Snippets.")
            }
            try validateTransferTree(url)
            return item
        } catch let error as CocoaError where error.code == .fileNoSuchFile || error.code == .fileReadNoSuchFile {
            throw CCRepositoryError(code: "not_found", message: "The file or folder does not exist.")
        }
    }

    public func add(_ source: URL, to folder: Folder? = nil, replacing name: String? = nil) throws -> Item {
        let id = name ?? Self.id(source.lastPathComponent, in: folder)
        let sourcePath = source.resolvingSymlinksInPath().path
        let rootPath = root.resolvingSymlinksInPath().path
        guard sourcePath != "/", sourcePath != rootPath, !rootPath.hasPrefix(sourcePath + "/"),
              !sourcePath.hasPrefix(rootPath + "/") else {
            throw CCRepositoryError(code: "overlap", message: "Choose an original outside the cc: folder.")
        }
        try validateTransferTree(source)
        return try publish(id: id, replacing: name != nil) { staged in
            try files.copyItem(at: source, to: staged)
            try validateTransferTree(staged)
        }
    }

    public func addText(_ text: String, title: String?, to folder: Folder? = nil) throws -> Item {
        let title = title ?? "Note"
        guard !text.isEmpty, Self.isName(title) else {
            throw CCRepositoryError(code: "invalid_input", message: "Provide text and a valid filename.")
        }
        let id = Self.id(title.hasSuffix(".txt") ? title : title + ".txt", in: folder)
        return try publish(id: id, replacing: false) { try Data(text.utf8).write(to: $0, options: .withoutOverwriting) }
    }

    public func copyFromShelf(_ id: UUID, in repository: CCRepository, to folder: Folder? = nil) throws -> Item {
        try requireSeparateFolder(from: repository.rootURL)
        let record = try repository.get(id)
        if let url = try repository.contentURL(for: record) {
            return try add(url, to: folder)
        }
        guard let text = record.text else {
            throw CCRepositoryError(code: "missing_content", message: "The shelf item has no content to copy.")
        }
        // Shelf titles can be the first line of a message, including paths or a complete URL.
        let usable = Self.isName(record.title) && record.title.utf8.count <= 251
            && record.title.rangeOfCharacter(from: .controlCharacters) == nil
        let title = usable ? record.title : "Note-\(id.uuidString)"
        return try addText(text, title: title, to: folder)
    }

    public func trash(_ name: String) throws {
        let item = try get(name)
        try files.trashItem(at: URL(fileURLWithPath: item.path), resultingItemURL: nil)
    }

    private static func isName(_ name: String) -> Bool {
        // Finder stores the folder's custom icon in a file ending with a carriage return.
        !name.isEmpty && !name.hasPrefix(".") && !name.contains("/") && !name.contains("\0")
            && name.caseInsensitiveCompare("Icon\r") != .orderedSame
    }

    private static func id(_ name: String, in folder: Folder?) -> String {
        folder.map { $0.rawValue + "/" + name } ?? name
    }

    private func isBuiltInFolder(_ item: Item) -> Bool {
        guard item.kind == "folder" else { return false }
        if Folder(rawValue: item.id) != nil { return true }
        guard Folder.allCases.contains(where: { $0.rawValue.caseInsensitiveCompare(item.id) == .orderedSame }) else {
            return false
        }
        // On a case-sensitive volume, “pinned” can be a separate transfer.
        return (try? root.resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey]).volumeSupportsCaseSensitiveNames) != true
    }

    private func directory(_ folder: Folder?) throws -> URL {
        guard let folder else { return root }
        let url = root.appendingPathComponent(folder.rawValue, isDirectory: true)
        guard try files.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType == .typeDirectory else {
            throw CCRepositoryError(code: "folder_conflict", message: "An item named \(folder.rawValue) is blocking this folder. Check it in Finder.")
        }
        return url
    }

    private func child(_ id: String) throws -> URL {
        let parts = id.components(separatedBy: "/")
        let folder = parts.count == 2 ? Folder(rawValue: parts[0]) : nil
        guard parts.count == 1 || folder != nil, let name = parts.last, Self.isName(name) else {
            throw CCRepositoryError(code: "invalid_name", message: "Use an item ID from cc-box list.")
        }
        try prepare()
        return try directory(folder).appendingPathComponent(name, isDirectory: false)
    }

    private func metadata(_ url: URL, id: String) throws -> Item? {
        let attributes = try files.attributesOfItem(atPath: url.path)
        let type = attributes[.type] as? FileAttributeType
        guard type == .typeDirectory || type == .typeRegular,
              try url.resourceValues(forKeys: [.isAliasFileKey]).isAliasFile != true else { return nil }
        return Item(id: id, kind: type == .typeDirectory ? "folder" : "file",
                    path: url.standardizedFileURL.path, modifiedAt: attributes[.modificationDate] as? Date)
    }

    private func publish(id: String, replacing: Bool, write: (URL) throws -> Void) throws -> Item {
        let destination = try child(id)
        let staging = root.appendingPathComponent(".cc-\(UUID().uuidString)", isDirectory: true)
        try files.createDirectory(at: staging, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        var keepStaging = false
        defer { if !keepStaging { try? files.removeItem(at: staging) } }
        let staged = staging.appendingPathComponent(destination.lastPathComponent)
        try write(staged)
        guard let newItem = try metadata(staged, id: id) else {
            throw CCRepositoryError(code: "unsafe_path", message: "The copy must be a regular file or folder.")
        }
        if replacing {
            let current = try get(id)
            guard current.kind == newItem.kind else {
                throw CCRepositoryError(code: "kind_mismatch", message: "Replace a file with a file or a folder with a folder.")
            }
            // Swap on the same volume. Never clean up the previous version if Trash refuses it.
            try rename(staged, destination, flags: UInt32(RENAME_SWAP))
            keepStaging = true
            do {
                try files.trashItem(at: staged, resultingItemURL: nil)
                keepStaging = false
            } catch {
                do {
                    try rename(staged, destination, flags: UInt32(RENAME_SWAP))
                    keepStaging = false
                } catch {
                    throw CCRepositoryError(code: "restore_failed", message: "The previous version remains at \(staged.path).")
                }
                throw error
            }
        } else {
            // Finder may have replaced the destination folder during a long copy.
            try rename(staged, child(id), flags: UInt32(RENAME_EXCL))
        }
        return Item(id: id, kind: newItem.kind, path: destination.path,
                    modifiedAt: newItem.modifiedAt)
    }

    private func rename(_ source: URL, _ target: URL, flags: UInt32) throws {
        guard renamex_np(source.path, target.path, flags) == 0 else {
            if errno == EEXIST {
                throw CCRepositoryError(code: "already_exists", message: "\(target.lastPathComponent) already exists in cc:.")
            }
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }
}
