import AppKit
import Combine
import CoreFoundation
import OSLog
import Sparkle

private let finderImportLogger = Logger(
    subsystem: "work.hayashigoto.cc",
    category: "FinderImport"
)

#if DEBUG
private let ccDemoNotificationCallback: CFNotificationCallback = {
    _, observer, name, _, _ in
    guard let observer, let name else { return }

    let application = Unmanaged<CCApplication>
        .fromOpaque(observer)
        .takeUnretainedValue()
    let notificationName = name.rawValue as String
    Task { @MainActor in
        application.handleDemoNotification(named: notificationName)
    }
}
#endif

@main
@MainActor
final class CCApplication: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private static let bundleIdentifier = "work.hayashigoto.cc"
    private static let shared = CCApplication(store: ShelfStore())
    private static var singleInstanceGuard: SingleInstanceGuard?

    private let store: ShelfStore
    private let shortcutPreferences = ShortcutPreferences()
    private lazy var shortcutController = ShortcutController(
        preferences: shortcutPreferences,
        onAddFinderSelection: { [weak self] in self?.addFinderSelection() },
        onToggleShelf: { [weak self] in self?.toggleShelf() }
    )
    private let finderSelectionReader = FinderSelectionReader()
    private let updateController = AppUpdateController()
    private let agentTools = AgentToolsStatusController()
    private lazy var shelfSession: ShelfSession = {
        let session = ShelfSession(store: store)
        session.selectTab(.history)
        session.present = { [weak self] in self?.showShelf() }
        session.close = { [weak self] in self?.menuBarShelfController.hideShelf() }
        return session
    }()
    private lazy var menuBarShelfController = MenuBarShelfController(
        model: shelfSession, shortcuts: shortcutController, agentTools: agentTools, updates: updateController
    )
    private var statusItem: NSStatusItem?
    private var statusMenu: StatusMenu?
    private var unreadItemsObserver: AnyCancellable?
    private var menuTrackingDepth = 0

    init(store: ShelfStore) {
        self.store = store
        super.init()
    }

#if DEBUG
    private static let demoNotificationPrefix = "work.hayashigoto.cc.demo."
#endif

    static func main() {
        guard let instanceGuard = SingleInstanceGuard(identifier: bundleIdentifier) else {
            activateRunningInstance()
            return
        }
        singleInstanceGuard = instanceGuard

        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.delegate = shared
        terminateDuplicateInstances()
        app.run()
    }

    private static func activateRunningInstance() {
        let runningInstance = NSWorkspace.shared.runningApplications.first {
            $0.bundleIdentifier == bundleIdentifier
        }
        runningInstance?.activate(options: [])
    }

    private static func terminateDuplicateInstances() {
        let currentProcessIdentifier = ProcessInfo.processInfo.processIdentifier
        for application in NSWorkspace.shared.runningApplications where
            application.processIdentifier != currentProcessIdentifier
            && application.bundleIdentifier == bundleIdentifier {
            application.terminate()
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        DispatchQueue.global(qos: .utility).async { DragImageFiles.removeExpired() }
        store.finishRemoval()
        shelfSession.library.finishUnpin()
        store.startObserving()
        store.history.start(.general)

        configureStatusItem()
        agentTools.checkAfterVersionChange()
        observeUnreadItems()
        configureApplicationMenu()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(menuTrackingDidBegin),
            name: NSMenu.didBeginTrackingNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(menuTrackingDidEnd),
            name: NSMenu.didEndTrackingNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screenParametersDidChange),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
        updateController.onNeedsAttention = { [weak self] in self?.presentSettings(page: .about) }
#if DEBUG
        // Keep development checks off by default without replacing an explicit preference.
        if UserDefaults.standard.object(forKey: "SUEnableAutomaticChecks") == nil {
            updateController.updater.automaticallyChecksForUpdates = false
        }
#endif
        updateController.start()
        shortcutController.start(finderIsFrontmost: FinderShortcutAvailability.isEnabled(
            frontmostBundleIdentifier: NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        ))
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(frontmostApplicationDidChange),
            name: NSWorkspace.didActivateApplicationNotification,
            object: nil
        )
        updateFinderSelectionHotKey(
            frontmostBundleIdentifier: NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        )
