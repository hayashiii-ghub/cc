import AppKit
import Carbon.HIToolbox

extension ShelfSession {
    func handle(_ event: NSEvent, editingSearch: Bool = false, editingText: Bool = false) -> Bool {
        let key = Int(event.keyCode)
        let flags = event.modifierFlags.intersection([.command, .option, .shift, .control])
        if let settingsPage { return handleSettingsKey(key, flags, event, page: settingsPage) }
        if showsOptions {
            if key == kVK_Escape { showsOptions = false; return true }
            return false
        }
        if pendingRemoval != nil {
            if key == kVK_Escape || key == kVK_Return { cancelRemoval() }
            return true
        }
        if flags == .command, key == kVK_ANSI_Comma {
            showSettings()
            return true
        }
        if composer.saving { return true }
        if detail == .compose, handleComposerKey(key, flags, event) { return true }
        if editingText && key != kVK_Escape { return false }
        if editingImage { return false }
        if key == kVK_Escape {
            if detail != .preview { dismissDetail() }
            else if !selected.isEmpty {
                clearSelection()
                announce(nil)
            } else if showsSearch || search != ShelfSearch() {
                endSearch()
            } else {
                close()
            }
            return true
        }
        if isEditing && !composer.picking { return false }
        if handleNavigationKey(key, flags, event, editingSearch: editingSearch) { return true }
        if editingSearch && !(flags == .command && key == kVK_ANSI_W) {
            if flags.isEmpty && (key == kVK_DownArrow || key == kVK_Return) {
                clearSelection()
                moveSelection(by: 1)
                return true
            }
            return false
        }
        return handleListKey(key, flags, event)
    }

    private func handleSettingsKey(_ key: Int, _ flags: NSEvent.ModifierFlags, _ event: NSEvent, page: SettingsPage) -> Bool {
        if key == kVK_Escape {
            if event.isARepeat { return true }
            if page == .agents && agentDetailsExpanded { agentDetailsExpanded = false }
            else { backInSettings() }
            return true
        }
        if flags == .command && key == kVK_ANSI_W {
            if !event.isARepeat { closeSettingsWindow() }
            return true
        }
        if flags.isEmpty, key == kVK_UpArrow || key == kVK_DownArrow {
            let pages = SettingsPage.allCases
            if let index = pages.firstIndex(of: page) {
                let next = index + (key == kVK_UpArrow ? -1 : 1)
                if pages.indices.contains(next) { showSettings(pages[next]) }
            }
            return true
        }
        return flags == .command && key == kVK_ANSI_Comma
    }

    private func handleComposerKey(_ key: Int, _ flags: NSEvent.ModifierFlags, _ event: NSEvent) -> Bool {
        if key == kVK_Escape, composer.choosingDestination || composer.picking {
            composer.choosingDestination = false
            composer.picking = false
            return true
        }
        if flags == [.command, .shift], key == kVK_ANSI_A,
           !composer.choosingDestination, composer.draft.ready == nil {
            if !event.isARepeat { composer.picking.toggle() }
            return true
        }
        if flags == .command, key == kVK_ANSI_S {
            if !event.isARepeat { saveRequest() }
            return true
        }
        if flags == [.command, .shift], key == kVK_ANSI_C, let id = composer.draft.ready {
            if !event.isARepeat { copyRequest(id) }
            return true
        }
        return false
    }

    private func handleNavigationKey(_ key: Int, _ flags: NSEvent.ModifierFlags, _ event: NSEvent,
                                     editingSearch: Bool) -> Bool {
        if detail == .shortcuts, !editingSearch, flags.isEmpty, key == kVK_UpArrow || key == kVK_DownArrow {
            moveKeySection(by: key == kVK_UpArrow ? -1 : 1)
            return true
        }
        if !composer.picking, flags == [.command, .control], key == kVK_ANSI_S || key == kVK_ANSI_C {
            if !event.isARepeat {
                if key == kVK_ANSI_S { captureText() } else { sampleColor() }
            }
            return true
        }
        if flags == .command, key == kVK_ANSI_F {
            startSearch()
            return true
        }
        if flags == .command, let index = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4].firstIndex(of: key) {
            if !event.isARepeat { selectTab(Tab.allCases[index]) }
            return true
        }
        if key == kVK_Tab, flags == .control || flags == [.control, .shift],
           let index = Tab.allCases.firstIndex(of: tab) {
            let count = Tab.allCases.count
            selectTab(Tab.allCases[(index + (flags.contains(.shift) ? -1 : 1) + count) % count])
            return true
        }
        return false
    }

    private func handleListKey(_ key: Int, _ flags: NSEvent.ModifierFlags, _ event: NSEvent) -> Bool {
        if flags.isEmpty, key == kVK_Space {
            if !event.isARepeat { expanded.toggle() }
            return true
        }
        if flags.isEmpty || flags == .shift {
            let stride = showsIcons ? ShelfLayout.iconColumns : 1
            let step: Int? = switch key {
            case kVK_UpArrow: -stride
            case kVK_DownArrow: stride
            case kVK_LeftArrow where showsIcons: -1
            case kVK_RightArrow where showsIcons: 1
            default: nil
            }
            if let step {
                moveSelection(by: step, extending: flags == .shift)
                return true
            }
        }
        let enter = key == kVK_Return || key == kVK_ANSI_KeypadEnter
        if flags.isEmpty, enter, let item = preview {
            if !event.isARepeat {
                if composer.picking { composer.toggle(item) }
                else { activate(targets) }
            }
            return true
        }
        if composer.picking {
            if flags == .command, enter, !event.isARepeat { composer.picking = false }
            return true
        }
        if flags.isEmpty || flags == .command, key == kVK_Delete || key == kVK_ForwardDelete {
            if !event.isARepeat { deleteFromList() }
            return true
        }
        if flags == .option, key == kVK_LeftArrow || key == kVK_RightArrow, !variants.isEmpty {
            moveVariant(by: key == kVK_LeftArrow ? -1 : 1)
            return true
        }
        if flags == [.command, .shift], key == kVK_ANSI_C, selected.count < 2, let id = focused?.handoff?.id {
            if !event.isARepeat { copyRequest(id) }
            return true
        }
        guard flags == .command else { return false }
        if event.isARepeat { return true }
        switch key {
        case kVK_ANSI_N: handoff([])
        case kVK_Return, kVK_ANSI_KeypadEnter: handoff(targets)
        case kVK_ANSI_Slash: detail = detail == .shortcuts ? .preview : .shortcuts
        case kVK_ANSI_V where tab == .shelf: paste()
        case kVK_ANSI_A: selectAll()
        case kVK_ANSI_C: copy(targets)
        case kVK_ANSI_P: pin(targets)
        case kVK_ANSI_E:
            if targets.count == 1, let item = preview { edit(item) }
        case kVK_ANSI_O where tab == .shelf: chooseFiles()
        case kVK_ANSI_Z: undoRemoval()
        case kVK_ANSI_W: close()
        case kVK_ANSI_Q: return false
        default: return false
        }
        return true
    }
}
