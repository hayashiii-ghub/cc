import AppKit
import Carbon.HIToolbox
import CCCore
import SwiftUI
import Testing
@testable import CC

@MainActor
struct FinderSettingsTests {
    @Test func menuBarIsVisibleByDefaultAndRemembersChanges() throws {
        let suite = "cc.menuBar.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let first = MenuBarPreference(defaults: defaults)
        #expect(first.isVisible)
        first.isVisible = false
        let next = MenuBarPreference(defaults: defaults)
        #expect(!next.isVisible)
        next.isVisible = true
        #expect(MenuBarPreference(defaults: defaults).isVisible)
    }

    @Test func setupIsOfferedOnceAndDoesNotOverrideAnOpenPage() throws {
        let suite = "cc.setup.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let first = SettingsNavigation<FinderSettings.Page>(defaults: defaults)
        first.page = .about
        #expect(!first.showSetupOnce(needed: true))
        #expect(first.page == .about)
        first.page = nil
        #expect(first.showSetupOnce(needed: true))
        #expect(first.setupStep == 0 && first.page == nil)
        first.page = nil
        let next = SettingsNavigation<FinderSettings.Page>(defaults: defaults)
        #expect(!next.showSetupOnce(needed: true))
        #expect(next.page == nil)
    }

    @Test func everyAssistantHasAMark() {
        for assistant in AgentToolsReport.unknown.skills {
            #expect(AgentMark.images[assistant.id]?.isValid == true)
        }
    }

    private func waitForCount(_ count: Int?, in folder: BoxController) async throws {
        for _ in 0..<100 {
            if folder.itemCount == count { return }
            try await Task.sleep(for: .milliseconds(20))
        }
        try #require(folder.itemCount == count)
    }

    private func waitForIcon(in folder: BoxController) async throws -> NSImage {
        for _ in 0..<100 {
            if let icon = folder.icon { return icon }
            try await Task.sleep(for: .milliseconds(20))
        }
        return try #require(folder.icon)
    }

