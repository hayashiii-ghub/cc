import Carbon.HIToolbox
import Foundation
import OSLog

private let shortcutLogger = Logger(
    subsystem: "work.hayashigoto.cc",
    category: "Shortcuts"
)

enum FinderShortcut: Hashable {
    case addFinderSelection
    case openFolder

    private static let signature: OSType = 0x53484450

    var identifier: EventHotKeyID {
        switch self {
        case .addFinderSelection:
            EventHotKeyID(signature: Self.signature, id: 1)
        case .openFolder:
            EventHotKeyID(signature: Self.signature, id: 2)
        }
    }

    func matches(_ identifier: EventHotKeyID) -> Bool {
        let expected = self.identifier
        return identifier.signature == expected.signature && identifier.id == expected.id
    }
}

final class GlobalHotKey: ShortcutRegistration {
    private var hotKeyReference: EventHotKeyRef?
    private var eventHandlerReference: EventHandlerRef?
    private let shortcut: FinderShortcut
    private let binding: ShortcutBinding
    private let action: (ShortcutEvent) -> Void

    init?(shortcut: FinderShortcut, binding: ShortcutBinding, action: @escaping (ShortcutEvent) -> Void) {
        self.shortcut = shortcut
        self.binding = binding
        self.action = action

        var eventTypes = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))
        ]
        let context = Unmanaged.passUnretained(self).toOpaque()
        let handlerStatus = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, context in
                guard let event, let context else { return OSStatus(eventNotHandledErr) }
                let hotKey = Unmanaged<GlobalHotKey>
                    .fromOpaque(context)
                    .takeUnretainedValue()

                var identifier = EventHotKeyID()
                let status = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &identifier
                )
                guard status == noErr, hotKey.shortcut.matches(identifier) else {
                    return OSStatus(eventNotHandledErr)
                }

                let time = GetEventTime(event)
                hotKey.performAction(GetEventKind(event) == kEventHotKeyPressed ? .pressed(time) : .released(time))
                return noErr
            },
            eventTypes.count,
            &eventTypes,
            context,
            &eventHandlerReference
        )

        guard handlerStatus == noErr else { return nil }

        let registrationStatus = RegisterEventHotKey(
            self.binding.keyCode,
            self.binding.modifiers,
            shortcut.identifier,
            GetApplicationEventTarget(),
            OptionBits(kEventHotKeyExclusive),
            &hotKeyReference
        )

        guard registrationStatus == noErr else {
            if let eventHandlerReference {
                RemoveEventHandler(eventHandlerReference)
                self.eventHandlerReference = nil
            }
            return nil
        }
    }

    deinit {
        invalidate()
    }

    func invalidate() {
        if let hotKeyReference {
            UnregisterEventHotKey(hotKeyReference)
            self.hotKeyReference = nil
        }
        if let eventHandlerReference {
            RemoveEventHandler(eventHandlerReference)
            self.eventHandlerReference = nil
        }
    }

    private func performAction(_ event: ShortcutEvent) {
        if case .pressed = event {
            shortcutLogger.info("\(self.binding.displayString, privacy: .public) received")
        }
        DispatchQueue.main.async { [weak self] in
            self?.action(event)
        }
    }
}

struct SystemShortcutRegistrar: ShortcutRegistering {
    func register(
        _ action: FinderShortcut,
        binding: ShortcutBinding,
        handler: @escaping (ShortcutEvent) -> Void
    ) -> (any ShortcutRegistration)? {
        GlobalHotKey(shortcut: action, binding: binding, action: handler)
    }

    func isReserved(_ binding: ShortcutBinding) -> Bool {
        var hotKeys: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&hotKeys) == noErr,
              let dictionaries = hotKeys?.takeRetainedValue() as? [[String: Any]] else { return false }
        return dictionaries.contains { value in
            (value[kHISymbolicHotKeyEnabled as String] as? NSNumber)?.boolValue == true
                && (value[kHISymbolicHotKeyCode as String] as? NSNumber)?.uint32Value == binding.keyCode
                && (((value[kHISymbolicHotKeyModifiers as String] as? NSNumber)?.uint32Value ?? 0)
                    & ShortcutBinding.supportedModifiers) == binding.modifiers
        }
    }
}
