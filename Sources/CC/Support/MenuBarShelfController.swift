import AppKit
import Combine
import SwiftUI

@MainActor
final class MenuBarShelfController: NSObject, NSWindowDelegate, PanelDragHandling {
    private let store: ShelfStore
    private let model: ShelfSession
    private let settings: SettingsView
    private var panel: NSPanel?
    private var undoPanel: ShelfUndoPanel?
    private var anchorFrame = NSRect.zero
    private var anchor = ShelfLayout.Anchor.menu(0)
    private(set) var listOffset: CGFloat = 0
    private var applyingFrame = false
    private var presentedScreenID: UInt32?
    private var localEventMonitor: Any?
    private var globalEventMonitor: Any?
    private var resizeObserver: AnyCancellable?
    private var settingsObserver: AnyCancellable?
    private weak var suspendedEditor: NSTextView?

    init(model: ShelfSession, shortcuts: ShortcutController, agentTools: AgentToolsStatusController,
         updates: AppUpdateController) {
        self.model = model
        self.store = model.store
        settings = SettingsView(model: model, shortcutController: shortcuts, agentTools: agentTools, updates: updates)
        super.init()
        resizeObserver = model.objectWillChange.receive(on: RunLoop.main).sink { [weak self] in
            self?.resizeVisiblePanel()
        }
        settingsObserver = model.$settingsPage.map { $0 != nil }.removeDuplicates().dropFirst()
            .sink { [weak self] showing in self?.switchFocus(toSettings: showing) }
    }

    private func switchFocus(toSettings showing: Bool) {
        guard let panel else { return }
        if showing {
            // A transparent SwiftUI TextEditor can still receive keystrokes through AppKit.
            let editor = panel.firstResponder as? NSTextView
            suspendedEditor = editor?.isFieldEditor == false ? editor : nil
            panel.makeFirstResponder(nil)
        } else if let editor = suspendedEditor {
            suspendedEditor = nil
            DispatchQueue.main.async { [weak self, weak editor] in
                guard let self, !self.model.showsSettings, self.model.isEditing,
                      let editor, let panel = self.panel, panel.isKeyWindow,
                      editor.window === panel, !editor.isHiddenOrHasHiddenAncestor else { return }
                panel.makeFirstResponder(editor)
            }
        }
    }

    var isShelfVisible: Bool {
        panel?.isVisible == true
    }

    func toggleSettings(relativeTo button: NSStatusBarButton, below icon: NSRect, on screen: NSScreen) {
        guard !model.isChoosing else { return }
        if let panel, model.showsSettings, WindowServerPresentation.isOnScreen(panel),
           screen.ccShelfDisplayID == presentedScreenID {
            model.closeSettingsWindow()
            return
        }
        if let panel, panel.isVisible, !WindowServerPresentation.isOnScreen(panel) { hideShelf() }
        // Only offer a way back to the shelf if the user already had it open.
        model.showSettings(.home, fromMenuBar: !isShelfVisible)
        guard model.showsSettings else { return }
        showShelf(relativeTo: button, clickScreen: screen, statusFrame: icon)
    }

    func showSettings(_ page: SettingsPage?, relativeTo button: NSStatusBarButton) {
        if let panel, WindowServerPresentation.isOnScreen(panel) {
            model.showSettings(page)
            panel.orderFrontRegardless()
            panel.makeKey()
            return
        }
        if isShelfVisible { hideShelf() }
        model.showSettings(page)
        guard model.showsSettings else { return }
        showShelf(relativeTo: button, clickLocation: NSEvent.mouseLocation)
    }

    func showShelf(
        relativeTo button: NSStatusBarButton,
        clickLocation: NSPoint? = nil,
        clickScreen: NSScreen? = nil,
        statusFrame: NSRect? = nil,
        nearPointer: Bool = false
    ) {
        store.refreshIfAvailable()
        if let panel, panel.isVisible, !WindowServerPresentation.isOnScreen(panel) {
            hideShelf()
            self.panel = nil
        }
        if !isShelfVisible {
            model.directPaste.rememberTarget()
            if model.tab == .downloads { model.library.watchDownloads() }
            if model.tab == .history && !model.showsSettings { model.history.poll() }
        }
        let panel = shelfPanel()

        guard positionPanel(
            panel,
            relativeTo: button,
            clickLocation: clickLocation,
            clickScreen: clickScreen,
            statusFrame: statusFrame,
            nearPointer: nearPointer
        ) else { return }
        startEventMonitors()
        panel.orderFrontRegardless()
        panel.makeKey()
        panel.makeFirstResponder(nil)
        updateUndoPanel(for: panel)
    }

    func toggleShelf(
        relativeTo button: NSStatusBarButton,
        clickLocation: NSPoint? = nil,
        clickScreen: NSScreen? = nil,
        nearPointer: Bool = false
    ) {
        let targetScreen = clickScreen ?? clickLocation.flatMap { location in
            NSScreen.screens.first { $0.frame.contains(location) }
        } ?? button.window?.screen
        if !model.showsSettings, let panel, WindowServerPresentation.isOnScreen(panel),
           targetScreen?.ccShelfDisplayID == presentedScreenID {
            hideShelf()
        } else {
            model.dismissSettings()
            showShelf(
                relativeTo: button,
                clickLocation: clickLocation,
                clickScreen: clickScreen,
                nearPointer: nearPointer
            )
        }
    }

