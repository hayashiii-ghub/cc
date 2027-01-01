import CCCore
import Foundation

enum AICategory: String, CaseIterable, Sendable {
    case instructions = "Instructions"
    case memories = "Memories"
    case skills = "Skills"
}

struct FolderLayout: Codable, Equatable, Sendable {
    struct Link: Codable, Equatable, Identifiable, Sendable {
        let url: URL
        var name: String
        var id: String { url.path }
    }

    var pinned = true
    var ai = false
    var links: [Link] = []

    var roles: [BoxFolderIcon.Role] {
        [.inbox] + (pinned ? [.pinned] : []) + (ai ? [.ai] : [])
    }

    private static let reserved = Set(["inbox", "pinned", "ai"])

    mutating func addLink(to url: URL) {
        let base = url.lastPathComponent
        let taken = Self.reserved.union(links.map { $0.name.lowercased() })
        var name = base
        var suffix = 2
        while taken.contains(name.lowercased()) {
            name = "\(base) \(suffix)"
            suffix += 1
        }
        links.append(Link(url: url.standardizedFileURL.resolvingSymlinksInPath(), name: name))
    }

    func validate() throws {
        var names = Self.reserved
        var paths = Set<String>()
        for link in links {
            let name = link.name
            guard link.url.isFileURL, !name.isEmpty, !name.hasPrefix("."), !name.contains("/"),
                  !name.contains(":"), name.rangeOfCharacter(from: .controlCharacters) == nil,
                  name == name.trimmingCharacters(in: .whitespacesAndNewlines),
                  names.insert(name.lowercased()).inserted else {
                throw CCBoxError(code: "invalid_link", message: "Choose a different folder name.")
            }
            guard paths.insert(link.id).inserted else {
                throw CCBoxError(code: "duplicate_link", message: "This folder is already linked.")
            }
        }
    }
}

struct FinderLibrary: Sendable {
    let home: URL
    private var files: FileManager { .default }
    private var base: URL { home.appendingPathComponent("Library/Application Support/cc-finder") }
    var ai: URL { base.appendingPathComponent("AI", isDirectory: true) }
    // Finder favorites track this directory. Keep its identity when switching storage.
    var entry: URL { CCBox.finderURL(in: home) }

    // A conflicting or missing entry must not redirect a menu click away from its verified folder.
    func pointsToFolder(_ name: String, target: URL) -> Bool {
        let item = entry.appendingPathComponent(name, isDirectory: false)
        if let path = try? destination(of: item) { return path == target.path }
        return (try? verifyAliasIfPresent(item, target: target)) == true
    }

    init(home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        self.home = home
    }

