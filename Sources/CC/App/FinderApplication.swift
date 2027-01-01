import AppKit
import CCCore
import Combine
import SwiftUI

enum FinderAlert {
    static func error(_ error: Error, title: String) -> NSError {
        let original = error as NSError
        // Keep system recovery buttons, suggestions and cancellation handling intact.
        guard original.localizedRecoveryOptions == nil, original.recoveryAttempter == nil,
              original.localizedRecoverySuggestion == nil else { return original }
        var info = original.userInfo
        info[NSLocalizedDescriptionKey] = title
        info[NSLocalizedRecoverySuggestionErrorKey] = original.localizedDescription
        return NSError(domain: original.domain, code: original.code, userInfo: info)
    }
}

@MainActor
final class MenuBarPreference: ObservableObject {
    private static let key = "showInMenuBar"
    private let defaults: UserDefaults

    @Published var isVisible: Bool {
        didSet { defaults.set(isVisible, forKey: Self.key) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        isVisible = defaults.object(forKey: Self.key) as? Bool ?? true
    }
}

@MainActor
final class FinderApplication: NSObject, NSApplicationDelegate {
    private let folder = BoxController()
    private let feedback = CopyFeedback()
    private lazy var services = FinderServices(folder: folder)
    private let tools = AgentToolsStatusController()
    private let updates = AppUpdateController()
    private let navigation = SettingsNavigation<FinderSettings.Page>()
    private let panel = FinderPanelState()
    private let menuBar = MenuBarPreference()
    private lazy var shortcuts = ShortcutController(
        preferences: ShortcutPreferences(),
        onAddFinderSelection: { [weak self] in self?.copySelection() },
        onOpenFolder: { [weak self] in self?.openInbox() }
    )
    private lazy var settings = PanelController(title: "cc:", onClose: { [weak self] in
        self?.navigation.setupStep = nil
        self?.navigation.page = nil
        self?.panel.showsSettings = false
        self?.updates.clearResult()
    }) { [unowned self] close in
        FinderSettings(panel: self.panel, folder: self.folder, tools: self.tools, updates: self.updates, navigation: self.navigation,
                       menuBar: self.menuBar, shortcuts: self.shortcuts, preferences: self.shortcuts.preferences, close: close)
    }
    private var menuBarObservation: AnyCancellable?
    private var settingsObservation: AnyCancellable?
    private var statusItem: NSStatusItem?
    private var statusMenu: StatusMenu?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let menu = NSMenu()
        menu.addItem(withTitle: "Open cc in Finder", action: #selector(openFolder), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Copy Files…", action: #selector(chooseFiles), keyEquivalent: "o").target = self
        menu.addItem(.separator())
        statusMenu = StatusMenu(appName: "cc:", helpURL: CCApplication.helpURL, menu: menu) { [weak self] in
            self?.showSettings()
        }
        menuBarObservation = menuBar.$isVisible.removeDuplicates().sink { [weak self] visible in
            self?.setMenuBarVisible(visible)
        }

        NSApp.servicesProvider = services
        folder.onCopyResult = { [weak self] result in
            guard let self else { return }
            self.feedback.play(result, on: self.statusItem?.button)
        }
        // Reading a saved location may request permission. A login launch has no visible panel.
        let center = NotificationCenter.default
        settingsObservation = center.publisher(for: NSWindow.didChangeOcclusionStateNotification)
            .merge(with: center.publisher(for: NSWindow.didBecomeKeyNotification))
            .sink { [weak self] notification in
                guard let self, let window = notification.object as? NSWindow,
                      window.delegate === self.settings else { return }
                guard self.navigation.setupStep == nil, UserDefaults.standard.bool(forKey: "didOfferInitialSetup") else { return }
                self.folder.settingsVisibilityChanged(window.occlusionState)
            }
        tools.checkAfterVersionChange()
        updates.onNeedsAttention = { [weak self] in
            self?.panel.showsSettings = true
            self?.navigation.page = .about
            self?.settings.showForUpdate()
        }
#if DEBUG
        if UserDefaults.standard.object(forKey: "SUEnableAutomaticChecks") == nil {
            updates.updater.automaticallyChecksForUpdates = false
        }
#endif
        updates.isIdleForUpdate = { [weak self] in
            guard let self, self.navigation.setupStep == nil else { return false }
            return !self.folder.isCopying && !self.tools.isWorking
        }
        updates.start()
        shortcuts.start(finderIsFrontmost: finderIsFrontmost)
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(frontmostChanged), name: NSWorkspace.didActivateApplicationNotification, object: nil
        )
        if notification.userInfo?[NSApplication.launchIsDefaultUserInfoKey] as? Bool == true,
           !LaunchAtLogin.wasLaunchedAtLogin {
            settings.show()
        }
    }