    func hideShelf() {
        hideUndoPanel()
        model.leave()
        panel?.orderOut(nil)
        stopEventMonitors()
    }

    func handleScreenChanges() {
        guard isShelfVisible, let panel, let presentedScreenID else { return }
        guard let screen = NSScreen.screens.first(where: {
            $0.ccShelfDisplayID == presentedScreenID
        }) else {
            hideShelf()
            return
        }

        applyFrame(to: panel, on: screen)
        anchorFrame.origin.y = screen.visibleFrame.maxY
    }

    func windowDidMove(_ notification: Notification) {
        guard let panel, notification.object as? NSWindow === panel, panel.isVisible, !applyingFrame,
              let screen = panel.screen else { return }
        anchor = .topLeft(NSPoint(x: panel.frame.minX + listOffset, y: panel.frame.maxY))
        presentedScreenID = screen.ccShelfDisplayID
        applyFrame(to: panel, on: screen)
    }

    func dragHandle(at x: CGFloat) -> (pane: ShelfLayout.Pane, offset: CGFloat) {
        guard let panel, model.showsBothPanes else { return (.list, x) }
        return model.layout.dragHandle(at: x, in: panel.frame, listOffset: listOffset)
    }

    func drag(_ pane: ShelfLayout.Pane, to origin: NSPoint, pointer: NSPoint) {
        guard let panel, let screen = NSScreen.screens.first(where: { $0.frame.contains(pointer) }) ?? panel.screen
        else { return }
        anchor = .topLeft(NSPoint(x: origin.x, y: origin.y + panel.frame.height), pane: pane)
        presentedScreenID = screen.ccShelfDisplayID
        applyFrame(to: panel, on: screen)
    }

    func beginMenuTracking() {
        stopEventMonitors()
    }

    func endMenuTracking() {
        if isShelfVisible {
            startEventMonitors()
        }
    }

    private func shelfPanel() -> NSPanel {
        if let panel {
            return panel
        }

        let size = model.workspaceSize
        let panel = MenuBarShelfPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        panel.identifier = NSUserInterfaceItemIdentifier("CCMenuBarShelfPanel")
        panel.title = "cc:"
        let container = ShelfDropView(model: model, frame: NSRect(origin: .zero, size: size))
        let host = NSHostingView(rootView: ContentView(model: model, settings: settings))
        host.sizingOptions = []
        host.autoresizingMask = [.width, .height]
        host.frame = container.bounds
        container.addSubview(host)
        panel.contentView = container
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = false
        panel.isReleasedWhenClosed = false
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.delegate = self

        self.panel = panel
        return panel
    }

    private func positionPanel(
        _ panel: NSPanel,
        relativeTo button: NSStatusBarButton,
        clickLocation: NSPoint?,
        clickScreen: NSScreen?,
        statusFrame: NSRect?,
        nearPointer: Bool
    ) -> Bool {
        // Status-item clicks use screen coordinates; opening without a click
        // uses the host window instead of the button's local coordinate space.
        guard let anchorCenterX = statusFrame?.midX ?? clickLocation?.x ?? button.window?.frame.midX else { return false }
        let screen = clickScreen ?? clickLocation.flatMap { location in
            NSScreen.screens.first { $0.frame.contains(location) }
        } ?? button.window?.screen
        guard let screen else { return false }

        if nearPointer, let clickLocation {
            let placement = model.placement(at: .pointer(clickLocation), in: screen.visibleFrame)
            // Resizing must not move the list to the other side of the pointer.
            anchor = placement.listAnchor
        } else {
            anchor = .menu(anchorCenterX, bottom: statusFrame?.minY)
        }
        let buttonCenter = nearPointer ? (button.window?.frame.midX ?? anchorCenterX) : anchorCenterX
        anchorFrame = statusFrame ?? NSRect(
            x: buttonCenter - button.bounds.width / 2,
            y: screen.visibleFrame.maxY,
            width: button.bounds.width,
            height: max(screen.frame.maxY - screen.visibleFrame.maxY, button.bounds.height)
        )
        presentedScreenID = screen.ccShelfDisplayID
        applyFrame(to: panel, on: screen)
        return true
    }

    private func resizeVisiblePanel() {
        guard let panel, panel.isVisible, let screen = panel.screen else { return }
        if case .detail = anchor.pane, !model.showsBothPanes {
            anchor = .topLeft(NSPoint(x: panel.frame.minX + listOffset, y: panel.frame.maxY))
        }
        applyFrame(to: panel, on: screen)
    }

