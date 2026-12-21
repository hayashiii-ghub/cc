import AppKit
import CCCore
import Carbon.HIToolbox
import Foundation
import Testing
@testable import CC

@MainActor
struct ShortcutPreferencesTests {
    @Test func finderInheritsTheSavedShortcut() throws {
        let old = Data(#"{"toggleShelf":{"keyCode":40,"modifiers":256}}"#.utf8)
        let saved = try JSONDecoder().decode(ShortcutConfiguration.self, from: old)
        #expect(saved.openFolder == ShortcutBinding(keyCode: 40, modifiers: 256))
        let data = try JSONEncoder().encode(saved)
        let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        #expect(object?["toggleShelf"] != nil)
    }

    @Test func keycapsKeepNamedKeysTogetherAndRetainSpokenNames() {
        let defaults = ShortcutConfiguration.previousDefaults
        #expect(defaults.openFolder.keycaps == ["⌥", "⇧", "⇥"])
        #expect(defaults.openFolder.accessibilityString == "Option Shift Tab")
        #expect(defaults.addFinderSelection?.keycaps == ["⌥", "⇥"])
        let page = ShortcutBinding(keyCode: UInt32(kVK_PageDown), modifiers: UInt32(controlKey | cmdKey))
        #expect(page.keycaps == ["⌃", "⌘", "Page Down"])
        #expect(ShortcutBinding(keyCode: UInt32(kVK_F12), modifiers: 0).keycaps == ["F12"])
    }

    @Test func defaultsToOneOptionCShortcutAndUsesCarbonModifiers() throws {
        let value = ShortcutConfiguration.defaults
        #expect(value.openFolder == ShortcutBinding(keyCode: UInt32(kVK_ANSI_C), modifiers: UInt32(optionKey)))
        #expect(value.addFinderSelection == nil)
        #expect(value.actions == [.openFolder])
        let event = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [.command, .option, .shift, .capsLock],
            timestamp: 0, windowNumber: 0, context: nil, characters: "K",
            charactersIgnoringModifiers: "k", isARepeat: false, keyCode: UInt16(kVK_ANSI_K)
        ))
        let binding = ShortcutBinding(event: event)
        #expect(binding.keyCode == UInt32(kVK_ANSI_K))
        #expect(binding.modifiers == UInt32(cmdKey | optionKey | shiftKey))
    }

    @Test func upgradesTheOldDefaultPairButRetainsCustomPairs() throws {
        try withFixture { defaults, _, _, _ in
            let old = ShortcutConfiguration.previousDefaults
            defaults.set(try JSONEncoder().encode(old), forKey: "shelfShortcuts")
            #expect(ShortcutPreferences(defaults: defaults).values == .defaults)
            let custom = old.replacing(.openFolder, with: ShortcutBinding(
                keyCode: UInt32(kVK_ANSI_K), modifiers: UInt32(optionKey)
            ))
            defaults.set(try JSONEncoder().encode(custom), forKey: "shelfShortcuts")
            let loaded = ShortcutPreferences(defaults: defaults)
            #expect(loaded.values == custom)
            loaded.commit(.defaults)
            #expect(ShortcutPreferences(defaults: defaults).values == .defaults)
        }
    }

    @Test func singleKeyDistinguishesTapsFromFinderHoldsEvenWithRepeats() throws {
        var actions: [FinderShortcut] = []
        try withFixture(onAdd: { actions.append(.addFinderSelection) }, onToggle: { actions.append(.openFolder) }) {
            _, _, registrar, controller in
            controller.start(finderIsFrontmost: false)
            let key = try #require(registrar.active.first)
            key.handler(.released(0))
            key.handler(.pressed(1))
            #expect(actions.isEmpty)
            key.handler(.released(1.349))
            key.handler(.pressed(2))
            key.handler(.released(2.5))
            #expect(actions == [.openFolder])
            controller.updateFinderAvailability(true)
            #expect(registrar.active.count == 1)
            key.handler(.pressed(3))
            key.handler(.pressed(3.3))
            key.handler(.released(3.35))
            key.handler(.released(3.4))
            key.handler(.pressed(4))
            key.handler(.released(4.1))
            #expect(actions == [.openFolder, .addFinderSelection, .openFolder])
        }
    }

    @Test func aFinderHoldCopiesSnippetTextWhileATapOnlyOpensTheFolder() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let clipboard = NSPasteboard.withUniqueName()
        defer {
            clipboard.releaseGlobally()
            try? FileManager.default.removeItem(at: root)
        }
        let box = CCBox(root: root)
        let file = try box.addText("Hello\n", title: "Greeting", to: .snippets)
        let services = FinderServices(folder: BoxController(box: box), clipboard: { clipboard })
        var opens = 0
        try withFixture(onAdd: {
            do {
                let copied = try services.copySnippetIfSelected([URL(fileURLWithPath: file.path)])
                #expect(copied)
            } catch { Issue.record(error) }
        }, onToggle: { opens += 1 }) { _, _, registrar, controller in
            controller.start(finderIsFrontmost: true)
            let key = try #require(registrar.active.first)
            key.handler(.pressed(1))
            key.handler(.released(1.2))
            #expect(opens == 1)
            #expect(clipboard.string(forType: .string) == nil)
            key.handler(.pressed(2))
            key.handler(.released(2.35))
            #expect(opens == 1)
            #expect(clipboard.string(forType: .string) == "Hello\n")
            #expect(try box.list().isEmpty)
        }
    }

    @Test func pendingPressIsCancelledByFocusChangesEditingAndStopping() throws {
        var count = 0
        try withFixture(onAdd: { count += 1 }, onToggle: { count += 1 }) { _, _, registrar, controller in
            controller.start(finderIsFrontmost: true)
            let original = try #require(registrar.active.first)
            original.handler(.pressed(1))
            controller.updateFinderAvailability(false)
            controller.updateFinderAvailability(true)
            original.handler(.released(1.5))
            original.handler(.pressed(2))
            controller.beginRecording(.openFolder)
            controller.cancelRecording(.openFolder)
            original.handler(.released(2.1))
            let current = try #require(registrar.active.first)
            current.handler(.released(2.5))
            current.handler(.pressed(3))
            controller.stop()
            current.handler(.released(3.1))
            #expect(count == 0)
        }
    }

    @Test func rejectsUnmodifiedTypingModifierKeysAndDuplicateActions() {
        #expect(ShortcutBinding(keyCode: UInt32(kVK_ANSI_A), modifiers: 0).validationMessage != nil)
        #expect(ShortcutBinding(keyCode: UInt32(kVK_Tab), modifiers: UInt32(shiftKey)).validationMessage != nil)
        #expect(ShortcutBinding(keyCode: UInt32(kVK_Command), modifiers: UInt32(cmdKey)).validationMessage != nil)
        #expect(ShortcutBinding(keyCode: 999, modifiers: UInt32(optionKey)).validationMessage != nil)
        #expect(ShortcutBinding(keyCode: UInt32(kVK_F1), modifiers: 0).validationMessage == nil)
        let duplicate = ShortcutConfiguration.previousDefaults.replacing(
            .addFinderSelection, with: ShortcutConfiguration.previousDefaults.openFolder
        )
        #expect(duplicate.validationMessage != nil)
    }

    @Test func savesAcceptedValuesAndLoadsThemAtTheNextLaunch() throws {
        try withFixture { defaults, preferences, registrar, controller in
            controller.start(finderIsFrontmost: false)
            let custom = ShortcutBinding(keyCode: UInt32(kVK_ANSI_K), modifiers: UInt32(cmdKey | optionKey))
            controller.beginRecording(.openFolder)
            #expect(registrar.active.isEmpty)
            #expect(controller.setShortcut(custom, for: .openFolder))
            #expect(preferences.values.openFolder == custom)
            #expect(preferences.recordingAction == nil)
            #expect(preferences.errorMessage == nil)
            #expect(ShortcutPreferences(defaults: defaults).values.openFolder == custom)
            #expect(registrar.active.count == 1)
            #expect(registrar.active.first?.action == .openFolder)
            #expect(registrar.active.first?.binding == custom)
        }
    }

    @Test func corruptOrDuplicateSavedValuesFallBackToDefaults() throws {
        try withFixture { defaults, _, _, _ in
            defaults.set(Data("invalid".utf8), forKey: "shelfShortcuts.v2")
            #expect(ShortcutPreferences(defaults: defaults).values == .defaults)
            let duplicate = ShortcutConfiguration.previousDefaults.replacing(
                .addFinderSelection, with: ShortcutConfiguration.previousDefaults.openFolder
            )
            defaults.set(try JSONEncoder().encode(duplicate), forKey: "shelfShortcuts.v2")
            #expect(ShortcutPreferences(defaults: defaults).values == .defaults)
        }
    }

    @Test func duplicateAndReservedKeysDoNotChangeSavedValues() throws {
        try withFixture { defaults, preferences, registrar, controller in
            preferences.commit(.previousDefaults)
            let original = defaults.data(forKey: "shelfShortcuts.v2")
            controller.start(finderIsFrontmost: true)
            controller.beginRecording(.addFinderSelection)
            #expect(!controller.setShortcut(preferences.values.openFolder, for: .addFinderSelection))
            #expect(preferences.values == .previousDefaults)
            #expect(defaults.data(forKey: "shelfShortcuts.v2") == original)
            #expect(preferences.errorMessage != nil)
            #expect(registrar.active.count == 2)
            let reserved = ShortcutBinding(keyCode: UInt32(kVK_Space), modifiers: UInt32(cmdKey))
            registrar.reserved = [reserved]
            controller.beginRecording(.openFolder)
            #expect(!controller.setShortcut(reserved, for: .openFolder))
            #expect(preferences.values == .previousDefaults)
            #expect(defaults.data(forKey: "shelfShortcuts.v2") == original)
            #expect(registrar.active.count == 2)
            #expect(preferences.recordingAction == nil)
        }
    }

    @Test func failedRegistrationRestoresBothPreviousKeysWithoutSaving() throws {
        try withFixture { defaults, preferences, registrar, controller in
            preferences.commit(.previousDefaults)
            let original = defaults.data(forKey: "shelfShortcuts.v2")
            controller.start(finderIsFrontmost: true)
            let custom = ShortcutBinding(keyCode: UInt32(kVK_ANSI_K), modifiers: UInt32(cmdKey | optionKey))
            registrar.failBinding = custom
            controller.beginRecording(.openFolder)
            #expect(!controller.setShortcut(custom, for: .openFolder))
            #expect(preferences.values == .previousDefaults)
            #expect(defaults.data(forKey: "shelfShortcuts.v2") == original)
            #expect(preferences.errorMessage != nil)
            #expect(registrar.active.count == 2)
            #expect(registrar.active.contains { $0.action == .openFolder && $0.binding == preferences.values.openFolder })
            #expect(registrar.active.contains { $0.action == .addFinderSelection && $0.binding == preferences.values.addFinderSelection })
        }
    }

    @Test func validatesFinderShortcutEvenWhenFinderIsNotFrontmost() throws {
        try withFixture { defaults, preferences, registrar, controller in
            controller.start(finderIsFrontmost: false)
            let custom = ShortcutBinding(keyCode: UInt32(kVK_ANSI_J), modifiers: UInt32(controlKey | optionKey))
            registrar.failBinding = custom
            controller.beginRecording(.addFinderSelection)
            #expect(!controller.setShortcut(custom, for: .addFinderSelection))
            #expect(preferences.values == .defaults)
            #expect(defaults.data(forKey: "shelfShortcuts.v2") == nil)
            #expect(registrar.active.count == 1)
            #expect(registrar.active.first?.action == .openFolder)
        }
    }

    @Test func restoresDefaultsEvenWhenTheCurrentKeysAreSwapped() throws {
        try withFixture { defaults, preferences, registrar, controller in
            preferences.commit(ShortcutConfiguration(
                addFinderSelection: ShortcutConfiguration.previousDefaults.openFolder,
                openFolder: try #require(ShortcutConfiguration.previousDefaults.addFinderSelection)
            ))
            controller.start(finderIsFrontmost: true)
            #expect(controller.restoreDefaults())
            #expect(preferences.values == .defaults)
            #expect(ShortcutPreferences(defaults: defaults).values == .defaults)
            #expect(registrar.active.count == 1)
        }
    }

    @Test func recordingCancelsAndFinderAvailabilityStillControlsRegistration() throws {
        try withFixture { _, preferences, registrar, controller in
            preferences.commit(.previousDefaults)
            controller.start(finderIsFrontmost: false)
            controller.beginRecording(.addFinderSelection)
            controller.updateFinderAvailability(true)
            #expect(registrar.active.isEmpty)
            controller.cancelRecording(.addFinderSelection)
            #expect(preferences.values == .previousDefaults)
            #expect(preferences.recordingAction == nil)
            #expect(registrar.active.count == 2)
            controller.updateFinderAvailability(false)
            #expect(registrar.active.count == 1)
            #expect(registrar.active.first?.action == .openFolder)
            controller.stop()
            #expect(registrar.active.isEmpty)
        }
    }

    @Test func staleActionsCannotFireAfterRecordingOrOutsideFinder() throws {
        let suite = "ShortcutTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = ShortcutPreferences(defaults: defaults)
        let registrar = FakeShortcutRegistrar()
        preferences.commit(.previousDefaults)
        var added = 0
        var toggled = 0
        let controller = ShortcutController(
            preferences: preferences, registrar: registrar,
            onAddFinderSelection: { added += 1 }, onOpenFolder: { toggled += 1 }
        )
        controller.start(finderIsFrontmost: true)
        let staleToggle = try #require(registrar.active.first { $0.action == .openFolder })
        controller.beginRecording(.openFolder)
        staleToggle.handler(.pressed(0))
        controller.cancelRecording(.openFolder)
        staleToggle.handler(.pressed(0))
        #expect(toggled == 0)
        let finder = try #require(registrar.active.first { $0.action == .addFinderSelection })
        controller.updateFinderAvailability(false)
        finder.handler(.pressed(0))
        #expect(added == 0)
        registrar.active.first { $0.action == .openFolder }?.handler(.pressed(0))
        #expect(toggled == 1)
        controller.stop()
    }

    private func withFixture(
        onAdd: @escaping () -> Void = {},
        onToggle: @escaping () -> Void = {},
        _ body: (UserDefaults, ShortcutPreferences, FakeShortcutRegistrar, ShortcutController) throws -> Void
    ) throws {
        let suite = "ShortcutTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = ShortcutPreferences(defaults: defaults)
        let registrar = FakeShortcutRegistrar()
        let controller = ShortcutController(
            preferences: preferences, registrar: registrar,
            onAddFinderSelection: onAdd, onOpenFolder: onToggle
        )
        defer { controller.stop() }
        try body(defaults, preferences, registrar, controller)
    }
}