    func folderAlias(to folder: URL, in parent: URL) -> URL? {
        let link = parent.appendingPathComponent(folder.lastPathComponent, isDirectory: false)
        var info = stat()
        guard link.path != folder.path,
              lstat(parent.path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR,
              (try? verifyAliasIfPresent(link, target: folder)) == true else { return nil }
        return link
    }

    private static let instructionFiles = ["AGENTS.md", "CLAUDE.md", "GEMINI.md"]
    private var instructions: URL { base.appendingPathComponent("Sources/Instructions") }

    func prepareEntry(storage: CCBox, showAI: Bool = false) throws {
        try apply(FolderLayout(ai: showAI), storage: storage)
    }

    func apply(_ layout: FolderLayout, storage: CCBox, replacing previous: FolderLayout? = nil,
               onAIConflict: ((CCBoxError) -> Void)? = nil) throws {
        try layout.validate()
        try previous?.validate()
        try edit { edits in
            try prepareEntry(storage: storage, pinned: layout.pinned, edits: edits)
            do {
                try setAIVisible(layout.ai, edits: edits)
            } catch let error as CCBoxError where error.code == "alias_conflict" {
                // Only ordinary Finder access can proceed without the optional AI shortcut.
                guard previous == nil, let onAIConflict else { throw error }
                onAIConflict(error)
            }
            try updateLinks(layout, previous: previous, edits: edits)
        }
    }

    private func updateLinks(_ layout: FolderLayout, previous: FolderLayout?, edits: Edits) throws {
        for link in previous?.links ?? [] where !layout.links.contains(link) {
            try withdraw(entry.appendingPathComponent(link.name), target: link.url, allowMissingTarget: true, edits: edits)
        }
        for link in layout.links {
            let destination = entry.appendingPathComponent(link.name)
            let adding = previous.map { !$0.links.contains(link) } ?? false
            if !adding {
                // An offline or renamed destination must not prevent access to Inbox.
                var info = stat()
                if lstat(destination.path, &info) == 0 || !files.fileExists(atPath: link.url.path) { continue }
            }
            let target = link.url.resolvingSymlinksInPath()
            let root = entry.resolvingSymlinksInPath().path
            var directory: ObjCBool = false
            guard target.path != root, !target.path.hasPrefix(root + "/"),
                  files.fileExists(atPath: target.path, isDirectory: &directory), directory.boolValue else {
                if adding { throw CCBoxError(code: "invalid_folder", message: "Choose an existing folder outside cc.") }
                continue
            }
            if adding, try verifyAliasIfPresent(destination, target: target) { throw conflict(destination) }
            try alias(target, at: destination, edits: edits)
        }
    }

    private func prepareEntry(storage: CCBox, replacing old: CCBox? = nil, pinned: Bool, edits: Edits) throws {
        try CCBox.checkFinderFolder(in: home, createIfMissing: true)
        for name in [CCBox.inboxName, CCBox.Folder.pinned.rawValue] {
            let visible = name == CCBox.inboxName || pinned
            let link = entry.appendingPathComponent(name, isDirectory: false)
            let target = storage.root.appendingPathComponent(name, isDirectory: true)
            let previous = old?.root.appendingPathComponent(name, isDirectory: true)
            if visible {
                var info = stat()
                guard lstat(target.path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR else {
                    throw conflict(target)
                }
            }

            // Match the recorded path even when the old disk is offline. Never follow
            // or remove a file, a real folder or a link pointing somewhere else.
            if let current = try destination(of: link) {
                if current == target.path, visible { continue }
                guard current == (previous ?? target).path else { throw conflict(link) }
                try stageRemoval(link, edits: edits)
            }
            if visible {
                try files.createSymbolicLink(atPath: link.path, withDestinationPath: target.path)
                edits.createdLinks.append((link, target))
            }
        }
    }

    private func destination(of link: URL) throws -> String? {
        var info = stat()
        guard lstat(link.path, &info) == 0 else {
            if errno == ENOENT { return nil }
            throw conflict(link)
        }
        guard info.st_mode & S_IFMT == S_IFLNK else { throw conflict(link) }
        return try files.destinationOfSymbolicLink(atPath: link.path)
    }

    func switchLocation(from old: CCBox, to new: CCBox, categories: Set<AICategory>, projects: [URL],
                        layout: FolderLayout? = nil, save: () throws -> Void) throws {
        try layout?.validate()
        try new.prepare()
        try edit { edits in
            try prepareEntry(storage: new, replacing: old, pinned: layout?.pinned ?? true, edits: edits)
            try configure(categories, projects: projects, layout: layout, edits: edits)
            try save()
        }
    }

    func show(_ categories: Set<AICategory>, in box: CCBox, projects: [URL], previousProjects: [URL] = [],
              layout: FolderLayout? = nil) throws {
        try layout?.validate()
        var names = Set<String>()
        for project in projects {
            let name = project.lastPathComponent
            guard names.insert(name.folding(options: .caseInsensitive, locale: nil)).inserted else {
                throw CCBoxError(code: "project_conflict", message: "A project named \(name) is already in AI. Remove it first or choose a different name.")
            }
            if !previousProjects.contains(where: { $0.path == project.path }) {
                let urls = Self.instructionFiles.map { project.appendingPathComponent($0) }
                guard isAllowed(project), urls.contains(where: isInstruction) else {
                    throw CCBoxError(code: "invalid_project", message: "Choose a project in your home folder with an instructions file.")
                }
            }
        }
        try box.prepare()
        try edit { edits in
            try prepareEntry(storage: box, pinned: layout?.pinned ?? true, edits: edits)
            for project in previousProjects where !projects.contains(where: { $0.path == project.path }) {
                let folder = instructions.appendingPathComponent("Projects").appendingPathComponent(project.lastPathComponent)
                try localDirectory(folder)
                for name in Self.instructionFiles {
                    try withdraw(folder.appendingPathComponent(name), target: project.appendingPathComponent(name),
                                 allowMissingTarget: true, edits: edits)
                }
                edits.emptyFolders.append(folder)
            }
            try configure(categories, projects: projects, layout: layout, edits: edits)
        }
    }

    private func configure(_ categories: Set<AICategory>, projects: [URL], layout: FolderLayout?, edits: Edits) throws {
        try localDirectory(ai)
        for category in AICategory.allCases {
            let folder = base.appendingPathComponent("Sources").appendingPathComponent(category.rawValue)
            let link = ai.appendingPathComponent(category.rawValue)
            if categories.contains(category) {
                try localDirectory(folder)
                try populate(category, folder: folder, projects: projects, edits: edits)
                try alias(folder, at: link, edits: edits)
            } else {
                try withdraw(link, target: folder, edits: edits)
            }
        }
        try setAIVisible(layout?.ai ?? !categories.isEmpty, edits: edits)
        if let layout { try updateLinks(layout, previous: nil, edits: edits) }
    }

    private func setAIVisible(_ visible: Bool, edits: Edits) throws {
        let shortcut = entry.appendingPathComponent("AI")
        if visible {
            try localDirectory(ai)
            try alias(ai, at: shortcut, edits: edits)
        } else {
            try withdraw(shortcut, target: ai, allowMissingTarget: true, edits: edits)
        }
    }

    private func isAllowed(_ url: URL) -> Bool {
        let path = url.resolvingSymlinksInPath().path
        let excluded = base.resolvingSymlinksInPath().path
        return path.hasPrefix(home.resolvingSymlinksInPath().path + "/") &&
            path != excluded && !path.hasPrefix(excluded + "/")
    }

    private func isInstruction(_ url: URL) -> Bool {
        guard isAllowed(url),
              let values = try? url.resolvingSymlinksInPath().resourceValues(forKeys: [.isRegularFileKey, .isAliasFileKey])
        else { return false }
        return values.isRegularFile == true && values.isAliasFile != true
    }

    private func populate(_ category: AICategory, folder: URL, projects: [URL], edits: Edits) throws {
        func add(_ original: URL, as name: String) throws {
            guard files.fileExists(atPath: original.path), isAllowed(original) else { return }
            let destination = folder.appendingPathComponent(name)
            try localDirectory(destination.deletingLastPathComponent())
            try alias(original.resolvingSymlinksInPath(), at: destination, edits: edits)
        }
        switch category {
        case .instructions:
            try add(home.appendingPathComponent(".codex/AGENTS.md"), as: "Global/AGENTS.md")
            try add(home.appendingPathComponent(".claude/CLAUDE.md"), as: "Global/CLAUDE.md")
            try add(home.appendingPathComponent(".gemini/GEMINI.md"), as: "Global/GEMINI.md")
            for project in projects {
                let group = "Projects/" + project.lastPathComponent
                let destination = folder.appendingPathComponent(group)
                try localDirectory(destination)
                for name in Self.instructionFiles {
                    let source = project.appendingPathComponent(name)
                    if isInstruction(source) {
                        try add(source, as: group + "/" + name)
                    } else {
                        // A previous project with the same name may have published a different set of files.
                        try verifyAliasIfPresent(destination.appendingPathComponent(name), target: source, allowMissingTarget: true)
                    }
                }
            }
        case .memories:
            try add(home.appendingPathComponent(".codex/memories/memory_summary.md"), as: "Codex/Summary")
            try add(home.appendingPathComponent(".codex/memories/MEMORY.md"), as: "Codex/Details")
            let claude = home.appendingPathComponent(".claude/projects")
            if files.fileExists(atPath: claude.path) {
                for project in try files.contentsOfDirectory(at: claude, includingPropertiesForKeys: nil, options: .skipsHiddenFiles) {
                    try add(project.appendingPathComponent("memory"), as: "Claude Code/" + project.lastPathComponent)
                }
            }
        case .skills:
            for (name, path) in [("Codex", ".codex/skills"), ("Claude Code", ".claude/skills"),
                                 ("Grok Build", ".grok/skills"), ("Antigravity", ".gemini/config/skills")] {
                try add(home.appendingPathComponent(path), as: name)
            }
        }
    }

    // No directory underneath the local library may redirect writes into an AI tool's original files.
    private func localDirectory(_ directory: URL) throws {
        let support = home.appendingPathComponent("Library/Application Support")
        guard directory.standardizedFileURL.path.hasPrefix(support.path + "/") else { throw conflict(directory) }
        var current = support
        for part in directory.pathComponents.dropFirst(support.pathComponents.count) {
            current.appendPathComponent(part)
            if mkdir(current.path, 0o700) != 0 && errno != EEXIST { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
            guard try files.attributesOfItem(atPath: current.path)[.type] as? FileAttributeType == .typeDirectory else {
                throw conflict(current)
            }
        }
    }

    private func conflict(_ url: URL) -> CCBoxError {
        CCBoxError(code: "alias_conflict", message: "Check \(url.lastPathComponent) in Finder. Existing files and links are never replaced.")
    }

    @discardableResult
    private func verifyAliasIfPresent(_ link: URL, target: URL, allowMissingTarget: Bool = false) throws -> Bool {
        var item = stat()
        if lstat(link.path, &item) != 0 {
            if errno == ENOENT { return false }
            throw conflict(link)
        }
        guard item.st_mode & S_IFMT == S_IFREG,
              try link.resourceValues(forKeys: [.isAliasFileKey]).isAliasFile == true
        else { throw conflict(link) }
        if let resolved = try? URL(resolvingAliasFileAt: link, options: [.withoutUI, .withoutMounting]) {
            guard resolved.resolvingSymlinksInPath().path == target.resolvingSymlinksInPath().path else { throw conflict(link) }
            return true
        }
        // A broken project alias can still identify its source without opening or recreating the original.
        guard allowMissingTarget, !files.fileExists(atPath: target.path),
              let bookmark = try? URL.bookmarkData(withContentsOf: link),
              let path = URL.resourceValues(forKeys: [.pathKey], fromBookmarkData: bookmark)?.path
        else { throw conflict(link) }
        let original = URL(fileURLWithPath: path)
        guard original.lastPathComponent == target.lastPathComponent,
              original.deletingLastPathComponent().resolvingSymlinksInPath().path ==
                target.deletingLastPathComponent().resolvingSymlinksInPath().path else { throw conflict(link) }
        return true
    }

    // Folder switches and multi-file projects must either publish all their aliases or restore the previous set.
    private final class Edits {
        var created: [(link: URL, target: URL)] = []
        var createdLinks: [(link: URL, target: URL)] = []
        var withdrawn: [(link: URL, staged: URL)] = []
        var emptyFolders: [URL] = []
    }

    private static let editLock = NSLock()

    private func edit(_ operation: (Edits) throws -> Void) throws {
        Self.editLock.lock()
        defer { Self.editLock.unlock() }
        try Task.checkCancellation()
        let edits = Edits()
        do {
            try operation(edits)
        } catch {
            for item in edits.createdLinks.reversed() where (try? destination(of: item.link)) == item.target.path {
                unlink(item.link.path)
            }
            for item in edits.created.reversed() where (try? verifyAliasIfPresent(item.link, target: item.target)) == true {
                unlink(item.link.path)
            }
            for item in edits.withdrawn.reversed() {
                try files.moveItem(at: item.staged, to: item.link)
            }
            throw error
        }
        for item in edits.withdrawn { unlink(item.staged.path) }
        for folder in edits.emptyFolders { rmdir(folder.path) }
    }

    private func alias(_ original: URL, at link: URL, edits: Edits) throws {
        if try verifyAliasIfPresent(link, target: original) { return }
        let bookmark = try original.bookmarkData(options: .suitableForBookmarkFile, includingResourceValuesForKeys: nil, relativeTo: nil)
        let staged = link.deletingLastPathComponent().appendingPathComponent(".cc-" + UUID().uuidString)
        try URL.writeBookmarkData(bookmark, to: staged)
        defer { unlink(staged.path) }
        try files.moveItem(at: staged, to: link)
        edits.created.append((link, original))
    }

    private func withdraw(_ link: URL, target: URL, allowMissingTarget: Bool = false, edits: Edits) throws {
        guard try verifyAliasIfPresent(link, target: target, allowMissingTarget: allowMissingTarget) else { return }
        try stageRemoval(link, edits: edits)
    }

    private func stageRemoval(_ link: URL, edits: Edits) throws {
        let staged = link.deletingLastPathComponent().appendingPathComponent(".cc-" + UUID().uuidString)
        try files.moveItem(at: link, to: staged)
        edits.withdrawn.append((link, staged))
    }
}
