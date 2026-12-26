import AppKit
import Carbon.HIToolbox
import CCCore
import SwiftUI
import Testing
@testable import CC

// Rendering folder artwork on the main actor can delay the count updates that release the icon loader.
@Suite(.serialized)
@MainActor
final class FinderSettingsTests {
    private let library = FinderLibrary(home: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))

    init() throws {
        try FileManager.default.createDirectory(at: library.home.appendingPathComponent("Library/Application Support"),
                                                withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: library.home) }

    @Test func finderAlertsKeepDetailsAndSystemRecovery() {
        let problem = CCBoxError(code: "link_unavailable", message: "Check Downloads in Finder.")
        let alert = FinderAlert.error(problem, title: "Couldn’t open “Downloads”")
        #expect(alert.localizedDescription == "Couldn’t open “Downloads”")
        #expect(alert.localizedRecoverySuggestion == problem.message)
        let recoverable = NSError(domain: NSCocoaErrorDomain, code: 257, userInfo: [
            NSLocalizedRecoveryOptionsErrorKey: ["Try Again", "Cancel"],
            NSLocalizedRecoverySuggestionErrorKey: "Check permissions."
        ])
        #expect(FinderAlert.error(recoverable, title: "Couldn’t open the folder in Finder") === recoverable)
    }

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
        let folder = BoxController(box: box, library: library)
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
        let folder = BoxController(box: box, library: library, openMonitor: { _ in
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
        let folder = BoxController(box: box, library: library, openMonitor: { _ in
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
        let folder = BoxController(box: box, library: library)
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
        let folder = BoxController(box: box, library: library, showInFinder: { url in
            let files = try? FileManager.default.contentsOfDirectory(atPath: url.path).filter { !$0.hasPrefix(".") && $0 != "Icon\r" }.sorted()
            #expect(files == ["Inbox", "Pinned"])
            opened.append(url)
        })
        folder.open()
        folder.open()
        #expect(opened.isEmpty)
        try await waitForCount(0, in: folder)
        #expect(opened == [library.entry])
        _ = try await waitForIcon(in: folder)
    }

    @Test func shortcutAndFinderButtonBothStartAtTheFixedEntry() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let box = CCBox(root: root)
        var opened: [URL] = []
        let folder = BoxController(box: box, library: library, showInFinder: { url in
            #expect(FileManager.default.fileExists(atPath: url.path))
            opened.append(url)
        })
        folder.openEntry { entry, storage, ai in
            #expect(entry == self.library.entry)
            #expect(ai == self.library.ai)
            opened.append(storage.inbox)
        }
        try await waitForCount(0, in: folder)
        #expect(opened == [box.inbox])
        folder.open()
        for _ in 0..<100 where opened.count < 2 {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(opened == [box.inbox, library.entry])
    }

    private func waitForLayout(in folder: BoxController) async throws {
        for _ in 0..<150 where folder.isCopying {
            try await Task.sleep(for: .milliseconds(20))
        }
        try #require(!folder.isCopying && folder.layoutError == nil)
    }

    @Test func folderRowsOpenTheirTargetsAndLayoutSurvivesReopening() async throws {
        let suite = "cc.links.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let box = CCBox(root: library.home.appendingPathComponent("cc/.local"))
        var opened: [String] = []
        let folder = BoxController(box: box, defaults: defaults, library: library,
                                   showInFinder: { opened.append($0.resolvingSymlinksInPath().path) })
        let groups = ["Projects", "Downloads"].map { library.home.appendingPathComponent($0) }
        for url in groups { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
        folder.changeLayout {
            $0.ai = true
            for url in groups { $0.addLink(to: url) }
        }
        try await waitForLayout(in: folder)
        folder.changeLayout { $0.links.swapAt(0, 1) }
        try await waitForLayout(in: folder)
        let restored = BoxController(box: box, defaults: defaults, library: library)
        #expect(restored.layout == folder.layout)
        #expect(restored.layout.links.map(\.name) == ["Downloads", "Projects"])
        for role in [BoxFolderIcon.Role.inbox, .pinned, .ai] {
            let previous = opened.count
            folder.openFolder(role)
            for _ in 0..<100 where opened.count == previous { try await Task.sleep(for: .milliseconds(20)) }
            try #require(opened.count == previous + 1)
        }
        folder.openLink(try #require(folder.layout.links.first))
        for _ in 0..<100 where opened.count < 4 { try await Task.sleep(for: .milliseconds(20)) }
        #expect(opened == [box.inbox, box.root.appendingPathComponent("Pinned"), library.ai, groups[1]]
            .map { $0.resolvingSymlinksInPath().path })
    }

    @Test func inboxRowStillOpensTheRealFolderWhenPinnedLinkConflicts() async throws {
        let box = CCBox(root: library.entry.appendingPathComponent(".local"))
        try box.prepare()
        let conflict = library.entry.appendingPathComponent("Pinned")
        try Data("keep".utf8).write(to: conflict)
        var opened: [URL] = []
        let folder = BoxController(box: box, library: library, showInFinder: { opened.append($0) })
        folder.openFolder(.inbox)
        for _ in 0..<100 where opened.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        #expect(opened == [box.inbox])
        #expect(try Data(contentsOf: conflict) == Data("keep".utf8))
    }

    @Test func inboxWindowCentersAndRemembersOnlyReachableBounds() {
        let screen = CGRect(x: 0, y: 24, width: 1512, height: 944)
        let centered = CGRect(x: 372, y: 256, width: 768, height: 480)
        let saved = CGRect(x: -1060, y: 100, width: 710, height: 455)
        let other = CGRect(x: -1280, y: 24, width: 1280, height: 720)
        #expect(InboxWindow.placement(saved: nil, visible: [screen]) == centered)
        #expect(InboxWindow.placement(saved: saved, visible: [screen, other]) == saved)
        #expect(InboxWindow.placement(saved: saved, visible: [screen]) == centered)
    }

    @Test func inboxWindowDoesNotFollowTheOldLocationAfterSwitchingStorage() {
        let box = CCBox(root: library.home.appendingPathComponent("cc/.local"))
        let other = CCBox(root: library.home.appendingPathComponent("other"))
        let location = InboxWindow.Location(entry: library.entry, box: box, ai: library.ai)
        #expect(location.contains(box.inbox.appendingPathComponent("Subfolder"), for: box))
        #expect(location.contains(library.entry, for: box))
        #expect(location.contains(library.entry.appendingPathComponent("Inbox/Subfolder"), for: box))
        #expect(!location.contains(library.entry.appendingPathComponent("Personal"), for: box))
        let switched = InboxWindow.Location(entry: library.entry, box: other, ai: library.ai)
        #expect(!switched.contains(box.inbox, for: other))
        #expect(!location.contains(box.root.appendingPathComponent("Inbox 2"), for: box))
        #expect(!location.contains(other.inbox, for: box))
        #expect(!location.contains(box.inbox, for: other))
        #expect(!location.contains(library.entry, for: other))
    }

    @Test func copyingPreservesOriginalsAndReportsOneResultPerBatch() async throws {
        let box = CCBox(root: library.home.appendingPathComponent("cc/.local"))
        let folder = BoxController(box: box, library: library)
        var results: [CopyFeedback.Result] = []
        folder.onCopyResult = { results.append($0) }
        let first = library.home.appendingPathComponent("First.txt")
        let second = library.home.appendingPathComponent("Second.txt")
        try Data("one".utf8).write(to: first)
        try Data("two".utf8).write(to: second)
        folder.copyFiles([first])
        try await waitForCount(1, in: folder)
        try Data("changed".utf8).write(to: first)
        folder.copyFiles([first, second])
        try await waitForCount(2, in: folder)
        #expect(results == [.success, .failure])
        #expect(try Data(contentsOf: box.inbox.appendingPathComponent("First.txt")) == Data("one".utf8))
        #expect(try Data(contentsOf: first) == Data("changed".utf8))
        #expect(try Data(contentsOf: second) == Data("two".utf8))
    }

    @Test func copyAnimationsStayInsideTheMenuBarItemAndReset() {
        for result in [CopyFeedback.Result.success, .failure] {
            #expect(result.frame(at: 0) == CopyFeedback.Frame())
            #expect(result.frame(at: 1) == CopyFeedback.Frame())
            for index in 1..<100 {
                let frame = result.frame(at: Double(index) / 100)
                #expect(abs(frame.x) <= 1.5 && abs(frame.y) < 1)
                if result == .failure { #expect(frame.paperOpacity == 0) }
            }
        }
        #expect(CopyFeedback.Result.success.frame(at: 0.25).paperOpacity == 1)
        #expect(CopyFeedback.Result.failure.frame(at: 0.125).x < 0)
        #expect(CopyFeedback.Result.failure.frame(at: 0.375).x > 0)
    }

    @Test func slowFinderIconDoesNotBlockSettingsOrCounts() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let box = CCBox(root: root)
        try box.prepare()
        let gate = DispatchSemaphore(value: 0)
        let folder = BoxController(box: box, library: library, loadIcon: { _ in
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
        let folder = BoxController(box: box, library: library)
        folder.observeExistingFolder()
        #expect(folder.icon == nil)
        folder.observeExistingFolder()
        try await waitForCount(0, in: folder)
        _ = try await waitForIcon(in: folder)
        let note = box.inbox.appendingPathComponent("Reply.txt")
        try Data("Hi!".utf8).write(to: note)
        try await waitForCount(1, in: folder)
        try files.moveItem(at: note, to: box.root.appendingPathComponent("Pinned/Reply.txt"))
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
        #expect(try alpha(11, 6.5) > 0.9)
        #expect(try alpha(11, 7.5) < 0.1)
        #expect(try alpha(11, 8.5) > 0.9)
        #expect(try alpha(11, 17.5) > 0.9)
        #expect(try alpha(11, 18.5) < 0.1)
        for x in [1.5, 20.5] { #expect(try alpha(x, 12) < 0.1) }
        for x in [2.5, 19.5] { #expect(try alpha(x, 12) > 0.9) }
        #expect(try alpha(5, 13) < 0.1)
        for y in [9.5, 16.5] { #expect(try alpha(16.75, y) > 0.9) }
        for y in [10.5, 15.25] { #expect(try alpha(16.75, y) < 0.1) }
    }

    private func folderPixels(_ role: BoxFolderIcon.Role? = nil) throws -> (Int, Int) throws -> NSColor {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Assets/FinderFolder.svg")
        let image = try #require(BoxFolderIcon.makeImage(for: role, artwork: url))
        let cg = try #require(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
        let bitmap = try #require(NSBitmapImageRep(cgImage: cg).converting(to: .sRGB, renderingIntent: .default))
        return { x, y in
            try #require(bitmap.colorAt(x: x * bitmap.pixelsWide / 1024, y: y * bitmap.pixelsHigh / 1024))
        }
    }

    @Test func finderFolderHasWhitePaperAndWordmarkOnBlue() throws {
        let color = try folderPixels()
        #expect(try color(8, 8).alphaComponent == 0)
        for pixel in [try color(512, 242), try color(307, 590), try color(710, 530)] {
            #expect(min(pixel.redComponent, pixel.greenComponent, pixel.blueComponent, pixel.alphaComponent) > 0.95)
        }
        let top = try color(512, 275)
        let base = try color(512, 850)
        #expect(top.redComponent > base.redComponent + 0.25)
        #expect(base.blueComponent > 0.8)
        #expect(base.redComponent < 0.25)
    }

    @Test func innerFoldersHaveBlueRecessesAndLightLowerEdges() throws {
        let roles: [(BoxFolderIcon.Role, Int, Int)] = [
            (.inbox, 512, 458), (.pinned, 512, 570), (.snippets, 416, 630), (.ai, 566, 650)
        ]
        for (role, x, y) in roles {
            let color = try folderPixels(role)
            let ink = try color(x, y)
            let face = try color(200, y)
            #expect(ink.blueComponent > ink.redComponent + 0.5)
            #expect(ink.blueComponent < face.blueComponent - 0.08)
            #expect(try color(512, 242).redComponent < 0.3)
            let column = try (380...810).map { try color(x, $0).redComponent }
            #expect((column.max() ?? 0) > 0.4)
            if role == .inbox { #expect(try color(512, 540).blueComponent > 0.9) }
        }
    }

    @Test func folderIconsPreserveCustomFilesAndDanglingLinks() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        let icon = root.appendingPathComponent("Icon\r", isDirectory: false)
        let target = root.appendingPathComponent("Missing")
        #expect(BoxFolderIcon.needsUpdate(icon, role: .inbox))
        try FileManager.default.createSymbolicLink(at: icon, withDestinationURL: target)
        #expect(!BoxFolderIcon.needsUpdate(icon, role: .inbox))
        try FileManager.default.removeItem(at: icon)
        try Data().write(to: icon)
        #expect(!BoxFolderIcon.needsUpdate(icon, role: .inbox))
        // An unrelated icon can have the same byte count as the 0.8.0 Inbox.
        let unrelated = Data(repeating: 0x41, count: 396681)
        let result = unrelated.withUnsafeBytes {
            setxattr(icon.path, "com.apple.ResourceFork", $0.baseAddress, $0.count, 0, XATTR_NOFOLLOW)
        }
        try #require(result == 0)
        #expect(!BoxFolderIcon.needsUpdate(icon, role: .inbox))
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
        let folder = BoxController(box: box, defaults: defaults, library: library)
        folder.observeExistingFolder()
        let icon = try await waitForIcon(in: folder)
        try #require(FileManager.default.fileExists(atPath: library.entry.appendingPathComponent("Icon\r").path))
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
        let panel = FinderPanelState()
        let controller = PanelController(title: "cc:") { close in
            FinderSettings(panel: panel, folder: folder, tools: tools, updates: updates, navigation: navigation, menuBar: menuBar,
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
            guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
                Issue.record("Could not capture \(name)")
                return
            }
            host.cacheDisplay(in: host.bounds, to: bitmap)
            guard let png = bitmap.representation(using: .png, properties: [:]) else {
                Issue.record("Could not encode \(name)")
                return
            }
            try png.write(to: base.appendingPathComponent("finder-\(name).png"))
        }
        func press(_ code: Int) async throws {
            guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: UInt16(code)) else {
                Issue.record("Could not create key event \(code)")
                return
            }
            window.sendEvent(event)
            try await Task.sleep(for: .milliseconds(180))
        }
        func click(_ x: CGFloat, _ y: CGFloat) async throws {
            let point = NSPoint(x: x, y: host.bounds.height - y)
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                guard let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                    context: nil, eventNumber: 1, clickCount: 1, pressure: 1) else {
                    Issue.record("Could not click \(point)")
                    return
                }
                window.sendEvent(event)
            }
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
        folder.changeLayout { $0.pinned = false }
        try await waitForLayout(in: folder)
        try await render("inbox-only")
        #expect(window.frame == home)
        let links = ["Downloads", "Projects", "A very long folder name for checking truncation"].map {
            library.home.appendingPathComponent($0)
        }
        for url in links { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
        folder.changeLayout {
            $0.pinned = true
            $0.ai = true
            for url in links.prefix(2) { $0.addLink(to: url) }
        }
        try await waitForLayout(in: folder)
        try await render("five")
        #expect(window.frame == home)
        try await click(275, 30)
        try #require(panel.showsSettings)
        try await render("settings-dark")
        try await click(275, 30)
        try #require(!panel.showsSettings)
        folder.changeLayout { $0.addLink(to: links[2]) }
        try await waitForLayout(in: folder)
        try await render("six")
        #expect(window.frame == home)
        window.appearance = NSAppearance(named: .aqua)
        try await render("light")
        try await click(275, 30)
        try #require(panel.showsSettings)
        try await render("settings")
        menuBar.isVisible = false
        try await render("menu-hidden")
        #expect(window.frame == home)
        menuBar.isVisible = true
        for page in FinderSettings.Page.allCases {
            try await press(kVK_DownArrow)
            #expect(navigation.page == page)
            #expect(window.frame.size == NSSize(width: 698, height: 400) && window.frame.minX == home.minX)
            try await render(page.rawValue)
            if page == .folders {
                try await click(647, 125)
                try await waitForLayout(in: folder)
                #expect(!folder.layout.pinned)
                try await click(647, 125)
                try await waitForLayout(in: folder)
                #expect(folder.layout.pinned)
                try await click(627, 252)
                try await waitForLayout(in: folder)
                #expect(folder.layout.links.first?.name == "Projects")
                func buttons(in view: NSView) -> [NSButton] {
                    if let button = view as? NSButton { return [button] }
                    return view.subviews.flatMap { buttons(in: $0) }
                }
                func checkDialog(at x: CGFloat, action: String, destructive: Bool) async throws {
                    let layout = folder.layout
                    try await click(x, 252)
                    try await Task.sleep(for: .milliseconds(250))
                    let actions = NSApp.windows.filter { $0.isVisible && $0 !== window }
                        .compactMap(\.contentView).flatMap { buttons(in: $0) }.filter { !$0.title.isEmpty }
                    #expect(Set(actions.map(\.title)) == Set([action, "Cancel"]))
                    let confirm = try #require(actions.first { $0.title == action })
                    #expect(confirm.hasDestructiveAction == destructive)
                    if action == "Rename" {
                        #expect(!confirm.isEnabled)
                        func editableField(in view: NSView) -> NSTextField? {
                            if let field = view as? NSTextField, field.isEditable { return field }
                            return view.subviews.lazy.compactMap { editableField(in: $0) }.first
                        }
                        let field = try #require(confirm.window?.contentView.flatMap { editableField(in: $0) })
                        field.selectText(nil)
                        let editor = try #require(confirm.window?.firstResponder as? NSTextView)
                        editor.insertText("Draft", replacementRange: NSRange(location: 0, length: editor.string.utf16.count))
                        try await Task.sleep(for: .milliseconds(150))
                        #expect(confirm.isEnabled)
                    }
                    let cancel = try #require(actions.first { $0.title == "Cancel" })
                    try #require(cancel.sendAction(cancel.action, to: cancel.target))
                    try await Task.sleep(for: .milliseconds(300))
                    #expect(folder.layout == layout)
                }
                try await checkDialog(at: 570, action: "Rename", destructive: false)
                try await checkDialog(at: 660, action: "Remove Link", destructive: true)
            }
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
                    // Update has a trailing menu and Connect does not.
                    try await click(state == .outdated ? 607 : 641, 134)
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
        #expect(!panel.showsSettings)
        try await press(kVK_Escape)
        #expect(!window.isVisible)
        #expect(try String(contentsOf: outside, encoding: .utf8) == "not a transfer")
        #expect(try box.transferCount() == 5)
    }
}
