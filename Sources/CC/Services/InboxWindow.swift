import AppKit
import CCCore

@MainActor
final class InboxWindow {
    struct Location {
        private let storage: URL
        private let entry: URL
        private let roots: [URL]

        init(entry: URL, box: CCBox, ai: URL, linked: [URL] = []) {
            storage = box.root
            self.entry = entry.standardizedFileURL
            // Finder can report the path through a link or its target. A different
            // folder under ~/cc (including inactive .local storage) is not ours.
            let paths = [ai, box.inbox, entry.appendingPathComponent(CCBox.inboxName),
                         entry.appendingPathComponent(CCBox.Folder.pinned.rawValue)]
                + CCBox.Folder.allCases.map { box.root.appendingPathComponent($0.rawValue) }
            roots = (paths + linked).map { $0.standardizedFileURL }
        }

        func contains(_ directory: URL, for box: CCBox) -> Bool {
            guard box.root.path == storage.path else { return false }
            let path = directory.standardizedFileURL.path
            return path == entry.path || roots.contains { path == $0.path || path.hasPrefix($0.path + "/") }
        }
    }

    private struct Window {
        let id: Int32
        let finder: NSRunningApplication
        let location: Location
        var previous: NSRunningApplication?
    }

    private let defaults: UserDefaults
    private let frameKey = "cc.inboxWindowBounds"
    private var selectionTask: Task<Void, Never>?
    private var owned: Window? {
        didSet {
            if oldValue?.id != owned?.id {
                selectionTask?.cancel()
                selectionTask = nil
            }
        }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    static func placement(saved: CGRect?, visible: [CGRect]) -> CGRect {
        guard let screen = visible.first else { return CGRect(x: 0, y: 0, width: 768, height: 480) }
        if let saved, saved.width > 0, saved.height > 0, visible.contains(where: { $0.contains(saved) }) {
            return saved
        }
        let width = min(screen.width, 768), height = min(screen.height, 480)
        return CGRect(x: (screen.midX - width / 2).rounded(), y: (screen.midY - height / 2).rounded(),
                      width: width, height: height)
    }

    private var bounds: CGRect {
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        // Finder measures y downwards from the top of the primary screen, including for other monitors.
        let screens = NSScreen.screens.map { screen -> CGRect in
            let frame = screen.visibleFrame
            return CGRect(x: frame.minX, y: top - frame.maxY, width: frame.width, height: frame.height)
        }
        let saved = defaults.string(forKey: frameKey).map(NSRectFromString)
        return Self.placement(saved: saved, visible: screens)
    }

    private func send(_ source: String) throws -> NSAppleEventDescriptor {
        let script = NSAppleScript(source: """
        tell application "Finder"
            \(source)
        end tell
        """)
        var error: NSDictionary?
        guard let result = script?.executeAndReturnError(&error), error == nil else {
            throw CCBoxError(code: "finder", message: error?[NSAppleScript.errorMessage] as? String
                             ?? "Could not open the Inbox window in Finder.")
        }
        return result
    }

    private func quoted(_ text: String) -> String {
        "\"" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    private func focus(_ finder: NSRunningApplication) {
        // Finder’s AppleScript “activate” raises every Finder window above the previous app.
        if !finder.isActive { finder.activate(options: []) }
    }

    // Never adopt an existing Finder window, even if the user opened exactly the same folder.
    func toggleExisting(for box: CCBox) throws -> Bool {
        guard var window = owned, !window.finder.isTerminated else { owned = nil; return false }
        let info = try send("""
        if not (exists Finder window id \(window.id)) then return {}
        set w to Finder window id \(window.id)
        return {URL of (target of w), bounds of w, frontmost and not (collapsed of w) and (id of front Finder window is \(window.id))}
        """)
        guard let target = info.atIndex(1)?.stringValue, let url = URL(string: target), url.isFileURL,
              window.location.contains(url, for: box), let frame = info.atIndex(2), frame.numberOfItems == 4 else {
            owned = nil
            return false
        }
        let edges = (1...4).compactMap { frame.atIndex($0).map { Int($0.int32Value) } }
        guard edges.count == 4 else { return false }
        let rect = CGRect(x: edges[0], y: edges[1], width: edges[2] - edges[0], height: edges[3] - edges[1])
        let close = info.atIndex(3)?.booleanValue == true
        let previous = NSWorkspace.shared.frontmostApplication
        let operation = close ? """
        if not frontmost or (id of front Finder window is not \(window.id)) then return false
        close w
        """ : """
        if collapsed of w then set collapsed of w to false
        set index of w to 1
        """
        guard !window.finder.isTerminated, try send("""
        if not (exists Finder window id \(window.id)) then return false
        set w to Finder window id \(window.id)
        if URL of (target of w) is not \(quoted(target)) then return false
        \(operation)
        return true
        """).booleanValue else { return true }
        defaults.set(NSStringFromRect(rect), forKey: frameKey)
        if close {
            owned = nil
            if window.finder.isActive { window.previous?.activate(options: []) }
        } else {
            if previous != window.finder {
                window.previous = previous
                owned = window
            }
            focus(window.finder)
        }
        return true
    }

    func open(entry: URL, box: CCBox, ai: URL, linked: [URL] = []) throws {
        let previous = NSWorkspace.shared.frontmostApplication
        let frame = bounds
        let base = "POSIX file \(quoted(entry.path + "/")) as alias"
        let id = try send("""
        set baseFolder to \(base)
        set priorIDs to id of every Finder window
        set w to make new Finder window to baseFolder
        set winID to id of w
        if winID is in priorIDs then error "Finder reused a window."
        return winID
        """).int32Value
        guard id > 0, let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first else {
            throw CCBoxError(code: "finder", message: "Could not identify the new Finder window.")
        }
        owned = Window(id: id, finder: finder, location: Location(entry: entry, box: box, ai: ai, linked: linked),
                       previous: previous == finder ? nil : previous)
        let check = """
        if not (exists Finder window id \(id)) then return false
        set w to Finder window id \(id)
        if (target of w as alias) is not (\(base)) then return false
        """
        guard try send("""
        \(check)
        set current view of w to column view
        set toolbar visible of w to true
        set sidebar width of w to 0
        set bounds of w to {\(Int(frame.minX)), \(Int(frame.minY)), \(Int(frame.maxX)), \(Int(frame.maxY))}
        set index of w to 1
        return true
        """).booleanValue else { owned = nil; return }
        focus(finder)

        // Finder rebuilds its columns asynchronously. Its selection command always acts on the front window.
        selectionTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled, !finder.isTerminated, let self, owned?.id == id else { return }
            do {
                _ = try send("""
                \(check)
                if not frontmost or (id of front Finder window is not \(id)) then return false
                if (count of selection) is not 0 then return false
                set entryItem to item \(quoted(CCBox.inboxName)) of (target of w)
                set selection to {entryItem}
                return true
                """)
            } catch {
                NSApp.presentError(FinderAlert.error(error, title: "Couldn’t select Inbox in Finder"))
            }
        }
    }
}