#if DEBUG
        configureDemoTriggers()
#endif
        if notification.userInfo?[NSApplication.launchIsDefaultUserInfoKey] as? Bool == true,
           !LaunchAtLogin.wasLaunchedAtLogin {
            showSettings()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return false
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        agentTools.isInstalling ? .terminateCancel : .terminateNow
    }

    func applicationWillTerminate(_ notification: Notification) {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        NotificationCenter.default.removeObserver(self)
#if DEBUG
        CFNotificationCenterRemoveEveryObserver(
            CFNotificationCenterGetDarwinNotifyCenter(),
            Unmanaged.passUnretained(self).toOpaque()
        )
#endif
        menuBarShelfController.hideShelf()
        shelfSession.commitRemoval()
        shelfSession.library.finishUnpin()
        shortcutController.stop()
        unreadItemsObserver = nil
        store.history.stop()
        store.stopObserving()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            guard let link = CCDeepLink(url: url) else { continue }
            store.refresh()
            switch link {
            case .shelf:
                shelfSession.selectTab(.shelf)
                showShelf()
            case .clipboard:
                // External links must not expose history or import clipboard contents.
                shelfSession.selectTab(.shelf)
                showShelf()
                shelfSession.announce("Press ⌘V to paste")
            case .settings: showSettings()
            case .item(let id):
                if let item = store.items.first(where: { $0.id == id }) {
                    store.open(item)
                } else {
                    showShelf()
                }
            }
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        for item in menu.items {
            switch item.action {
            case #selector(addFiles), #selector(pasteToShelf):
                item.isEnabled = !shelfSession.busy
            case #selector(copyItems), #selector(clearShelf):
                item.isEnabled = !shelfSession.busy && !store.items.isEmpty
            case #selector(showAgentSettings):
                let notice = agentTools.report?.menuNotice
                item.title = notice ?? "AI Tools"
                item.isHidden = notice == nil
            default: break
            }
        }
    }

    private func configureStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            button.image = ShelfIcon.templateImage()
            button.imagePosition = .imageOnly
            button.target = self
            button.action = #selector(statusItemButtonPressed(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            let drop = ShelfDropView(model: shelfSession, frame: button.bounds)
            drop.autoresizingMask = [.width, .height]
            drop.showOnEntry = true
            drop.onClick = { [weak self, weak button] event in
                guard let button else { return }
                self?.handleStatusClick(button, event: event)
            }
            button.addSubview(drop)
        }

        statusMenu = makeStatusMenu()
        statusItem = item
    }

    func makeStatusMenu() -> StatusMenu {
        let menu = NSMenu(title: "cc:")
        menu.delegate = self
        menu.autoenablesItems = false
        @discardableResult
        func add(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
            item.target = self
            return item
        }
        add("Add Files", #selector(addFiles), key: "o")
        add("Paste", #selector(pasteToShelf))
        menu.addItem(.separator())
        add("Copy All to Folder", #selector(copyItems))
        add("Clear All", #selector(clearShelf)).toolTip = "Remove items from cc:. Original files stay where they are."
        menu.addItem(.separator())
        add("AI Tools", #selector(showAgentSettings)).isHidden = true
        return StatusMenu(appName: "cc:", helpURL: SettingsView.helpURL, menu: menu) { [weak self] in
            self?.showSettings()
        }
    }

    private func configureApplicationMenu() {
        let mainMenu = NSMenu()
        let applicationItem = NSMenuItem()
        let applicationMenu = NSMenu(title: "cc:")
        let settingsItem = NSMenuItem(title: "Settings", action: #selector(showSettings), keyEquivalent: ",")
        settingsItem.target = self
        applicationMenu.addItem(settingsItem)
        applicationMenu.addItem(.separator())
        let quitItem = NSMenuItem(title: "Quit cc:", action: #selector(quit), keyEquivalent: "q")
        quitItem.target = self
        applicationMenu.addItem(quitItem)
        applicationItem.submenu = applicationMenu
        mainMenu.addItem(applicationItem)

        let fileItem = NSMenuItem()
        let fileMenu = NSMenu(title: "File")
        fileMenu.delegate = self
        fileMenu.autoenablesItems = false
        let addFilesItem = NSMenuItem(title: "Add Files", action: #selector(addFiles), keyEquivalent: "o")
        addFilesItem.target = self
        fileMenu.addItem(addFilesItem)
        fileItem.submenu = fileMenu
        mainMenu.addItem(fileItem)

        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(NSMenuItem(title: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"))
        windowItem.submenu = windowMenu
        mainMenu.addItem(windowItem)
        NSApp.mainMenu = mainMenu
    }

    private func observeUnreadItems() {
        unreadItemsObserver = store.$unreadRowIDs
            .removeDuplicates()
            .sink { [weak self] ids in
                guard let button = self?.statusItem?.button else { return }
                button.image = ShelfIcon.templateImage(hasUnreadItems: !ids.isEmpty)
                let label = ids.isEmpty ? "cc:" : "cc: · 未読\(ids.count)件"
                button.toolTip = label
                button.setAccessibilityLabel(label)
            }
    }

    @objc private func statusItemButtonPressed(_ sender: NSStatusBarButton) {
        handleStatusClick(sender, event: NSApp.currentEvent)
    }

    private func handleStatusClick(_ sender: NSStatusBarButton, event: NSEvent?) {
        if StatusMenu.isMenuClick(event) {
            guard let statusItem else { return }
            menuBarShelfController.hideShelf()
            statusMenu?.show(on: statusItem)
        } else {
            let eventWindow = event?.window
            let eventLocation = event.flatMap { event in
                eventWindow?.convertPoint(toScreen: event.locationInWindow)
            }
            toggleShelf(
                relativeTo: sender,
                clickLocation: eventLocation ?? NSEvent.mouseLocation,
                clickScreen: eventWindow?.screen
            )
        }
    }

    @objc private func addFiles() {
        DispatchQueue.main.async { [weak self] in self?.shelfSession.chooseFiles() }
    }

    @objc private func pasteToShelf() {
        DispatchQueue.main.async { [weak self] in
            self?.showShelf()
            self?.shelfSession.paste()
        }
    }

    @objc private func frontmostApplicationDidChange(_ notification: Notification) {
        let application = notification.userInfo?[NSWorkspace.applicationUserInfoKey]
            as? NSRunningApplication
        updateFinderSelectionHotKey(frontmostBundleIdentifier: application?.bundleIdentifier)
    }

    private func updateFinderSelectionHotKey(frontmostBundleIdentifier: String?) {
        shortcutController.updateFinderAvailability(FinderShortcutAvailability.isEnabled(
            frontmostBundleIdentifier: frontmostBundleIdentifier
        ))
    }

    @objc private func addFinderSelection() {
        let frontmostBundleIdentifier = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        guard frontmostBundleIdentifier == FinderSelectionReader.finderBundleIdentifier else {
            finderImportLogger.info(
                "Ignored shortcut for frontmost app: \(frontmostBundleIdentifier ?? "unknown", privacy: .public)"
            )
            return
        }

        guard importCurrentFinderSelection() else { return }
        showShelf(nearPointer: true)
    }

    @discardableResult
    private func importCurrentFinderSelection() -> Bool {
        do {
            let urls = try finderSelectionReader.selectedFileURLs()
            guard !urls.isEmpty else {
                finderImportLogger.info("Finder selection was empty")
                return false
            }
            guard shelfSession.add(urls.map(ShelfTransfer.Payload.file)) else { return false }
            finderImportLogger.info("Added \(urls.count) Finder selection item(s)")
            return true
        } catch {
            finderImportLogger.error("Finder selection failed: \(error.localizedDescription, privacy: .public)")
            let alert = NSAlert(error: error)
            alert.messageText = "Could Not Read Finder Selection"
            alert.runModal()
            return false
        }
    }

#if DEBUG
    private func configureDemoTriggers() {
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        let observer = Unmanaged.passUnretained(self).toOpaque()
        for command in Self.demoCommands {
            CFNotificationCenterAddObserver(
                center,
                observer,
                ccDemoNotificationCallback,
                Self.demoNotificationName(command),
                nil,
                .deliverImmediately
            )
        }
    }

    private static let demoCommands = [
        "add-finder-selection",
        "clear-shelf",
        "show-shelf",
        "toggle-shelf",
        "show-settings",
    ]

    private static func demoNotificationName(_ command: String) -> CFString {
        ((demoNotificationPrefix + command) as NSString) as CFString
    }

    fileprivate func handleDemoNotification(named name: String) {
        switch name {
        case Self.demoNotificationPrefix + "add-finder-selection":
            guard importCurrentFinderSelection() else { return }
            showShelf()
        case Self.demoNotificationPrefix + "clear-shelf":
            store.clear()
        case Self.demoNotificationPrefix + "show-shelf":
            showShelf()
        case Self.demoNotificationPrefix + "toggle-shelf":
            toggleShelf()
        case Self.demoNotificationPrefix + "show-settings":
            showSettings()
        default:
            break
        }
    }
#endif

    @objc private func copyItems() {
        DispatchQueue.main.async { [weak self] in
            self?.shelfSession.exportAll()
        }
    }

    @objc private func clearShelf() {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.shelfSession.selectTab(.shelf)
            self.showShelf()
            if self.menuBarShelfController.isShelfVisible {
                self.shelfSession.commitRemoval()
                self.shelfSession.clearSelection()
                self.store.requestRemoval()
            }
        }
    }

    @objc private func showSettings() { presentSettings() }
    @objc private func showAgentSettings() { presentSettings(page: .agents) }

    private func presentSettings(page: SettingsPage? = nil) {
        DispatchQueue.main.async { [weak self] in
            guard let self, let button = self.statusItem?.button else { return }
            self.menuBarShelfController.showSettings(page, relativeTo: button)
        }
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    private func showShelf(nearPointer: Bool = false) {
        let location = NSEvent.mouseLocation
        guard let screen = targetScreen(location: location) else { return }
        guard let button = statusItem?.button else { return }
        menuBarShelfController.showShelf(
            relativeTo: button,
            clickLocation: location,
            clickScreen: screen,
            nearPointer: nearPointer
        )
    }

    private func toggleShelf(
        relativeTo clickedButton: NSStatusBarButton? = nil,
        clickLocation: NSPoint? = nil,
        clickScreen: NSScreen? = nil
    ) {
        guard !shelfSession.isChoosing else { return }
        let location = clickLocation ?? NSEvent.mouseLocation
        guard let screen = targetScreen(location: location, preferredScreen: clickScreen) else { return }
        guard let button = clickedButton ?? statusItem?.button else { return }
        menuBarShelfController.toggleShelf(
            relativeTo: button,
            clickLocation: location,
            clickScreen: screen,
            nearPointer: clickedButton == nil
        )
    }

    private func targetScreen(
        location: NSPoint,
        preferredScreen: NSScreen? = nil
    ) -> NSScreen? {
        let screens = NSScreen.screens
        let descriptors = screens.compactMap { screen -> ShelfScreenDescriptor? in
            guard let id = screen.ccShelfDisplayID else { return nil }
            return ShelfScreenDescriptor(
                id: id,
                frame: screen.frame
            )
        }
        guard let id = ShelfScreenPolicy.displayID(
            screens: descriptors,
            location: location,
            preferredScreenID: preferredScreen?.ccShelfDisplayID
        ) else {
            return nil
        }
        return screens.first { $0.ccShelfDisplayID == id }
    }

    @objc private func screenParametersDidChange() {
        menuBarShelfController.handleScreenChanges()
    }

    @objc private func menuTrackingDidBegin() {
        menuTrackingDepth += 1
        guard menuTrackingDepth == 1 else { return }
        // Item menus also extend outside the shelf and must not trigger dismissal.
        menuBarShelfController.beginMenuTracking()
    }

    @objc private func menuTrackingDidEnd() {
        menuTrackingDepth = max(0, menuTrackingDepth - 1)
        guard menuTrackingDepth == 0 else { return }
        menuBarShelfController.endMenuTracking()
    }

}