    @Test func aHiddenPanelDoesNotTouchTheFolderAndShowingItStartsMonitoring() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        let box = CCBox(root: root)
        let folder = BoxController(box: box)
        folder.settingsVisibilityChanged([])
        #expect(folder.accessNote == nil)
        #expect(try FileManager.default.contentsOfDirectory(atPath: root.path).isEmpty)
        folder.settingsVisibilityChanged(.visible)
        #expect(folder.accessNote == .checking)
        try await waitForCount(0, in: folder)
        #expect(folder.accessNote == nil)
        _ = try box.addText("File", title: "Visible")
        try await waitForCount(1, in: folder)
    }

    @Test func aDeniedFolderCanBeCheckedAgainWhenSettingsReopen() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let box = CCBox(root: root)
        try box.prepare()
        let access = DispatchSemaphore(value: 0)
        let folder = BoxController(box: box, openMonitor: { _ in
            guard access.wait(timeout: .now()) == .success else { throw POSIXError(.EPERM) }
            return nil
        })
        folder.settingsVisibilityChanged(.visible)
        for _ in 0..<100 where folder.accessNote == .checking {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(folder.accessNote == .denied)
        #expect(folder.itemCount == nil)
        folder.settingsVisibilityChanged([])
        access.signal()
        folder.settingsVisibilityChanged(.visible)
        try await waitForCount(0, in: folder)
        #expect(folder.accessNote == nil)
        _ = try await waitForIcon(in: folder)
    }

    @Test func retryClearsAStaleAccessWarning() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let box = CCBox(root: root)
        try box.prepare()
        let access = DispatchSemaphore(value: 0)
        let folder = BoxController(box: box, openMonitor: { _ in
            guard access.wait(timeout: .now()) == .success else { throw CCBoxError.cloudUnavailable }
            return nil
        })
        folder.observeExistingFolder()
        for _ in 0..<100 where folder.accessNote == .checking {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(folder.locationError == CCBoxError.cloudUnavailable.message)
        #expect(folder.accessNote != .denied)
        access.signal()
        folder.observeExistingFolder()
        try await waitForCount(0, in: folder)
        #expect(folder.locationError == nil)
        #expect(folder.box.root == box.root)
        _ = try await waitForIcon(in: folder)
    }

    @Test func readingTheCurrentFolderDoesNotHideAFailedCloudSwitch() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let box = CCBox(root: root)
        try box.prepare()
        let folder = BoxController(box: box)
        folder.reportLocationFailure(CCBoxError.cloudUnavailable, selecting: CCBox(root: CCBox.iCloudURL))
        folder.observeExistingFolder()
        try await waitForCount(0, in: folder)
        #expect(folder.locationError == CCBoxError.cloudUnavailable.message)
        #expect(folder.cloudRetry == .select)
        #expect(folder.box.root == box.root)
        _ = try await waitForIcon(in: folder)
    }

    @Test func openingCreatesAMissingFolderAndDoesNotWaitForObservation() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let box = CCBox(root: root)
        var opened: [URL] = []
        let folder = BoxController(box: box, showInFinder: { url in
            let files = try? FileManager.default.contentsOfDirectory(atPath: url.path).sorted()
            #expect(files == ["Pinned", "Snippets", "cc Inbox"])
            opened.append(url)
        })
        folder.open()
        folder.open()
        #expect(opened.isEmpty)
        try await waitForCount(0, in: folder)
        #expect(opened == [box.root])
        _ = try await waitForIcon(in: folder)
    }

    @Test func shortcutOpensTheInboxAndTheFinderButtonStillOpensItsParent() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let box = CCBox(root: root)
        var opened: [URL] = []
        let folder = BoxController(box: box, showInFinder: { url in
            #expect(FileManager.default.fileExists(atPath: url.path))
            opened.append(url)
        })
        folder.openInbox()
        try await waitForCount(0, in: folder)
        #expect(opened == [box.inbox])
        folder.open()
        for _ in 0..<100 where opened.count < 2 {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(opened == [box.inbox, box.root])
    }

    @Test func slowFinderIconDoesNotBlockSettingsOrCounts() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let box = CCBox(root: root)
        try box.prepare()
        let gate = DispatchSemaphore(value: 0)
        let folder = BoxController(box: box, loadIcon: { _ in
            #expect(!Thread.isMainThread)
            #expect(gate.wait(timeout: .now() + 4) == .success)
            return NSImage(size: NSSize(width: 32, height: 32))
        })
        folder.observeExistingFolder()
        try await waitForCount(0, in: folder)
        #expect(folder.icon == nil)
        _ = try box.addText("Hi", title: "Example")
        try await waitForCount(1, in: folder)
        gate.signal()
        _ = try await waitForIcon(in: folder)
    }

    @Test func finderChangesUpdateTheCountAndKeepACustomIcon() async throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? files.removeItem(at: root) }
        let box = CCBox(root: root.appendingPathComponent("cc"))
        try box.prepare()
        let icon = box.root.appendingPathComponent("Icon\r")
        let existing = Data("existing".utf8)
        try existing.write(to: icon)
        let folder = BoxController(box: box)
        folder.observeExistingFolder()
        #expect(folder.icon == nil)
        folder.observeExistingFolder()
        try await waitForCount(0, in: folder)
        _ = try await waitForIcon(in: folder)
        let note = box.inbox.appendingPathComponent("Reply.txt")
        try Data("Hi!".utf8).write(to: note)
        try await waitForCount(1, in: folder)
        try files.moveItem(at: note, to: box.root.appendingPathComponent("Snippets/Reply.txt"))
        try await waitForCount(0, in: folder)
        _ = try box.addText("new", title: "Report")
        try await waitForCount(1, in: folder)
        #expect(try Data(contentsOf: icon) == existing)
        try files.moveItem(at: box.root, to: root.appendingPathComponent("Elsewhere"))
        try await waitForCount(nil, in: folder)
        folder.observeExistingFolder()
        #expect(!files.fileExists(atPath: box.root.path))
        try files.moveItem(at: root.appendingPathComponent("Elsewhere"), to: box.root)
        folder.observeExistingFolder()
        try await waitForCount(1, in: folder)
        _ = try box.addText("second", title: "Second")
        try await waitForCount(2, in: folder)
        #expect(try Data(contentsOf: icon) == existing)
    }

    @Test func menuBarFolderHasATabAndTransparentLettering() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Assets/MenuBarTemplate.svg")
        let mark = try #require(NSImage(contentsOf: url))
        let icon = MenuBarIcon.templateImage(mark: mark)
        #expect(icon.isTemplate)
        #expect(icon.size == NSSize(width: 22, height: 22))
        let sample = NSImage(size: NSSize(width: 88, height: 88), flipped: false) { rect in
            icon.draw(in: rect)
            return true
        }
        let tiff = try #require(sample.tiffRepresentation)
        let bitmap = try #require(NSBitmapImageRep(data: tiff))
        func alpha(_ x: Double, _ y: Double) throws -> CGFloat {
            try #require(bitmap.colorAt(x: Int(x * Double(bitmap.pixelsWide) / 22),
                                        y: Int(y * Double(bitmap.pixelsHigh) / 22))).alphaComponent
        }
        #expect(try alpha(5, 3.5) < 0.1)
        #expect(try alpha(5, 4.5) > 0.9)
        #expect(try alpha(15, 5) < 0.1)
        #expect(try alpha(11, 17.5) > 0.9)
        #expect(try alpha(11, 18.5) < 0.1)
        for x in [1.5, 20.5] { #expect(try alpha(x, 12) < 0.1) }
        for x in [2.5, 19.5] { #expect(try alpha(x, 12) > 0.9) }
        #expect(try alpha(5, 12) < 0.1)
        #expect(try alpha(16.75, 10.25) < 0.1)
    }

    private func folderArtwork() throws -> NSImage {
        let assets = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Assets")
        let mark = try #require(NSImage(contentsOf: assets.appendingPathComponent("MenuBarTemplate.svg")))
        let artwork = try #require(NSImage(contentsOf: assets.appendingPathComponent("cc.icon/Assets/Folder.svg")))
        return try #require(BoxFolderIcon.makeImage(mark: mark, artwork: artwork))
    }

    @Test func finderFolderHasAWhiteMarkOnBlue() throws {
        let image = try folderArtwork()
        let cg = try #require(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
        // colorAt labels samples as calibrated RGB even for a display-profile bitmap.
        let bitmap = try #require(NSBitmapImageRep(cgImage: cg).converting(to: .sRGB, renderingIntent: .default))
        func color(_ x: Double, _ y: Double) throws -> NSColor {
            try #require(bitmap.colorAt(x: Int(x * Double(cg.width)), y: Int(y * Double(cg.height))))
        }
        // Sample inside the first C and the upper colon dot, away from antialiased edges.
        for pixel in [try color(0.27, 0.58), try color(0.72, 0.51)] {
            #expect(min(pixel.redComponent, pixel.greenComponent, pixel.blueComponent, pixel.alphaComponent) > 0.95)
        }
        // Sample just inside the front flap so edge antialiasing does not affect the gradient endpoints.
        for (y, accent) in [(0.27, Color.ccLightBlue), (0.86, Color.ccBlue)] {
            let actual = try color(0.5, y)
            let expected = try #require(NSColor(accent).usingColorSpace(.sRGB))
            #expect(abs(actual.redComponent - expected.redComponent) < 0.025)
            #expect(abs(actual.greenComponent - expected.greenComponent) < 0.025)
            #expect(abs(actual.blueComponent - expected.blueComponent) < 0.025)
        }
    }

    @Test func finderSettingsNavigation() async throws {
        guard let output = ProcessInfo.processInfo.environment["CC_TEST_RENDER"] else { return }
        if ProcessInfo.processInfo.environment["SETTINGS_TEST_BUNDLE"] != nil {
            for name in ["SettingsWordmark.svg", "LICENSE", "THIRD_PARTY_NOTICES.md"] {
                try #require(SettingsStyle.resources.url(forResource: name, withExtension: nil) != nil)
            }
        }
        _ = NSApplication.shared
        let suite = "cc.finder.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        // Match the short default path so the setup actions are visible without scrolling.
        let temporary = URL(fileURLWithPath: "/tmp/cc-\(UUID().uuidString.prefix(8))", isDirectory: true)
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: temporary) }
        let box = CCBox(root: temporary)
        try box.prepare()
        let outside = box.root.appendingPathComponent("Outside.txt")
        try Data("not a transfer".utf8).write(to: outside)
        for index in 1...5 { _ = try box.addText("Sample", title: "File \(index)") }
        let folder = BoxController(box: box, defaults: defaults)
        folder.observeExistingFolder()
        let icon = try await waitForIcon(in: folder)
        try #require(FileManager.default.fileExists(atPath: box.root.appendingPathComponent("Icon\r").path))
        let folderPreview = NSImage(size: NSSize(width: 256, height: 256), flipped: false) { rect in
            icon.draw(in: rect)
            return true
        }
        let bitmap = try #require(folderPreview.cgImage(forProposedRect: nil, context: nil, hints: nil))
        let data = try #require(NSBitmapImageRep(cgImage: bitmap).representation(using: .png, properties: [:]))
        try data.write(to: URL(fileURLWithPath: output).appendingPathComponent("folder.png"))
        actor Preview {
            typealias Status = AgentToolsReport.Status
            var status = Status.notInstalled
            func change(to status: Status) { self.status = status }
            func check() -> AgentToolsReport {
                if status == .blocked {
                    return AgentToolsReport(status: .blocked, cli: .upToDate, codex: .blocked, claude: .upToDate,
                                            antigravity: .upToDate, grok: .upToDate,
                                            blocker: "The Codex skill has been edited.", blockerPath: "/tmp/cc-test-skill")
                }
                let skill: Status = status == .outdated ? .upToDate : status
                return AgentToolsReport(status: status, cli: status, codex: skill, claude: skill,
                                        antigravity: skill, grok: skill)
            }
        }
        let preview = Preview()
        let tools = AgentToolsStatusController(defaults: defaults, installer: { _, _ in
            await preview.change(to: .upToDate)
            return true
        }, checker: { await preview.check() })
        let updates = AppUpdateController()
        let navigation = SettingsNavigation<FinderSettings.Page>(defaults: defaults)
        let menuBar = MenuBarPreference(defaults: defaults)
        let preferences = ShortcutPreferences(defaults: defaults)
        let shortcuts = ShortcutController(preferences: preferences, onAddFinderSelection: {}, onOpenFolder: {})
        let controller = PanelController(title: "cc:") { close in
            FinderSettings(folder: folder, tools: tools, updates: updates, navigation: navigation, menuBar: menuBar,
                           shortcuts: shortcuts, preferences: preferences, close: close)
        }
        let screen = try #require(NSScreen.main)
        let button = NSRect(x: screen.visibleFrame.minX + 220, y: screen.visibleFrame.maxY, width: 24, height: 24)
        controller.toggleMenu(below: button, on: screen)
        defer { controller.closeMenu() }
        let window = try #require(NSApp.windows.first { $0.delegate === controller })
        let host = try #require(window.contentView)
        let base = URL(fileURLWithPath: output)
        func render(_ name: String) async throws {
            try await Task.sleep(for: .milliseconds(240))
            host.layoutSubtreeIfNeeded()
            let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            let png = try #require(bitmap.representation(using: .png, properties: [:]))
            try png.write(to: base.appendingPathComponent("finder-\(name).png"))
        }
        func press(_ code: Int) async throws {
            let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: UInt16(code)))
            window.sendEvent(event)
            try await Task.sleep(for: .milliseconds(180))
        }
        window.appearance = NSAppearance(named: .darkAqua)
        try await waitForCount(5, in: folder)
        try await render("first-setup")
        #expect(navigation.setupStep == 0 && navigation.page == nil)
        #expect(window.frame.width == 342)
        for step in 1...2 {
            navigation.setupStep = step
            try await render("first-setup-\(step)")
        }
        try await press(kVK_Escape)
        tools.refresh()
        try await render("deferred")
        #expect(navigation.page == nil)
        await preview.change(to: .upToDate)
        tools.refresh()
        try await render("dark")
        let home = window.frame
        #expect(home.size == NSSize(width: 342, height: 400))
        #expect(home.midX == button.midX)
        window.appearance = NSAppearance(named: .aqua)
        try await render("light")
        menuBar.isVisible = false
        try await render("menu-hidden")
        #expect(window.frame == home)
        menuBar.isVisible = true
        for page in FinderSettings.Page.allCases {
            try await press(kVK_DownArrow)
            #expect(window.frame.width == 698 && window.frame.minX == home.minX)
            try await render(page.rawValue)
            if page == .general || page == .about || page == .location {
                window.appearance = NSAppearance(named: .darkAqua)
                try await render("\(page.rawValue)-dark")
                window.appearance = NSAppearance(named: .aqua)
            }
            if page == .shortcuts {
                func recorder(in view: NSView) -> ShortcutRecorderButton? {
                    if let button = view as? ShortcutRecorderButton, !button.visibleRect.isEmpty { return button }
                    return view.subviews.lazy.compactMap { recorder(in: $0) }.first
                }
                let button = try #require(recorder(in: host))
                try #require(button.isEnabled)
                // performClick spins a nested AppKit event loop that can stop SwiftPM's main loop.
                try #require(button.sendAction(button.action, to: button.target))
                try await render("shortcut-editing")
                #expect(window.firstResponder === button)
                #expect(preferences.recordingAction == .openFolder)
                let escape = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                    characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: UInt16(kVK_Escape)))
                #expect(button.performKeyEquivalent(with: escape))
                #expect(preferences.recordingAction == nil && navigation.page == .shortcuts)
                #expect(preferences.values == .defaults)
            }
            if page == .agents {
                window.appearance = NSAppearance(named: .darkAqua)
                try await render("tools-dark")
                await preview.change(to: .blocked)
                tools.refresh()
                try await render("tools-blocked")
                #expect(tools.report?.commandNotice == nil && tools.report?.blockerPath != nil)
                #expect(tools.connectionSummary == "Needs attention")
                for state in [AgentToolsReport.Status.outdated, .notInstalled] {
                    await preview.change(to: state)
                    tools.refresh()
                    try await render("tools-\(state.rawValue)")
                    // Update has a trailing menu and Set Up does not.
                    let point = NSPoint(x: state == .outdated ? 607 : 641, y: host.bounds.height - 134)
                    for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                        let event = try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                            context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
                        window.sendEvent(event)
                    }
                    try await render("tools-\(state.rawValue)-done")
                    #expect(tools.report?.isConfigured == true)
                    #expect(tools.operationMessage?.contains("Codex") == true)
                }
                window.appearance = NSAppearance(named: .aqua)
            }
        }
        try await press(kVK_Escape)
        #expect(window.frame == home)
        updates.onNeedsAttention = {
            navigation.page = .about
            controller.showForUpdate()
        }
        updates.offerUpdate(version: "0.6.1", info: URL(string: "https://example.invalid/"),
                            informationOnly: false, userInitiated: false) { _ in }
        try await render("available")
        #expect(navigation.page == .about && window.isVisible)
        let about = window.frame
        #expect(about.minX == home.minX && about.width == 698)
        updates.showDownloadInitiated {}
        updates.showDownloadDidReceiveExpectedContentLength(100)
        updates.showDownloadDidReceiveData(ofLength: 62)
        try await render("download")
        #expect(window.frame == about)
        updates.showReady { _ in }
        try await render("ready")
        #expect(window.frame == about && window.isVisible)
        updates.dismissUpdateInstallation()
        navigation.page = .location
        for error in [CCBoxError.cloudUnavailable, .cloudAccessDenied] {
            folder.reportLocationFailure(error, selecting: CCBox(root: CCBox.iCloudURL))
            try await render(error.code)
            #expect(folder.cloudRetry == .select && folder.box.root == temporary)
        }
        try await press(kVK_Escape)
        try await press(kVK_Escape)
        #expect(!window.isVisible)
        #expect(try String(contentsOf: outside, encoding: .utf8) == "not a transfer")
        #expect(try box.transferCount() == 5)
    }
}