    private func setMenuBarVisible(_ visible: Bool) {
        guard visible else {
            feedback.stop()
            if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }
            statusItem = nil
            return
        }
        guard statusItem == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.autosaveName = "cc"
        item.button?.toolTip = "cc:"
        item.button?.image = MenuBarIcon.templateImage()
        item.button?.setAccessibilityLabel("cc:")
        item.button?.target = self
        item.button?.action = #selector(statusClick(_:))
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        statusItem = item
    }

    private var finderIsFrontmost: Bool {
        FinderShortcutAvailability.isEnabled(frontmostBundleIdentifier: NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
    }

    @objc private func frontmostChanged() {
        shortcuts.updateFinderAvailability(finderIsFrontmost)
    }

    @objc private func statusClick(_ button: NSStatusBarButton) {
        let event = NSApp.currentEvent
        if StatusMenu.isMenuClick(event), let statusItem {
            settings.closeMenu()
            statusMenu?.show(on: statusItem)
        } else if let anchor = StatusMenu.anchor(for: button, event: event) {
            settings.toggleMenu(below: anchor.frame, on: anchor.screen)
        }
    }

    private func showSettings() {
        panel.showsSettings = true
        settings.show()
    }

    @objc private func openFolder() {
        settings.closeMenu()
        folder.open()
    }

    private func openInbox() {
        settings.closeMenu()
        do {
            try folder.toggleInbox()
        } catch {
            NSApp.presentError(FinderAlert.error(error, title: "Couldn’t switch Finder windows"))
        }
    }

    @objc private func chooseFiles() {
        folder.chooseFiles()
    }

    private func copySelection() {
        guard finderIsFrontmost else { return }
        do {
            let urls = try FinderSelectionReader().selectedFileURLs()
            if try services.copyPinnedTextIfSelected(urls) {
                folder.onCopyResult(.success)
            } else {
                folder.copyFiles(urls)
            }
        } catch {
            folder.onCopyResult(.failure)
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            switch CCDeepLink(url: url) {
            case .settings: showSettings()
            case .folder: openFolder()
            default: continue
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        settings.show()
        return true
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        settings.closeMenu()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard updates.allowsTermination() else { return .terminateCancel }
        return tools.isInstalling || folder.isCopying ? .terminateCancel : .terminateNow
    }

    func applicationWillTerminate(_ notification: Notification) {
        feedback.stop()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        shortcuts.stop()
    }
}

@MainActor
final class BoxController: ObservableObject {
    enum OpenMode { case dedicated, standard }

    enum AccessNote: String {
        case checking = "Checking access…"
        case denied = "No access"
    }

    @Published private(set) var box: CCBox
    @Published private(set) var isCopying = false
    @Published private(set) var itemCount: Int?
    @Published private(set) var icon: NSImage?
    @Published private(set) var accessNote: AccessNote?
    @Published private(set) var categories: Set<AICategory>
    @Published private(set) var projects: [URL]
    @Published private(set) var layout: FolderLayout
    @Published private(set) var layoutError: String?
    @Published private(set) var aiConflict: CCBoxError?
    private static let layoutKey = "cc.folderLayout"
    // A successful read of the current folder cannot clear a failed switch to another folder.
    @Published private var actionFailure: (message: String, cloudSelection: Bool)?
    @Published private var accessError: String?

    enum CloudRetry { case select, check }
    var locationError: String? { actionFailure?.message ?? accessError }
    var cloudRetry: CloudRetry? {
        if let actionFailure { return actionFailure.cloudSelection ? .select : nil }
        return accessError != nil && box.location == .iCloud ? .check : nil
    }

    private let library: FinderLibrary
    private let inboxWindow: InboxWindow
    private let defaults: UserDefaults
    private var monitors: [DispatchSourceFileSystemObject] = []
    private static let categoriesKey = "cc.aiCategories"
    private static let projectsKey = "cc.aiProjects"

    var finderURL: URL { library.entry }
    var onCopyResult: (CopyFeedback.Result) -> Void = { _ in }
    var locationLabel: String {
        switch box.location {
        case .local: "On This Mac"
        case .iCloud: "iCloud Drive"
        case .custom: box.root.lastPathComponent
        }
    }
    private var preparation: Task<Void, Never>?
    private var opening: Task<Void, Never>?
    private var pendingObservation = false
    private var countTask: Task<Void, Never>?
    private var pendingCount = false
    private var iconTask: Task<Void, Never>?
    private let loadIcon: @Sendable (URL) -> NSImage
    private let showInFinder: @MainActor (URL) async throws -> Void
    private let openMonitor: @Sendable (URL) throws -> FileHandle?

    init(
        box: CCBox = .configured,
        defaults: UserDefaults = .standard,
        library: FinderLibrary = FinderLibrary(),
        inboxWindow: InboxWindow? = nil,
        showInFinder: @escaping @MainActor (URL) async throws -> Void = {
            _ = try await NSWorkspace.shared.open($0, configuration: .init())
        },
        loadIcon: @escaping @Sendable (URL) -> NSImage = { BoxFolderIcon.installIfNeeded(at: $0) },
        openMonitor: @escaping @Sendable (URL) throws -> FileHandle? = { url in
            let fd = Darwin.open(url.path, O_EVTONLY | O_DIRECTORY | O_NOFOLLOW)
            if fd < 0, errno == EACCES || errno == EPERM {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EACCES)
            }
            return fd >= 0 ? FileHandle(fileDescriptor: fd, closeOnDealloc: true) : nil
        }
    ) {
        self.box = box
        self.library = library
        self.inboxWindow = inboxWindow ?? InboxWindow(defaults: defaults)
        self.defaults = defaults
        let initialCategories = Set((defaults.stringArray(forKey: Self.categoriesKey) ?? []).compactMap(AICategory.init(rawValue:)))
        projects = (defaults.stringArray(forKey: Self.projectsKey) ?? []).map { URL(fileURLWithPath: $0) }
        categories = initialCategories
        if let data = defaults.data(forKey: Self.layoutKey),
           let saved = try? JSONDecoder().decode(FolderLayout.self, from: data),
           (try? saved.validate()) != nil {
            layout = saved
        } else {
            layout = FolderLayout(ai: !initialCategories.isEmpty)
        }
        self.showInFinder = showInFinder
        self.loadIcon = loadIcon
        self.openMonitor = openMonitor
    }

    deinit {
        preparation?.cancel()
        opening?.cancel()
        monitors.forEach { $0.cancel() }
        countTask?.cancel()
        iconTask?.cancel()
    }

    func settingsVisibilityChanged(_ state: NSWindow.OcclusionState) {
        if state.contains(.visible) { observeExistingFolder() }
    }

    // Keep Finder work off the main actor and pass cancellation through to the alias edit lock.
    @concurrent private static func prepareEntry(
        box: CCBox, library: FinderLibrary, layout: FolderLayout, createIfMissing: Bool,
        openMonitor: (@Sendable (URL) throws -> FileHandle?)? = nil
    ) async throws -> (handles: [FileHandle], aiConflict: CCBoxError?) {
        try box.prepare(createIfMissing: createIfMissing)
        var conflict: CCBoxError?
        try library.apply(layout, storage: box, onAIConflict: { conflict = $0 })
        guard let openMonitor, let root = try openMonitor(box.root) else { return ([], conflict) }
        return ([root, try openMonitor(box.inbox)].compactMap { $0 }, conflict)
    }

    func observeExistingFolder() {
        if !monitors.isEmpty && aiConflict == nil {
            refreshCount()
            return
        }
        guard preparation == nil else {
            pendingObservation = true
            return
        }
        pendingObservation = false
        accessNote = .checking
        preparation = Task { [weak self, box, openMonitor, library, layout] in
            // Access to Documents or a remote folder can wait for macOS while Settings is opening.
            do {
                let prepared = try await Self.prepareEntry(box: box, library: library, layout: layout,
                                                          createIfMissing: false, openMonitor: openMonitor)
                guard !Task.isCancelled, let self else { return }
                self.preparation = nil
                self.accessError = nil
                self.aiConflict = prepared.aiConflict
                self.observePreparedFolder(prepared.handles)
            } catch {
                guard !Task.isCancelled, let self else { return }
                self.preparation = nil
                self.reportAccessFailure(error)
                if self.accessNote != .denied && self.pendingObservation { self.observeExistingFolder() }
            }
        }
    }

    private func reportAccessFailure(_ error: Error) {
        let denied = CCBoxError.isAccessDenied(error)
        accessNote = denied ? .denied : nil
        accessError = denied && box.location == .iCloud
            ? CCBoxError.cloudAccessDenied.message : (error as? CCBoxError)?.message
    }

    func open() {
        openEntry { [showInFinder] entry, _, _ in try await showInFinder(entry) }
    }

    func revealEntry() {
        openEntry { entry, _, _ in NSWorkspace.shared.activateFileViewerSelecting([entry]) }
    }

    func openEntry(role: BoxFolderIcon.Role? = nil, _ show: @escaping @MainActor (URL, CCBox, URL) async throws -> Void) {
        guard opening == nil, !isCopying else { return }
        opening = Task { [weak self, box, library, layout] in
            defer { if !Task.isCancelled { self?.opening = nil } }
            do {
                // Asking Finder to open the folder must not wait for a monitoring descriptor.
                let target: URL
                if let role, role != .ai {
                    // An unrelated alias conflict must not prevent direct access to storage.
                    target = try await Task.detached(priority: .userInitiated) {
                        try box.prepare()
                        return try box.directory(CCBox.Folder(rawValue: role.rawValue))
                    }.value
                } else {
                    let prepared = try await Self.prepareEntry(box: box, library: library, layout: layout, createIfMissing: true)
                    try Task.checkCancellation()
                    self?.aiConflict = prepared.aiConflict
                    if role == .ai, let conflict = prepared.aiConflict { throw conflict }
                    target = library.entry
                }
                guard !Task.isCancelled, let self else { return }
                self.observeExistingFolder()
                try await show(target, box, library.ai)
            } catch {
                if !Task.isCancelled {
                    NSApp.presentError(FinderAlert.error(error, title: "Couldn’t open the folder in Finder"))
                }
            }
        }
    }

    private func observePreparedFolder(_ handles: [FileHandle]) {
        stopObserving()
        refreshIcons()
        for handle in handles {
            let index = monitors.count
            let source = DispatchSource.makeFileSystemObjectSource(
                fileDescriptor: handle.fileDescriptor, eventMask: [.write, .rename, .delete, .revoke], queue: .main
            )
            source.setCancelHandler { try? handle.close() }
            source.setEventHandler { [weak self] in
                guard let self, self.monitors.indices.contains(index) else { return }
                let events = self.monitors[index].data
                if !events.intersection([.rename, .delete, .revoke]).isEmpty {
                    self.stopObserving()
                } else {
                    self.refreshCount()
                }
            }
            monitors.append(source)
            source.resume()
        }
        refreshCount()
    }

    private func refreshIcons() {
        iconTask?.cancel()
        // Finder can wait on extended attributes independently of the directory monitor and count.
        iconTask = Task { [weak self, box, loadIcon, library, layout] in
            let entry = library.entry
            let icon = await Task.detached(priority: .utility) { loadIcon(entry) }.value
            guard !Task.isCancelled else { return }
            self?.icon = icon
            for role in layout.roles where role != .ai || self?.aiConflict == nil {
                guard !Task.isCancelled else { return }
                let path = role == .ai ? library.ai : box.root.appendingPathComponent(role.rawValue)
                await Task.detached(priority: .utility) {
                    let alias = library.folderAlias(to: path, in: entry)
                    _ = BoxFolderIcon.installIfNeeded(at: path, role: role, alias: alias)
                }.value
            }
        }
    }

    private func stopObserving() {
        preparation?.cancel()
        preparation = nil
        pendingObservation = false
        monitors.forEach { $0.cancel() }
        monitors.removeAll()
        countTask?.cancel()
        countTask = nil
        pendingCount = false
        iconTask?.cancel()
        iconTask = nil
        accessNote = nil
        itemCount = nil
        icon = nil
    }

    private func refreshCount() {
        // Cancelling a task cannot interrupt a filesystem read already waiting in the kernel.
        guard countTask == nil else {
            pendingCount = true
            return
        }
        countTask = Task { [weak self, box] in
            // A copy can generate several directory events before its final rename.
            try? await Task.sleep(for: .milliseconds(75))
            guard !Task.isCancelled else { return }
            self?.pendingCount = false
            let result = await Task.detached(priority: .utility) {
                try box.transferCount()
            }.result
            guard !Task.isCancelled, let self else { return }
            self.countTask = nil
            switch result {
            case .success(let count):
                self.itemCount = count
                self.accessError = nil
                self.accessNote = nil
            case .failure(let error):
                self.itemCount = nil
                if box.location == .iCloud { self.reportAccessFailure(error) }
            }
            if self.pendingCount { self.refreshCount() }
        }
    }

    func chooseFolder(forSetup: Bool = false) -> URL? {
        guard !isCopying else { return nil }
        let picker = NSOpenPanel()
        picker.canChooseDirectories = true
        picker.canChooseFiles = false
        picker.canCreateDirectories = true
        picker.directoryURL = box.location == .local ? library.home : box.root.deletingLastPathComponent()
        picker.prompt = forSetup ? "Choose" : "Use Folder"
        picker.message = "Connected AI tools can access Inbox and Pinned. Existing files stay in place."
        return picker.runModal() == .OK ? picker.url : nil
    }

    func reportLocationFailure(_ error: Error, selecting target: CCBox? = nil) {
        actionFailure = (error.localizedDescription, target?.location == .iCloud)
    }

    func select(_ url: URL, completion: (() -> Void)? = nil) {
        guard !isCopying else { return }
        isCopying = true
        actionFailure = nil
        let selected = CCBox(root: url)
        cancelEntryWork()
        Task { [box, library, categories, projects, layout] in
            defer { isCopying = false }
            do {
                try await Task.detached(priority: .userInitiated) {
                    try library.switchLocation(from: box, to: selected, categories: categories, projects: projects, layout: layout) {
                        try selected.select()
                    }
                }.value
                stopObserving()
                accessError = nil
                self.box = selected
                observeExistingFolder()
                completion?()
            } catch {
                reportLocationFailure(error, selecting: selected)
                observeExistingFolder()
            }
        }
    }

    private func cancelEntryWork() {
        preparation?.cancel()
        preparation = nil
        opening?.cancel()
        opening = nil
        iconTask?.cancel()
    }

    private func saveLayout(_ changed: FolderLayout) {
        layout = changed
        aiConflict = nil
        defaults.set(try? JSONEncoder().encode(changed), forKey: Self.layoutKey)
        layoutError = nil
    }

    func changeLayout(_ change: (inout FolderLayout) -> Void) {
        guard !isCopying else { return }
        var changed = layout
        change(&changed)
        guard changed != layout else { return }
        do { try changed.validate() } catch { layoutError = error.localizedDescription; return }
        isCopying = true
        layoutError = nil
        cancelEntryWork()
        Task { [box, library, layout, changed] in
            defer { isCopying = false; observeExistingFolder() }
            do {
                try await Task.detached(priority: .userInitiated) {
                    try box.prepare()
                    try library.apply(changed, storage: box, replacing: layout)
                }.value
                saveLayout(changed)
                if !monitors.isEmpty { refreshIcons() }
            } catch { layoutError = error.localizedDescription }
        }
    }

    func chooseLinkedFolder() {
        let picker = NSOpenPanel()
        picker.canChooseDirectories = true
        picker.canChooseFiles = false
        picker.prompt = "Add Folder"
        picker.message = "Add a link on this Mac. Files stay in place."
        guard picker.runModal() == .OK, let url = picker.url else { return }
        changeLayout { $0.addLink(to: url) }
    }

    func toggleInbox() throws {
        guard try !inboxWindow.toggleExisting(for: box) else { return }
        openEntry { [weak self] entry, box, ai in
            guard let self else { return }
            // Resuming another desktop must never select a redirected AI alias.
            let destination: InboxWindow.Destination? = aiConflict == nil ? nil : .item(CCBox.inboxName)
            try inboxWindow.open(entry: entry, box: box, ai: ai, layout: layout, destination: destination)
        }
    }

    private func showFolder(_ url: URL, named name: String, in mode: OpenMode) async throws {
        if mode == .standard {
            try await showInFinder(url)
            return
        }
        let hasEntry = await Task.detached(priority: .userInitiated) { [library] in
            library.pointsToFolder(name, target: url)
        }.value
        try Task.checkCancellation()
        try inboxWindow.open(entry: library.entry, box: box, ai: library.ai, layout: layout,
                             destination: hasEntry ? .item(name) : .directory(url))
    }

    func openFolder(_ role: BoxFolderIcon.Role, in mode: OpenMode = .dedicated) {
        opening?.cancel()
        opening = nil
        openEntry(role: role) { [weak self] url, _, ai in
            try await self?.showFolder(role == .ai ? ai : url, named: role.rawValue, in: mode)
        }
    }

    func openLink(_ link: FolderLayout.Link, in mode: OpenMode = .dedicated) {
        guard !isCopying, layout.links.contains(link) else { return }
        opening?.cancel()
        opening = Task { [weak self, library] in
            defer { if !Task.isCancelled { self?.opening = nil } }
            do {
                let target = library.entry.appendingPathComponent(link.name)
                let url = try await Task.detached {
                    let resolved = (try? URL(resolvingAliasFileAt: target, options: [.withoutUI, .withoutMounting])) ?? link.url
                    var directory: ObjCBool = false
                    guard resolved.standardizedFileURL.path == link.url.standardizedFileURL.path,
                          FileManager.default.fileExists(atPath: resolved.path, isDirectory: &directory), directory.boolValue else {
                        throw CCBoxError(code: "link_unavailable", message: "Check \(link.name) in Finder.")
                    }
                    return resolved
                }.value
                try Task.checkCancellation()
                try await self?.showFolder(url, named: link.name, in: mode)
            } catch {
                guard !Task.isCancelled else { return }
                NSApp.presentError(FinderAlert.error(error, title: "Couldn’t open “\(link.name)”"))
            }
        }
    }

    func chooseProject() {
        let picker = NSOpenPanel()
        picker.canChooseDirectories = true
        picker.canChooseFiles = false
        picker.message = "Show aliases to the project’s AGENTS.md, CLAUDE.md and GEMINI.md on this Mac."
        picker.prompt = "Add Project"
        guard picker.runModal() == .OK, let url = picker.url else { return }
        addProject(url)
    }

    func addProject(_ url: URL) {
        let project = url.standardizedFileURL
        let targets = projects.contains(where: { $0.path == project.path }) ? projects : projects + [project]
        updateAI(categories.union([.instructions]), projects: targets)
    }

    func removeProject(_ url: URL) {
        updateAI(categories, projects: projects.filter { $0.path != url.path })
    }

    func updateAI(_ selected: Set<AICategory>, projects selection: [URL]? = nil) {
        guard !isCopying else { return }
        let targets = selection ?? projects
        actionFailure = nil
        isCopying = true
        var changed = layout
        if categories.isEmpty && !selected.isEmpty { changed.ai = true }
        if selected.isEmpty { changed.ai = false }
        cancelEntryWork()
        Task { [box, library, previous = projects, changed] in
            defer { isCopying = false }
            do {
                try await Task.detached(priority: .userInitiated) {
                    try library.show(selected, in: box, projects: targets, previousProjects: previous, layout: changed)
                }.value
                let addedAlias = categories.isEmpty && !selected.isEmpty
                saveLayout(changed)
                categories = selected
                projects = targets
                defaults.set(selected.map(\.rawValue), forKey: Self.categoriesKey)
                defaults.set(targets.map(\.path), forKey: Self.projectsKey)
                if addedAlias && !monitors.isEmpty { refreshIcons() }
                observeExistingFolder()
            } catch { reportLocationFailure(error) }
        }
    }

    func copyPanel() -> NSOpenPanel {
        let picker = NSOpenPanel()
        picker.resolvesAliases = false
        picker.allowsMultipleSelection = true
        picker.canChooseDirectories = true
        picker.prompt = "Copy"
        picker.message = "Copy files and folders to \(box.inbox.path). Originals stay in place."
        return picker
    }

    func chooseFiles() {
        guard !isCopying else { return }
        let picker = copyPanel()
        if picker.runModal() == .OK { copyFiles(picker.urls) }
    }

    func copyFiles(_ urls: [URL]) {
        guard !isCopying, !urls.isEmpty else { onCopyResult(.failure); return }
        isCopying = true
        Task { [box] in
            let copied = await Task.detached(priority: .userInitiated) {
                var count = 0
                for url in urls {
                    if (try? box.add(url)) != nil { count += 1 }
                }
                return count
            }.value
            isCopying = false
            if copied > 0 { observeExistingFolder() }
            onCopyResult(copied == urls.count ? .success : .failure)
        }
    }
}
