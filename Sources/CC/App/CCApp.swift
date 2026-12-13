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
    private static let shared = CCApplication()
    private static var singleInstanceGuard: SingleInstanceGuard?

    private let store = ShelfStore()
    private let shortcutPreferences = ShortcutPreferences()
    private lazy var shortcutController = ShortcutController(
        preferences: shortcutPreferences,
        onAddFinderSelection: { [weak self] in self?.addFinderSelection() },
        onToggleShelf: { [weak self] in self?.toggleShelf() }
    )
    private let finderSelectionReader = FinderSelectionReader()
    private let updateController = AppUpdateController()
    private let agentTools = AgentToolsStatusController()
    private lazy var settingsPanel = PanelController(
        title: "cc:",
        size: NSSize(width: 400, height: 385),
        onClose: { [unowned self] in updateController.clearResult() }
    ) { [unowned self] close in
        SettingsView(
            openingPreferences: store.openingPreferences,
            soundPreferences: store.soundPreferences,
            shortcutPreferences: shortcutController.preferences,
            agentTools: agentTools,
            shortcutController: shortcutController,
            updates: updateController,
            onClose: close
        )
    }
    private lazy var shelfSession: ShelfSession = {
        let session = ShelfSession(store: store)
        session.present = { [weak self] in self?.showShelf() }
        session.close = { [weak self] in self?.menuBarShelfController.hideShelf() }
        session.showSettings = { [weak self] in self?.showSettings() }
        return session
    }()
    private lazy var menuBarShelfController = MenuBarShelfController(model: shelfSession)
    private var statusItem: NSStatusItem?
    private var statusMenu: StatusMenu?
    private var unreadItemsObserver: AnyCancellable?
    private var agentToolsObserver: AnyCancellable?
    private var agentToolsMenuItem: NSMenuItem?
    private var copyMenuItem: NSMenuItem?
    private var addClipboardMenuItem: NSMenuItem?
    private var clearMenuItem: NSMenuItem?
    private var menuTrackingDepth = 0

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
        store.finishRemoval()
        store.startObserving()

        configureStatusItem()
        agentToolsObserver = agentTools.$report
            .receive(on: RunLoop.main)
            .sink { [weak self] report in
                self?.agentToolsMenuItem?.title = report?.menuNotice ?? "AI Tools"
                self?.agentToolsMenuItem?.isHidden = report?.menuNotice == nil
            }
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
        updateController.onNeedsAttention = { [weak self] in self?.showSettings() }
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
        shortcutController.stop()
        unreadItemsObserver = nil
        agentToolsObserver = nil
        store.stopObserving()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            guard let link = CCDeepLink(url: url) else { continue }
            store.refresh()
            switch link {
            case .shelf: showShelf()
            case .clipboard:
                // A URL can come from another app. Require an explicit paste inside cc:.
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

    func menuWillOpen(_ menu: NSMenu) {
        let hasItems = !store.items.isEmpty
        let canManageItems = hasItems && !store.isExporting && !store.isImporting
        copyMenuItem?.isEnabled = canManageItems
        clearMenuItem?.isEnabled = canManageItems
        menu.items.first { $0.action == #selector(addFiles) }?.isEnabled = !shelfSession.busy
        addClipboardMenuItem?.isEnabled = !shelfSession.busy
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

        let menu = NSMenu(title: "cc:")
        menu.delegate = self
        menu.autoenablesItems = false
        menu.addItem(NSMenuItem(title: "Add Files", action: #selector(addFiles), keyEquivalent: "o"))
        let clipboardItem = NSMenuItem(title: "Paste", action: #selector(pasteToShelf), keyEquivalent: "")
        addClipboardMenuItem = clipboardItem
        menu.addItem(clipboardItem)
        menu.addItem(.separator())

        let copyItem = NSMenuItem(title: "Copy All to Folder", action: #selector(copyItems), keyEquivalent: "")
        copyMenuItem = copyItem
        menu.addItem(copyItem)
        let clearItem = NSMenuItem(title: "Clear All", action: #selector(clearShelf), keyEquivalent: "")
        clearItem.toolTip = "Remove items from cc:. Original files stay where they are."
        clearMenuItem = clearItem
        menu.addItem(clearItem)
        menu.addItem(.separator())

        let toolsItem = NSMenuItem(
            title: agentTools.report?.menuNotice ?? "AI Tools",
            action: #selector(showSettings),
            keyEquivalent: ""
        )
        toolsItem.isHidden = agentTools.report?.menuNotice == nil
        agentToolsMenuItem = toolsItem
        menu.addItem(toolsItem)
        for entry in menu.items where entry.action != nil {
            entry.target = self
        }
        statusMenu = StatusMenu(appName: "cc:", helpURL: SettingsView.helpURL, menu: menu) { [weak self] in
            self?.showSettings()
        }
        statusItem = item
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
        unreadItemsObserver = store.$unreadItemIDs
            .removeDuplicates()
            .sink { [weak self] ids in
                guard let button = self?.statusItem?.button else { return }
                button.image = ShelfIcon.templateImage(hasUnreadItems: !ids.isEmpty)
                let label = ids.isEmpty ? "cc:" : "cc: · \(ids.count) new \(ids.count == 1 ? "item" : "items")"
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
        showShelf()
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
            self.showShelf()
            if self.menuBarShelfController.isShelfVisible {
                self.shelfSession.commitRemoval()
                self.shelfSession.clearSelection()
                self.store.requestRemoval()
            }
        }
    }

    @objc private func showSettings() {
        DispatchQueue.main.async { [weak self] in
            self?.menuBarShelfController.hideShelf()
            self?.agentTools.refresh()
            self?.settingsPanel.show()
        }
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    private func showShelf() {
        let location = NSEvent.mouseLocation
        guard let screen = targetScreen(location: location) else { return }
        guard let button = statusItem?.button else { return }
        menuBarShelfController.showShelf(
            relativeTo: button,
            clickLocation: location,
            clickScreen: screen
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
            clickScreen: screen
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
