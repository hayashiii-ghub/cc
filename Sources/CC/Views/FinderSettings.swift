import CCCore
import SwiftUI

@MainActor
struct FinderSettings: View {
    enum Page: String, CaseIterable {
        case location = "Location"
        case ai = "AI Folder"
        case shortcuts = "Shortcuts"
        case agents = "Integrations"
        case general = "General"
        case about = "Version"
    }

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
                               changeStep: { navigation.setupStep = $0 })
            } else {
                settings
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
        SettingsWorkspace(appName: "cc:", sections: [[.location, .ai], [.shortcuts, .agents], [.general, .about]],
                          selected: $navigation.page, accent: .ccAccent, onClose: close) {
            CCWordmark(width: 33)
        } basics: {
            OpenFolderRow(folder: folder)
        } value: { item in
            switch item {
            case .location: Text(folder.locationLabel).truncationMode(.middle).help(folder.box.root.path)
            case .ai:
                let count = folder.categories.count
                Text(count == 0 ? "Hidden" : count == 1 ? "1 item" : "\(count) items")
            case .shortcuts:
                Text(preferences.values.openFolder.displayString)
                    .accessibilityLabel(preferences.values.openFolder.accessibilityString)
            case .agents:
                Text(tools.connectionSummary)
                    .foregroundStyle(tools.connectionSummary == "Set Up" ? Color.ccAccent : .secondary)
            case .general: EmptyView()
            case .about: AboutVersion(updates: updates)
            }
        } actions: { item in
            if item == .agents {
                Button(action: tools.refresh) {
                    if tools.isWorking { ProgressView().controlSize(.mini) }
                    else { Image(systemName: "arrow.clockwise") }
                }
                .disabled(tools.isWorking)
                .accessibilityLabel("Check integrations").help("Check integrations")
            }
        } detail: { item in
            switch item {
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
        .background {
            Button("Copy Files…", action: folder.chooseFiles)
                .keyboardShortcut("o").disabled(folder.isCopying).hidden()
        }
    }
}

private struct OpenFolderRow: View {
    @ObservedObject var folder: BoxController
    @State private var hovered = false

    var body: some View {
        Button(action: folder.open) {
            HStack(spacing: 8) {
                Text("Open in Finder").layoutPriority(1)
                Spacer(minLength: 0)
                Image(nsImage: folder.icon ?? NSWorkspace.shared.icon(for: .folder))
                    .resizable().interpolation(.high).frame(width: 30, height: 30).accessibilityHidden(true)
                Group {
                    if folder.isCopying { Text("Working…") }
                    else if let note = folder.accessNote { Text(note.rawValue) }
                    else if let count = folder.itemCount { Text("Inbox · \(count)").monospacedDigit() }
                    else { Text("Inbox") }
                }.font(SettingsStyle.note).foregroundStyle(.secondary)
                Image(systemName: "arrow.up.right").font(SettingsStyle.statusSymbol).foregroundStyle(.secondary)
            }
            .lineLimit(1).padding(.horizontal, 13).frame(minHeight: 50)
            .panelRowBackground(active: false, hover: hovered, accent: .ccAccent)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { hovered = $0 }.help(folder.finderURL.path)
    }
}