    private func applyFrame(to panel: NSPanel, on screen: NSScreen) {
        defer { if panel.isVisible { updateUndoPanel(for: panel) } }
        let placement = model.placement(at: anchor, in: screen.visibleFrame)
        let changesSide = model.detailOnLeft != placement.detailOnLeft
        guard placement.frame != panel.frame || changesSide else { return }
        // AppKit also sends didMove when a resize clamps the panel to a screen edge.
        applyingFrame = true
        defer { applyingFrame = false }
        listOffset = placement.listOffset
        if !changesSide, placement.frame.size == panel.frame.size {
            panel.setFrameOrigin(placement.frame.origin)
            return
        }
        if changesSide { model.detailOnLeft = placement.detailOnLeft }
        panel.setFrame(placement.frame, display: true)
        panel.contentView?.layoutSubtreeIfNeeded()
        panel.invalidateShadow()
    }

    private func hideUndoPanel() {
        guard let undoPanel else { return }
        undoPanel.parent?.removeChildWindow(undoPanel)
        undoPanel.orderOut(nil)
        self.undoPanel = nil
    }

    private func updateUndoPanel(for panel: NSPanel) {
        guard let screen = panel.screen, model.showsUndo else { hideUndoPanel(); return }
        var list = panel.frame
        if model.showsBothPanes {
            list.origin.x += listOffset
            list.size.width = model.layout.listWidth(in: list.width)
        }
        let placement = ShelfLayout.UndoPlacement(list: list, visible: screen.visibleFrame)
        if let undo = undoPanel, undo.edge == placement.edge {
            if undo.frame != placement.frame { undo.setFrame(placement.frame, display: true) }
            return
        }
        hideUndoPanel()
        // A separate non-key child keeps the list anchored and lets the shelf cover the seam.
        let undo = ShelfUndoPanel(model: model, placement: placement)
        undoPanel = undo
        panel.addChildWindow(undo, ordered: placement.edge == .inside ? .above : .below)
    }

    private func startEventMonitors() {
        stopEventMonitors()

        localEventMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .keyDown]
        ) { [weak self] event in
            guard let self, NSApp.modalWindow == nil else { return event }

            if event.type == .keyDown, let panel = self.panel, panel.isKeyWindow,
               event.window == nil || event.window === panel, !self.model.isChoosing {
                if self.settings.shortcutController.preferences.recordingAction != nil { return event }
                let editor = panel.firstResponder as? NSTextView
                // Leave candidate navigation and confirmation to the input method.
                if editor?.hasMarkedText() == true { return event }
                let search = editor?.isFieldEditor == true && self.model.searchFocused
                if self.model.handle(event, editingSearch: search, editingText: editor != nil && !search) { return nil }
            }

            if event.type == .leftMouseDown || event.type == .rightMouseDown,
               let panel = self.panel, event.window !== panel, event.window?.parent !== panel {
                self.hideShelfIfClickedOutside(at: event.cgEvent?.unflippedLocation ?? NSEvent.mouseLocation)
            }
            return event
        }

        globalEventMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] event in
            // The pointer may have moved by the time the dismissal runs.
            let location = event.cgEvent?.unflippedLocation ?? NSEvent.mouseLocation
            DispatchQueue.main.async {
                self?.hideShelfIfClickedOutside(at: location)
            }
        }
    }

    private func stopEventMonitors() {
        if let localEventMonitor {
            NSEvent.removeMonitor(localEventMonitor)
            self.localEventMonitor = nil
        }
        if let globalEventMonitor {
            NSEvent.removeMonitor(globalEventMonitor)
            self.globalEventMonitor = nil
        }
    }

    private func hideShelfIfClickedOutside(at location: NSPoint) {
        guard let panel, panel.isVisible else { return }
        guard (!store.staysOpen || model.settingsFromMenuBar), !model.isChoosing, !model.showsOptions, !model.editingImage,
              !(model.showsSettings && model.isEditing),
              NSApp.modalWindow == nil else { return }
        guard !panel.frame.contains(location), !anchorFrame.contains(location) else { return }
        if undoPanel?.frame.contains(location) == true { return }
        hideShelf()
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        hideShelf()
        return false
    }
}

private final class ShelfUndoPanel: NSPanel {
    let edge: ShelfLayout.UndoPlacement.Edge

    init(model: ShelfSession, placement: ShelfLayout.UndoPlacement) {
        edge = placement.edge
        super.init(contentRect: placement.frame, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        identifier = NSUserInterfaceItemIdentifier("CCShelfUndoPanel")
        title = "元に戻す"
        backgroundColor = .clear
        isOpaque = false
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        hasShadow = false
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        let host = NSHostingView(rootView: ShelfUndoBar(model: model, edge: edge))
        host.sizingOptions = []
        contentView = host
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class MenuBarShelfPanel: NSPanel {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        // The nonactivating shelf doesn't own the frontmost app's Edit menu.
        if let editor = firstResponder as? NSTextView,
           event.modifierFlags.intersection([.command, .option, .control, .shift]) == .command {
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "a": editor.selectAll(nil)
            case "x": editor.cut(nil)
            case "c": editor.copy(nil)
            case "v": editor.pasteAsPlainText(nil)
            case "z": editor.undoManager?.undo()
            default: return super.performKeyEquivalent(with: event)
            }
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override var canBecomeKey: Bool {
        true
    }

    override var canBecomeMain: Bool {
        false
    }
}
