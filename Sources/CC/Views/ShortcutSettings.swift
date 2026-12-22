import SwiftUI

struct ShortcutSettings: View {
    let controller: ShortcutController
    @ObservedObject var preferences: ShortcutPreferences
    var body: some View {
        PreferenceGroup {
            let combined = preferences.values.addFinderSelection == nil
            PreferenceRow("Open cc Inbox") {
                recorder(.openFolder, "Open cc Inbox")
            }
            if !combined {
                PreferenceRow("Add Finder selection", detail: "Copies text from Snippets.") {
                    recorder(.addFinderSelection, "Add Finder selection")
                }
            }
            if preferences.values != .defaults {
                let binding = ShortcutConfiguration.defaults.openFolder
                ShortcutResetButton(shortcut: binding.keycaps.joined(), spokenShortcut: binding.accessibilityString) {
                    controller.restoreDefaults()
                }
            }
            if let message = preferences.errorMessage { SettingsNote(message, isWarning: true) }
        }
        if preferences.values.addFinderSelection == nil {
            PreferenceGroup {
                PreferenceRow("Hold in Finder") { Text("Copy selected files").foregroundStyle(.secondary) }
                PreferenceRow("Hold in Snippets") { Text("Copy the text").foregroundStyle(.secondary) }
            }
        }
    }

    private func recorder(_ action: FinderShortcut, _ name: String) -> some View {
        ShortcutRecorder(
            binding: preferences.values.binding(for: action),
            isRecording: preferences.recordingAction == action,
            actionName: name,
            onBegin: { controller.beginRecording(action) },
            onCancel: { controller.cancelRecording(action) },
            onRecord: { controller.setShortcut($0, for: action) }
        )
    }
}
