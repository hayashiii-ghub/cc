import AppKit
import CCCore

@MainActor
final class InboxWindow: NSObject {
    enum Destination: Equatable {
        case item(String)
        case directory(URL)

        static func resuming(_ url: URL, entry: URL, box: CCBox, ai: URL, layout: FolderLayout) -> Self {
            // Opening the resolved iCloud path directly exposes the storage folders in column view.
            let path = url.standardizedFileURL.path
            let pinned = CCBox.Folder.pinned.rawValue
            var items = [(CCBox.inboxName, box.inbox)]
            if layout.pinned { items.append((pinned, box.root.appendingPathComponent(pinned))) }
            if layout.ai { items.append(("AI", ai)) }
            items += layout.links.map { ($0.name, $0.url) }
            for (name, target) in items {
                if path == target.standardizedFileURL.path || path == entry.appendingPathComponent(name).path {
                    return .item(name)
                }
            }
            return .directory(url)
        }
    }

    struct Location: Codable, Equatable {
        private let storage: URL
        private let entry: URL
        private let roots: [URL]

        init(entry: URL, box: CCBox, ai: URL, layout: FolderLayout = FolderLayout()) {
            storage = box.root
            self.entry = entry.standardizedFileURL
            // Finder can report the path through a link or its target. A different
            // folder under ~/cc (including inactive .local storage) is not ours.
            let paths = [ai, box.inbox, entry.appendingPathComponent(CCBox.inboxName),
                         entry.appendingPathComponent(CCBox.Folder.pinned.rawValue)]
                + CCBox.Folder.allCases.map { box.root.appendingPathComponent($0.rawValue) }
            let aliases = layout.links.flatMap { [$0.url, entry.appendingPathComponent($0.name)] }
            let aiEntry = layout.ai ? [entry.appendingPathComponent("AI")] : []
            roots = (paths + aliases + aiEntry).map { $0.standardizedFileURL }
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
        var selection: Task<Void, Never>?
    }

    private struct State {
        let window: Window
        let target: String
        let directory: URL
        let frame: CGRect
        let isFront: Bool
        let isLocal: Bool
    }

    // Finder outlives cc: during app updates. Window numbers alone are unsafe after Finder relaunches.
    private struct Session: Codable {
        let pid: pid_t
        let launch: UInt64
        let locations: [Int32: Location]
    }

    private let defaults: UserDefaults
    private let runScript: (String) throws -> NSAppleEventDescriptor
    private let runningFinder: () -> NSRunningApplication?
    private let processStart: (pid_t) -> UInt64?
    private let activate: (NSRunningApplication) -> Void
    private let desktopWindows: @MainActor () -> [Int32]?
    private let allWindows: @MainActor () -> [Int32]?
    private let sessionKey = "cc.finderWindowSession"
    private let frameKey = "cc.inboxWindowBounds"
    private var owned: Window? {
        didSet {
            if oldValue?.id != owned?.id {
                oldValue?.selection?.cancel()
                lastHere = nil
            }
            if oldValue?.id != owned?.id || oldValue?.location != owned?.location { saveSession() }
        }
    }
    private var lastHere: Int32?

    init(defaults: UserDefaults = .standard,
         runningFinder: @escaping () -> NSRunningApplication? = {
             NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first
         },
         processStart: ((pid_t) -> UInt64?)? = nil,
         activate: @escaping (NSRunningApplication) -> Void = { $0.activate(options: []) },
         desktopWindows: (@MainActor () -> [Int32]?)? = nil,
         allWindows: @escaping @MainActor () -> [Int32]? = {
             NSWindow.windowNumbers(options: [.allApplications, .allSpaces])?.map(\.int32Value)
         },
         runScript: ((String) throws -> NSAppleEventDescriptor)? = nil) {
        self.defaults = defaults
        self.runningFinder = runningFinder
        self.processStart = processStart ?? Self.startTime
        self.activate = activate
        self.desktopWindows = desktopWindows ?? Self.currentDesktop
        self.allWindows = allWindows
        self.runScript = runScript ?? Self.execute
        super.init()
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(desktopChanged), name: NSWorkspace.activeSpaceDidChangeNotification, object: nil
        )
        guard let data = defaults.data(forKey: sessionKey),
              let session = try? PropertyListDecoder().decode(Session.self, from: data),
              let app = runningFinder(), app.processIdentifier == session.pid,
              self.processStart(session.pid) == session.launch else { return }
        // Prefer the active Desktop and never claim an unrelated Finder window.
        let candidates = (self.desktopWindows() ?? []) + (allWindows() ?? []) + session.locations.keys.sorted(by: >)
        if let id = candidates.first(where: { session.locations[$0] != nil }), let location = session.locations[id] {
            owned = Window(id: id, finder: app, location: location, previous: nil)
        }
    }

    @objc private func desktopChanged() { lastHere = nil }

