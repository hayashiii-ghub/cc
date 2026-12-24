import CCCore
import SwiftUI

@MainActor
final class FinderPanelState: ObservableObject {
    @Published var showsSettings = false
}

@MainActor
struct FinderSettings: View {
    enum Page: String, CaseIterable {
        case folders = "Folders"
        case location = "Storage"
        case ai = "AI Folder"
        case shortcuts = "Shortcuts"
        case agents = "Integrations"
        case general = "General"
        case about = "Version"
    }

    @ObservedObject var panel: FinderPanelState
    @ObservedObject var folder: BoxController
    @ObservedObject var tools: AgentToolsStatusController
    @ObservedObject var updates: AppUpdateController
    @ObservedObject var navigation: SettingsNavigation<Page>
    @ObservedObject var menuBar: MenuBarPreference
    let shortcuts: ShortcutController
    @ObservedObject var preferences: ShortcutPreferences
    let close: () -> Void

    var body: some View {
        Group {
            if let step = navigation.setupStep {
                FinderFirstRun(folder: folder, tools: tools, step: step, shortcut: preferences.values.openFolder.displayString,
                               copyShortcut: preferences.values.addFinderSelection?.displayString,
                               changeStep: { navigation.setupStep = $0 })
            } else if panel.showsSettings || navigation.page != nil {
                settings
            } else {
                FolderLauncher(folder: folder, updates: updates, panel: panel, close: close)
            }
        }
        .background {
            if navigation.setupStep == nil {
                Button("Copy Files…", action: folder.chooseFiles)
                    .keyboardShortcut("o").disabled(folder.isCopying).hidden()
            }
        }
        .onChange(of: tools.isWorking, initial: true) {
            if !tools.isWorking, let report = tools.report {
                if !navigation.showSetupOnce(needed: report.isNewSetup || report.status == .unknown),
                   navigation.setupStep == nil && folder.itemCount == nil {
                    folder.observeExistingFolder()
                }
            }
        }
        .onChange(of: navigation.setupStep) {
            if navigation.setupStep == nil { folder.observeExistingFolder() }
        }
        .onAppear { tools.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            tools.refresh()
        }
    }

    private var settings: some View {
        SettingsWorkspace(appName: "cc:", sections: [[.folders, .location, .ai], [.shortcuts, .agents], [.general, .about]],
                          selected: $navigation.page, accent: .ccAccent, onBack: {
                              navigation.page = nil
                              panel.showsSettings = false
                          }, onClose: close) {
            CCWordmark(width: 33)
        } basics: {
            EmptyView()
        } value: { item in
            switch item {
            case .folders: FolderStrip(layout: folder.layout)
            case .location: Text(folder.locationLabel).truncationMode(.middle).help(folder.box.root.path)
            case .ai:
                let count = folder.categories.count
                Text(!folder.layout.ai ? "Hidden" : count == 1 ? "1 item" : "\(count) items")
            case .shortcuts:
                Text(preferences.values.openFolder.displayString)
                    .accessibilityLabel(preferences.values.openFolder.accessibilityString)
                if preferences.errorMessage != nil { ShortcutWarning() }
            case .agents:
                Text(tools.connectionSummary)
                    .foregroundStyle(tools.connectionSummary == "Connect" ? Color.ccAccent : .secondary)
            case .general: EmptyView()
            case .about: AboutVersion(updates: updates)
            }
        } actions: { item in
            if item == .agents {
                IntegrationRefresh(checking: tools.isChecking, busy: tools.isWorking, refresh: tools.refresh)
            }
        } detail: { item in
            switch item {
            case .folders: FolderSettings(folder: folder)
            case .location: LocationSettings(folder: folder)
            case .ai: AIFolderSettings(folder: folder)
            case .shortcuts: ShortcutSettings(controller: shortcuts, preferences: preferences)
            case .agents: AgentConnections(tools: tools)
            case .general:
                GeneralSettings(appName: "cc:", helpURL: CCApplication.helpURL, menuVisible: $menuBar.isVisible,
                                hiddenHint: "Reopen cc: to access Settings.", isBusy: folder.isCopying || tools.isInstalling)
            case .about:
                AppVersion(appName: "cc:", updates: updates,
                           releasesURL: URL(string: "https://github.com/hayashiii-ghub/cc/releases")!,
                           isBusy: folder.isCopying || tools.isWorking)
            }
        }
    }
}
