import AppKit
import CCCore
import Combine
import SwiftUI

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
    private lazy var services = FinderServices(folder: folder)
    private let tools = AgentToolsStatusController()
    private let updates = AppUpdateController()
    private let navigation = SettingsNavigation<FinderSettings.Page>()
    private let menuBar = MenuBarPreference()
    private lazy var shortcuts = ShortcutController(
        preferences: ShortcutPreferences(),
        onAddFinderSelection: { [weak self] in self?.copySelection() },
        onOpenFolder: { [weak self] in self?.openFolder() }
    )
    private lazy var settings = PanelController(title: "cc:", onClose: { [weak self] in
        self?.navigation.page = nil
        self?.updates.clearResult()
    }) { [unowned self] close in
        FinderSettings(folder: self.folder, tools: self.tools, updates: self.updates, navigation: self.navigation,
                       menuBar: self.menuBar, shortcuts: self.shortcuts, preferences: self.shortcuts.preferences, close: close)
    }
    private var menuBarObservation: AnyCancellable?
    private var settingsObservation: AnyCancellable?
    private var statusItem: NSStatusItem?
    private var statusMenu: StatusMenu?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let menu = NSMenu()
        menu.addItem(withTitle: "Open in Finder", action: #selector(openFolder), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Copy Files…", action: #selector(chooseFiles), keyEquivalent: "o").target = self
        menu.addItem(.separator())
        statusMenu = StatusMenu(appName: "cc:", helpURL: CCApplication.helpURL, menu: menu) { [weak self] in
            self?.settings.show()
        }
        menuBarObservation = menuBar.$isVisible.removeDuplicates().sink { [weak self] visible in
            self?.setMenuBarVisible(visible)
        }

        NSApp.servicesProvider = services
        // The first read of Documents can request permission. A login launch has no visible panel.
        let center = NotificationCenter.default
        settingsObservation = center.publisher(for: NSWindow.didChangeOcclusionStateNotification)
            .merge(with: center.publisher(for: NSWindow.didBecomeKeyNotification))
            .sink { [weak self] notification in
                guard let self, let window = notification.object as? NSWindow,
                      window.delegate === self.settings else { return }
                self.folder.settingsVisibilityChanged(window.occlusionState)
            }
        tools.checkAfterVersionChange()
        updates.onNeedsAttention = { [weak self] in
            self?.navigation.page = .about
            self?.settings.showForUpdate()
        }
#if DEBUG
        if UserDefaults.standard.object(forKey: "SUEnableAutomaticChecks") == nil {
            updates.updater.automaticallyChecksForUpdates = false
        }
#endif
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

    @objc private func openFolder() {
        settings.closeMenu()
        folder.open()
    }

    @objc private func chooseFiles() {
        folder.chooseFiles()
    }

    private func copySelection() {
        guard finderIsFrontmost else { return }
        do {
            let urls = try FinderSelectionReader().selectedFileURLs()
            if urls.isEmpty {
                openFolder()
            } else if try !services.copySnippetIfSelected(urls) {
                folder.copyFiles(urls)
            }
        } catch {
            NSApp.presentError(error)
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            switch CCDeepLink(url: url) {
            case .settings: settings.show()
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
        tools.isInstalling || folder.isCopying ? .terminateCancel : .terminateNow
    }

    func applicationWillTerminate(_ notification: Notification) {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        shortcuts.stop()
    }
}

@MainActor
final class BoxController: ObservableObject {
    enum AccessNote: String {
        case checking = "Checking access…"
        case denied = "No access"
    }

    @Published private(set) var box: CCBox
    @Published private(set) var isCopying = false
    @Published private(set) var itemCount: Int?
    @Published private(set) var icon: NSImage?
    @Published private(set) var accessNote: AccessNote?
    private var monitor: DispatchSourceFileSystemObject?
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
        self.showInFinder = showInFinder
        self.loadIcon = loadIcon
        self.openMonitor = openMonitor
    }

    deinit {
        preparation?.cancel()
        opening?.cancel()
        monitor?.cancel()
        countTask?.cancel()
        iconTask?.cancel()
    }

    func settingsVisibilityChanged(_ state: NSWindow.OcclusionState) {
        if state.contains(.visible) { observeExistingFolder() }
    }

    func observeExistingFolder() {
        if monitor != nil {
            refreshCount()
            return
        }
        guard preparation == nil else {
            pendingObservation = true
            return
        }
        pendingObservation = false
        accessNote = .checking
        preparation = Task { [weak self, box, openMonitor] in
            // Access to Documents or a remote folder can wait for macOS while Settings is opening.
            let result = await Task.detached(priority: .utility) { () throws -> FileHandle? in
                try box.prepare(createIfMissing: false)
                return try openMonitor(box.root)
            }.result
            guard !Task.isCancelled, let self else { return }
            self.preparation = nil
            switch result {
            case .success(let handle): self.observePreparedFolder(handle)
            case .failure(let error):
                let code = (error as? POSIXError)?.code
                let denied = code == .EACCES || code == .EPERM || (error as? CocoaError)?.code == .fileReadNoPermission
                self.accessNote = denied ? .denied : nil
                if !denied && self.pendingObservation { self.observeExistingFolder() }
            }
        }
    }

    func open() {
        guard opening == nil else { return }
        opening = Task { [weak self, box] in
            defer { if !Task.isCancelled { self?.opening = nil } }
            do {
                // Asking Finder to open the folder must not wait for a monitoring descriptor.
                try await Task.detached(priority: .userInitiated) { try box.prepare() }.value
                guard !Task.isCancelled, let self else { return }
                self.observeExistingFolder()
                try await self.showInFinder(box.root)
            } catch {
                if !Task.isCancelled { NSApp.presentError(error) }
            }
        }
    }

    private func observePreparedFolder(_ handle: FileHandle?) {
        stopObserving()
        // Finder can wait on extended attributes independently of the directory monitor and count.
        iconTask = Task { [weak self, box, loadIcon] in
            let icon = await Task.detached(priority: .utility) { loadIcon(box.root) }.value
            guard !Task.isCancelled else { return }
            self?.icon = icon
        }
        if let handle {
            let source = DispatchSource.makeFileSystemObjectSource(
                fileDescriptor: handle.fileDescriptor, eventMask: [.write, .rename, .delete, .revoke], queue: .main
            )
            source.setCancelHandler { try? handle.close() }
            source.setEventHandler { [weak self] in
                guard let self, let events = self.monitor?.data else { return }
                if !events.intersection([.rename, .delete, .revoke]).isEmpty {
                    self.stopObserving()
                } else {
                    self.refreshCount()
                }
            }
            monitor = source
            source.resume()
        }
        refreshCount()
    }

    private func stopObserving() {
        preparation?.cancel()
        preparation = nil
        pendingObservation = false
        monitor?.cancel()
        monitor = nil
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
            let count = await Task.detached(priority: .utility) { try? box.transferCount() }.value
            guard !Task.isCancelled, let self else { return }
            self.countTask = nil
            self.itemCount = count
            if self.pendingCount { self.refreshCount() }
        }
    }

    func chooseFolder() {
        guard !isCopying else { return }
        let picker = NSOpenPanel()
        picker.canChooseDirectories = true
        picker.canChooseFiles = false
        picker.canCreateDirectories = true
        picker.directoryURL = box.root.deletingLastPathComponent()
        picker.prompt = "Use Folder"
        picker.message = "AI tools can access this folder, including Pinned and Snippets. cc: adds a folder icon if you haven’t set one. Existing files stay in place."
        guard picker.runModal() == .OK, let url = picker.url else { return }
        do {
            let selected = CCBox(root: url)
            try selected.select()
            opening?.cancel()
            opening = nil
            stopObserving()
            box = selected
            observeExistingFolder()
        } catch {
            NSApp.presentError(error)
        }
    }

    func chooseFiles() {
        guard !isCopying else { return }
        let picker = NSOpenPanel()
        picker.allowsMultipleSelection = true
        picker.canChooseDirectories = true
        picker.prompt = "Copy"
        picker.message = "Copy files and folders to \(box.root.path). Originals stay in place."
        if picker.runModal() == .OK { copyFiles(picker.urls) }
    }

    func copyFiles(_ urls: [URL]) {
        guard !isCopying, !urls.isEmpty else { return }
        isCopying = true
        Task { [box] in
            let (copies, errors) = await Task.detached(priority: .userInitiated) {
                var copies: [URL] = []
                var errors: [String] = []
                for url in urls {
                    do {
                        copies.append(URL(fileURLWithPath: try box.add(url).path))
                    } catch {
                        errors.append("\(url.lastPathComponent) — \(error.localizedDescription)")
                    }
                }
                return (copies, errors)
            }.value
            isCopying = false
            if !copies.isEmpty {
                observeExistingFolder()
                NSWorkspace.shared.activateFileViewerSelecting(copies)
            }
            if !errors.isEmpty {
                let alert = NSAlert()
                alert.messageText = "Couldn’t copy \(errors.count) item(s)"
                alert.informativeText = errors.joined(separator: "\n")
                alert.runModal()
            }
        }
    }
}
