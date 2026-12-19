import SwiftUI

enum SettingsPage: String, CaseIterable, Identifiable {
    case home = "Settings"
    case clipboard = "Clipboard"
    case shortcuts = "Shortcuts"
    case agents = "AI Tools"
    case about = "About cc:"

    var id: Self { self }
    static let details = allCases.filter { $0 != .home }
}

@MainActor
struct SettingsView: View {
    @ObservedObject var model: ShelfSession
    let shortcutController: ShortcutController
    @ObservedObject var agentTools: AgentToolsStatusController
    @ObservedObject var updates: AppUpdateController
    static let helpURL = URL(string: "https://github.com/hayashiii-ghub/cc#readme")!

    private var backToShelf: (() -> Void)? {
        guard !model.settingsFromMenuBar else { return nil }
        return model.dismissSettings
    }

    var body: some View {
        if model.showsSettings {
            SettingsWorkspace(
                appName: "cc:", helpURL: Self.helpURL, pages: SettingsPage.details,
                selected: Binding(
                    get: { model.settingsPage == .home ? nil : model.settingsPage },
                    set: { model.showSettings($0 ?? .home) }
                ),
                accent: .ccAccent, isBusy: agentTools.isWorking,
                shelfDetailOnLeft: model.detailOnLeft, onBack: backToShelf,
                onClose: model.closeSettingsWindow
            ) {
                ShelfWordmark(width: 33)
            } basics: {
                GeneralPreferences(store: model.store)
            } value: { page in
                switch page {
                case .home: EmptyView()
                case .clipboard:
                    Text(model.history.needsAccess ? "Allow access" : model.history.isEnabled ? "Recording" : "Paused")
                case .shortcuts: ShelfShortcutValue(preferences: shortcutController.preferences)
                case .agents: Text(agentStatus)
                case .about: AboutVersion(updates: updates)
                }
            } actions: { page in
                if page == .agents && model.agentDetailsExpanded {
                    Button(action: agentTools.refresh) {
                        Image(systemName: "arrow.clockwise").shelfIcon("Check AI Tools")
                    }
                    .disabled(agentTools.isWorking)
                }
            } detail: { page in
                switch page {
                case .home: EmptyView()
                case .clipboard: ClipboardPreferences(history: model.history)
                case .shortcuts:
                    ShortcutSettings(controller: shortcutController, preferences: shortcutController.preferences)
                case .agents:
                    AgentSettings(tools: agentTools, sound: model.store.soundPreferences,
                                  expanded: $model.agentDetailsExpanded)
                case .about:
                    AppAbout(updates: updates, helpURL: Self.helpURL,
                             releasesURL: URL(string: "https://github.com/hayashiii-ghub/cc/releases")!,
                             isBusy: agentTools.isWorking) { ShelfWordmark(width: 42) }
                }
            }
            .onAppear { agentTools.refresh() }
            .onDisappear { updates.clearResult() }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                agentTools.refresh()
            }
        }
    }

    private var agentStatus: String {
        if agentTools.isInstalling { return "Working…" }
        if agentTools.isChecking { return "Checking…" }
        if agentTools.errorMessage != nil { return "Needs review" }
        guard let report = agentTools.report else { return "Checking…" }
        if report.isConfigured { return "\(report.skills.count) connected" }
        if report.canSetUp { return report.needsUpdate ? "Update available" : "Set up" }
        return "Needs review"
    }
}

private struct ShelfShortcutValue: View {
    @ObservedObject var preferences: ShortcutPreferences

    var body: some View {
        let binding = preferences.values.toggleShelf
        Text(binding.displayString).accessibilityLabel(binding.accessibilityString)
    }
}

private struct ClipboardPreferences: View {
    @ObservedObject var history: ClipboardHistory
    @AppStorage("cc.sourceIcons") private var sources = true
    @AppStorage("cc.ocr") private var ocr = true

    var body: some View {
        PreferenceGroup {
            PreferenceSwitch("Record clipboard history", detail: history.needsAccess
                ? "Allow clipboard access in System Settings."
                : "Keeps the last \(ClipboardHistory.limit) items on this Mac until you quit.",
                isOn: $history.isEnabled)
            PreferenceSwitch("Show source app icons", isOn: $sources)
        }
        PreferenceGroup {
            PreferenceSwitch("Read text in images", detail: "Processed on this Mac.", isOn: $ocr)
        }
    }
}

private struct GeneralPreferences: View {
    @ObservedObject var store: ShelfStore
    @AppStorage("cc.returnPaste") private var returnPaste = true

    var body: some View {
        PreferenceGroup {
            PreferenceSwitch("Keep shelf open", isOn: $store.staysOpen)
            PreferenceSwitch("Paste on Return", isOn: $returnPaste)
                .help("Applies to History, Pins and Downloads. When off, Return copies the selection.")
            LoginPreference()
        }
    }
}
