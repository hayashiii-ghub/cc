import Darwin
import Foundation

/// Inbox files keep short IDs. Other collections use a folder prefix.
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

    public static func finderURL(in home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL {
        home.appendingPathComponent("cc", isDirectory: true)
    }

    public static var defaultURL: URL {
        finderURL().appendingPathComponent(".local", isDirectory: true)
    }

    // Both the CLI (before creating .local) and the app (before writing links)
    // must reject an entry redirected to another folder.
    public static func checkFinderFolder(in home: URL = FileManager.default.homeDirectoryForCurrentUser,
                                         createIfMissing: Bool) throws {
        let entry = finderURL(in: home)
        if createIfMissing, mkdir(entry.path, 0o700) != 0, errno != EEXIST {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        var info = stat()
        guard lstat(entry.path, &info) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        guard info.st_mode & S_IFMT == S_IFDIR else {
            throw CCBoxError(code: "invalid_box", message: "Check ~/cc. It must be a folder, not a link or file.")
        }
    }

    public static let inboxName = "Inbox"
    public var inbox: URL { root.appendingPathComponent(Self.inboxName, isDirectory: true) }
    public static var iCloudURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs/cc", isDirectory: true)
    }
    // Older builds offered a separate local preset. Keep existing selections usable in place.
    private static var previousLocalURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/cc-finder/Local/cc", isDirectory: true)
    }

    public enum Location: Sendable { case local, iCloud, custom }

    public var location: Location {
        switch root.path {
        case Self.defaultURL.path: .local
        case Self.iCloudURL.path: .iCloud
        default: .custom
        }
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
        try prepare()
        Self.preferences.set(root.path, forKey: Self.folderKey)
    }

    static func checkCloudDrive(at drive: URL, hasIdentity: Bool) throws {
        var info = stat()
        if stat(drive.path, &info) != 0 {
            let code = errno
            if code == EPERM || code == EACCES { throw CCBoxError.cloudAccessDenied }
            if code != ENOENT && code != ENOTDIR { throw CCBoxError.cloudUnavailable }
            throw CCBoxError.cloudMissing
        }
        guard info.st_mode & S_IFMT == S_IFDIR else { throw CCBoxError.cloudMissing }
        // A restricted caller can lack an identity even when Finder can use iCloud Drive.
        guard hasIdentity else { throw CCBoxError.cloudUnavailable }
    }

    private func validateRoot(createIfMissing: Bool) throws {
        // A saved folder or an override must not expose the old app's private database to agent tools.
        let home = files.homeDirectoryForCurrentUser
        try validateLocation(in: home, createIfMissing: createIfMissing)
        let support = files.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? home.appendingPathComponent("Library/Application Support")
        let path = root.resolvingSymlinksInPath().path
        let legacy = support.appendingPathComponent("cc").resolvingSymlinksInPath().path
        guard path != legacy, !path.hasPrefix(legacy + "/"), !legacy.hasPrefix(path + "/") else {
            throw CCBoxError(code: "invalid_box", message: "Choose a folder outside the old cc: storage directory.")
        }
        let library = support.appendingPathComponent("cc-finder").resolvingSymlinksInPath().path
        guard path == Self.previousLocalURL.resolvingSymlinksInPath().path ||
            (path != library && !path.hasPrefix(library + "/") && !library.hasPrefix(path + "/")) else {
            throw CCBoxError(code: "invalid_box", message: "Choose a folder outside the local Finder aliases.")
        }
        let excluded = [home, home.appendingPathComponent("Documents"), home.appendingPathComponent("Library")]
        guard root.isFileURL, root.path != "/", !excluded.contains(where: { $0.path == root.path }) else {
            throw CCBoxError(code: "invalid_box", message: "Choose a dedicated folder for cc:.")
        }
        if location == .iCloud {
            try Self.checkCloudDrive(at: root.deletingLastPathComponent(), hasIdentity: files.ubiquityIdentityToken != nil)
        }
        if createIfMissing, !files.fileExists(atPath: root.path) {
            try files.createDirectory(at: root, withIntermediateDirectories: location != .local, attributes: [.posixPermissions: 0o700])
        }
        // Checking the directory type must not fetch extended attributes or follow a final symlink.
        var entry = stat()
        guard lstat(root.path, &entry) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        guard (entry.st_mode & S_IFMT) == S_IFDIR else {
            throw CCBoxError(code: "invalid_box", message: "Choose a folder, not a file or symbolic link.")
        }
    }

    func validateLocation(in home: URL, createIfMissing: Bool) throws {
        let entry = Self.finderURL(in: home)
        if root.path == entry.appendingPathComponent(".local").path {
            try Self.checkFinderFolder(in: home, createIfMissing: createIfMissing)
            return
        }
        // Selecting the entry or one of its links as storage would form a loop.
        for (candidate, parent) in [(root, entry), (root.resolvingSymlinksInPath(), entry.resolvingSymlinksInPath())] {
            let path = candidate.path.lowercased()
            let base = parent.path.lowercased()
            guard path != base, !path.hasPrefix(base + "/") else {
                throw CCBoxError(code: "invalid_box", message: "Choose On This Mac or a folder outside ~/cc.")
            }
        }
    }

    public func prepare(createIfMissing: Bool = true) throws {
        do {
            try prepareFolders(createIfMissing: createIfMissing)
        } catch where location == .iCloud && CCBoxError.isAccessDenied(error) {
            throw CCBoxError.cloudAccessDenied
        }
    }

    private func prepareFolders(createIfMissing: Bool) throws {
        try validateRoot(createIfMissing: createIfMissing)
        for name in [Self.inboxName, Folder.pinned.rawValue] {
            let url = root.appendingPathComponent(name, isDirectory: true)
            // A name collision must leave the existing entry and the rest of the box usable.
            if mkdir(url.path, 0o700) != 0, errno != EEXIST {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
        }
        _ = try directory(nil)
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
            return try metadata(url, id: id)
        }
    }

    public func get(_ name: String) throws -> Item {
        let url = try child(name)
        do {
            guard let item = try metadata(url, id: name) else {
                throw CCBoxError(code: "unsafe_path", message: "Choose a regular file or folder in cc:.")
            }
            try validateTransferTree(url)
            return item
        } catch let error as CocoaError where error.code == .fileNoSuchFile || error.code == .fileReadNoSuchFile {
            throw CCBoxError(code: "not_found", message: "The file or folder does not exist.")
        }
    }

    public func add(_ source: URL, to folder: Folder? = nil, replacing name: String? = nil) throws -> Item {
        let id = name ?? Self.id(source.lastPathComponent, in: folder)
        let sourcePath = source.resolvingSymlinksInPath().path
        let rootPath = root.resolvingSymlinksInPath().path
        guard sourcePath != "/", sourcePath != rootPath, !rootPath.hasPrefix(sourcePath + "/"),
              !sourcePath.hasPrefix(rootPath + "/") else {
            throw CCBoxError(code: "overlap", message: "Choose an original outside the cc: folder.")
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
            throw CCBoxError(code: "invalid_input", message: "Provide text and a valid filename.")
        }
        let id = Self.id(title.hasSuffix(".txt") ? title : title + ".txt", in: folder)
        return try publish(id: id, replacing: false) { try Data(text.utf8).write(to: $0, options: .withoutOverwriting) }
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

    public func directory(_ folder: Folder?) throws -> URL {
        let name = folder?.rawValue ?? Self.inboxName
        let url = root.appendingPathComponent(name, isDirectory: true)
        // Older tools can still access an existing Snippets folder, but never recreate it.
        var directory = stat()
        let result = lstat(url.path, &directory)
        if result != 0, errno == EPERM || errno == EACCES, location == .iCloud {
            throw CCBoxError.cloudAccessDenied
        }
        guard result == 0, (directory.st_mode & S_IFMT) == S_IFDIR else {
            throw CCBoxError(code: "folder_conflict", message: "Check \(name) in Finder. It must be a folder, not a link or file.")
        }
        return url
    }

    private func child(_ id: String) throws -> URL {
        let parts = id.components(separatedBy: "/")
        let folder = parts.count == 2 ? Folder(rawValue: parts[0]) : nil
        guard parts.count == 1 || folder != nil, let name = parts.last, Self.isName(name) else {
            throw CCBoxError(code: "invalid_name", message: "Use an item ID from cc-box list.")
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
            throw CCBoxError(code: "unsafe_path", message: "The copy must be a regular file or folder.")
        }
        if replacing {
            let current = try get(id)
            guard current.kind == newItem.kind else {
                throw CCBoxError(code: "kind_mismatch", message: "Replace a file with a file or a folder with a folder.")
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
                    throw CCBoxError(code: "restore_failed", message: "The previous version remains at \(staged.path).")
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
                throw CCBoxError(code: "already_exists", message: "\(target.lastPathComponent) already exists in cc:.")
            }
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }
}