@MainActor
private final class FakeShortcutRegistrar: ShortcutRegistering {
    var registrations: [FakeShortcutRegistration] = []
    var failBinding: ShortcutBinding?
    var reserved: [ShortcutBinding] = []
    var active: [FakeShortcutRegistration] { registrations.filter { !$0.isInvalidated } }

    func register(
        _ action: FinderShortcut, binding: ShortcutBinding, handler: @escaping (ShortcutEvent) -> Void
    ) -> (any ShortcutRegistration)? {
        guard binding != failBinding, !active.contains(where: { $0.binding == binding }) else { return nil }
        let registration = FakeShortcutRegistration(action: action, binding: binding, handler: handler)
        registrations.append(registration)
        return registration
    }

    func isReserved(_ binding: ShortcutBinding) -> Bool { reserved.contains(binding) }
}

private final class FakeShortcutRegistration: ShortcutRegistration {
    let action: FinderShortcut
    let binding: ShortcutBinding
    let handler: (ShortcutEvent) -> Void
    var isInvalidated = false

    init(action: FinderShortcut, binding: ShortcutBinding, handler: @escaping (ShortcutEvent) -> Void) {
        self.action = action
        self.binding = binding
        self.handler = handler
    }

    func invalidate() { isInvalidated = true }
}