    // NSRunningApplication.launchDate can be nil for Finder.
    private static func startTime(_ pid: pid_t) -> UInt64? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout.size(ofValue: info))
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size, info.pbi_start_tvsec > 0 else { return nil }
        return info.pbi_start_tvsec * 1_000_000 + info.pbi_start_tvusec
    }

    private func saveSession() {
        guard let window = owned, !window.finder.isTerminated,
              let launch = processStart(window.finder.processIdentifier) else {
            defaults.removeObject(forKey: sessionKey)
            return
        }
        let session = Session(pid: window.finder.processIdentifier, launch: launch, locations: [window.id: window.location])
        defaults.set(try? PropertyListEncoder().encode(session), forKey: sessionKey)
    }

    private static func currentDesktop() -> [Int32]? {
        // Check WindowServer as well before treating an omitted window as belonging to another Space.
        guard let numbers = NSWindow.windowNumbers(options: [.allApplications]) else { return nil }
        let ids = numbers.map(\.int32Value)
        let listed = Set(ids)
        let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]]
        let extra = windows?.compactMap { $0[kCGWindowNumber as String] as? Int32 }.filter { !listed.contains($0) }
        return ids + (extra ?? [])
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

    private func bounds(preferred: CGRect? = nil) -> CGRect {
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        // Finder measures y downwards from the top of the primary screen, including for other monitors.
        let screens = NSScreen.screens.map { screen -> CGRect in
            let frame = screen.visibleFrame
            return CGRect(x: frame.minX, y: top - frame.maxY, width: frame.width, height: frame.height)
        }
        let saved = defaults.string(forKey: frameKey).map(NSRectFromString)
        return Self.placement(saved: preferred ?? saved, visible: screens)
    }

    private static func execute(_ source: String) throws -> NSAppleEventDescriptor {
        let script = NSAppleScript(source: """
        tell application "Finder"
            \(source)
        end tell
        """)
        var error: NSDictionary?
        guard let result = script?.executeAndReturnError(&error), error == nil else {
            throw CCBoxError(code: "finder", message: error?[NSAppleScript.errorMessage] as? String
                             ?? "Could not open the cc: window in Finder.")
        }
        return result
    }

    private func quoted(_ text: String) -> String {
        "\"" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    private func isHere(_ id: Int32) -> Bool {
        guard let ids = desktopWindows() else { return false }
        if ids.contains(id) { return true }
        return lastHere == id && allWindows()?.contains(id) == false
    }

    private func focus(_ window: Window) {
        // Finder’s AppleScript “activate” raises every Finder window above the previous app.
        if !window.finder.isActive, isHere(window.id) { activate(window.finder) }
    }

    private func restoreFocus(_ app: NSRunningApplication) {
        // The previous app may have moved to another Space while Finder was open.
        guard !app.isTerminated,
              let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]],
              windows.contains(where: {
                  $0[kCGWindowOwnerPID as String] as? pid_t == app.processIdentifier &&
                  $0[kCGWindowLayer as String] as? Int == 0
              }) else { return }
        activate(app)
    }

    // Never adopt an existing Finder window, even if the user opened exactly the same folder.
    private func existing(for box: CCBox) throws -> State? {
        guard let window = owned, !window.finder.isTerminated else { owned = nil; return nil }
        guard let ids = desktopWindows() else {
            throw CCBoxError(code: "finder", message: "Could not identify the windows on this desktop.")
        }
        var local = ids.contains(window.id)
        // Minimized windows disappear from both lists until Finder restores them.
        if !local, lastHere == window.id {
            guard let all = allWindows() else {
                throw CCBoxError(code: "finder", message: "Could not identify the windows on other desktops.")
            }
            local = !all.contains(window.id)
        }
        let info = try runScript("""
        if not (exists Finder window id \(window.id)) then return {}
        set w to Finder window id \(window.id)
        return {URL of (target of w), bounds of w, frontmost and not (collapsed of w) and (id of front Finder window is \(window.id))}
        """)
        if info.numberOfItems == 0 { owned = nil; return nil }
        let incomplete = CCBoxError(code: "finder", message: "Finder is still updating the cc: window. Try again.")
        guard let target = info.atIndex(1)?.stringValue, let url = URL(string: target) else { throw incomplete }
        guard url.isFileURL, window.location.contains(url, for: box) else { owned = nil; return nil }
        guard let frame = info.atIndex(2), frame.numberOfItems == 4 else { throw incomplete }
        let edges = (1...4).compactMap { frame.atIndex($0).map { Int($0.int32Value) } }
        guard edges.count == 4 else { throw incomplete }
        let rect = CGRect(x: edges[0], y: edges[1], width: edges[2] - edges[0], height: edges[3] - edges[1])
        return State(window: window, target: target, directory: url, frame: rect,
                     isFront: info.atIndex(3)?.booleanValue == true, isLocal: local)
    }

    func toggleExisting(for box: CCBox) throws -> Bool {
        guard let state = try existing(for: box), state.isLocal else { return false }
        var window = state.window
        let close = state.isFront
        let previous = NSWorkspace.shared.frontmostApplication
        let operation = close ? """
        if not frontmost or (id of front Finder window is not \(window.id)) then return false
        close w
        """ : """
        if collapsed of w then set collapsed of w to false
        set index of w to 1
        """
        guard !window.finder.isTerminated, isHere(window.id), try runScript("""
        if not (exists Finder window id \(window.id)) then return false
        set w to Finder window id \(window.id)
        if URL of (target of w) is not \(quoted(state.target)) then return false
        \(operation)
        return true
        """).booleanValue else { return true }
        defaults.set(NSStringFromRect(state.frame), forKey: frameKey)
        if close {
            owned = nil
            if window.finder.isActive, let previous = window.previous { restoreFocus(previous) }
        } else {
            lastHere = window.id
            if previous != window.finder {
                window.previous = previous
                owned = window
            }
            focus(window)
        }
        return true
    }

    func open(entry: URL, box: CCBox, ai: URL, layout: FolderLayout = FolderLayout(),
              destination requested: Destination? = nil) throws {
        let previous = NSWorkspace.shared.frontmostApplication
        let location = Location(entry: entry, box: box, ai: ai, layout: layout)
        var state = try existing(for: box)
        if let current = state, !location.contains(current.directory, for: box) {
            owned = nil
            state = nil
        }
        let remote = state?.isLocal == false ? state : nil
        let destination = requested ?? remote.map {
            .resuming($0.directory, entry: entry, box: box, ai: ai, layout: layout)
        } ?? .item(CCBox.inboxName)
        let directory: URL
        switch destination {
        case .item: directory = entry
        case let .directory(url): directory = url
        }
        let base = "POSIX file \(quoted(directory.path + "/")) as alias"
        let id: Int32
        let finder: NSRunningApplication
        let frame: CGRect
        let guardTarget: String
        var returnTo = previous

        if let state, state.isLocal {
            id = state.window.id
            state.window.selection?.cancel()
            finder = state.window.finder
            frame = state.frame
            if previous == finder { returnTo = state.window.previous }
            guardTarget = """
            if URL of (target of w) is not \(quoted(state.target)) then return false
            if collapsed of w then set collapsed of w to false
            set target of w to (\(base))
            if (id of front Finder window is \(id)) then set selection to {}
            """
        } else {
            if let remote, isHere(remote.window.id) { return }
            frame = bounds(preferred: remote?.frame)
            let result = try runScript("""
            set baseFolder to \(base)
            set priorIDs to id of every Finder window
            set w to make new Finder window to baseFolder
            set winID to id of w
            if winID is in priorIDs then error "Finder reused a window."
            return winID
            """)
            id = result.int32Value
            guard id > 0, id != remote?.window.id, let app = runningFinder() else {
                throw CCBoxError(code: "finder", message: "Could not identify the new Finder window.")
            }
            finder = app
            if previous == finder { returnTo = nil }
            guardTarget = "if (target of w as alias) is not (\(base)) then return false"
        }

        let lookup = """
        if not (exists Finder window id \(id)) then return false
        set w to Finder window id \(id)
        """
        guard !finder.isTerminated else { return }
        let window = Window(id: id, finder: finder, location: location, previous: returnTo)
        if state == nil { owned = window }
        // Keep the original until the replacement is ready on this Space. Roll back only
        // the newly created window, and only if the user hasn't navigated away in it.
        defer {
            if remote != nil, owned?.id != id, !finder.isTerminated {
                _ = try? runScript("""
                \(lookup)
                if (target of w as alias) is not (\(base)) then return false
                close w
                return true
                """)
            }
        }
        guard isHere(id) else { return }
        guard try runScript("""
        \(lookup)
        \(guardTarget)
        set current view of w to column view
        set toolbar visible of w to true
        set sidebar width of w to 0
        set bounds of w to {\(Int(frame.minX)), \(Int(frame.minY)), \(Int(frame.maxX)), \(Int(frame.maxY))}
        set index of w to 1
        return true
        """).booleanValue else { return }
        if let remote {
            let oldID = remote.window.id
            guard !remote.window.finder.isTerminated, remote.window.finder == finder,
                  let ids = desktopWindows(), ids.contains(id), !ids.contains(oldID),
                  try runScript("""
                  \(lookup)
                  if (target of w as alias) is not (\(base)) then return false
                  if not (exists Finder window id \(oldID)) then return true
                  set originalWindow to Finder window id \(oldID)
                  if URL of (target of originalWindow) is not \(quoted(remote.target)) then return false
                  close originalWindow
                  return true
                  """).booleanValue else { return }
        }
        owned = window
        lastHere = id
        focus(window)

        guard case let .item(name) = destination else { return }
        // Finder rebuilds its columns asynchronously. Its selection command always acts on the front window.
        owned?.selection = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled, !finder.isTerminated, let self, owned?.id == id,
                  desktopWindows()?.contains(id) == true else { return }
            do {
                _ = try runScript("""
                \(lookup)
                if (target of w as alias) is not (\(base)) then return false
                if not frontmost or (id of front Finder window is not \(id)) then return false
                if (count of selection) is not 0 then return false
                set entryItem to item \(quoted(name)) of (target of w)
                set selection to {entryItem}
                return true
                """)
            } catch {
                NSApp.presentError(FinderAlert.error(error, title: "Couldn’t select \(name) in Finder"))
            }
        }
    }
}
