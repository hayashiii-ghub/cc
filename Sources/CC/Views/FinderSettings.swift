import CCCore
import SwiftUI

@MainActor
struct FinderSettings: View {
    enum Page: String, CaseIterable {
        case shortcuts = "Shortcuts"
        case agents = "AI Tools"
        case about = "About cc:"
    }

    @ObservedObject var folder: BoxController
    @ObservedObject var tools: AgentToolsStatusController
    @ObservedObject var updates: AppUpdateController
    @ObservedObject var navigation: SettingsNavigation<Page>
    @ObservedObject var menuBar: MenuBarPreference
    let shortcuts: ShortcutController
    @ObservedObject var preferences: ShortcutPreferences
    let close: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var folderHovered = false

    var body: some View {
        SettingsWorkspace(appName: "cc:", helpURL: CCApplication.helpURL, pages: Page.allCases,
                          selected: $navigation.page, accent: .ccAccent, isBusy: folder.isCopying || tools.isWorking,
                          onClose: close) {
            CCWordmark(width: 33)
        } basics: {
            PreferenceGroup {
                HStack(spacing: 10) {
                    Button(action: folder.open) {
                        HStack(spacing: 9) {
                            Image(nsImage: folder.icon ?? NSWorkspace.shared.icon(for: .folder))
                                .resizable().interpolation(.high).frame(width: 34, height: 34)
                                .scaleEffect(folderHovered && !reduceMotion ? 1.08 : 1)
                                .offset(y: folderHovered && !reduceMotion ? -1 : 0)
                                .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: folderHovered)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Open in Finder")
                                    .foregroundStyle(folderHovered ? Color.ccAccent : .primary)
                                HStack(spacing: 4) {
                                    Text((folder.box.root.path as NSString).abbreviatingWithTildeInPath)
                                        .truncationMode(.middle)
                                    if folder.isCopying {
                                        Text("· Copying…").fixedSize()
                                    } else if let note = folder.accessNote {
                                        Text("· \(note.rawValue)").fixedSize()
                                    } else if let count = folder.itemCount {
                                        Text(count == 1 ? "· 1 item" : "· \(count) items")
                                            .monospacedDigit().fixedSize()
                                    }
                                }
                                .font(SettingsStyle.note).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .onHover { folderHovered = $0 }
                    .help(folder.box.root.path)
                    Button("Change…", action: folder.chooseFolder)
                        .buttonStyle(ClipLinkButton()).disabled(folder.isCopying)
                }
                .padding(.vertical, 11).padding(.horizontal, 13)
                PreferenceSwitch(menuBar: $menuBar.isVisible, hiddenHint: "Reopen cc: to access Settings.")
                LoginPreference()
            }
        } value: { item in
            switch item {
            case .shortcuts:
                Text(preferences.values.openFolder.displayString)
                    .accessibilityLabel(preferences.values.openFolder.accessibilityString)
            case .agents:
                if tools.report?.isNewSetup == true && !tools.isWorking {
                    Text("Set Up").foregroundStyle(.tint)
                } else {
                    Text(tools.connectionSummary)
                }
            case .about: AboutVersion(updates: updates)
            }
        } actions: { item in
            if item == .agents {
                Button(action: tools.refresh) { Image(systemName: "arrow.clockwise") }
                    .disabled(tools.isWorking)
                    .accessibilityLabel("Check AI Tools").help("Check AI Tools")
            }
        } detail: { item in
            switch item {
            case .shortcuts:
                ShortcutSettings(controller: shortcuts, preferences: preferences)
            case .agents:
                AgentConnections(tools: tools, setupFolder: folder.box.root, dismiss: { navigation.page = nil })
            case .about:
                AppAbout(updates: updates, helpURL: CCApplication.helpURL,
                         releasesURL: URL(string: "https://github.com/hayashiii-ghub/cc/releases")!,
                         isBusy: folder.isCopying || tools.isWorking) { CCWordmark(width: 42) }
            }
        }
        .onChange(of: tools.isWorking, initial: true) {
            if !tools.isWorking, let report = tools.report, report.status != .unknown {
                navigation.showSetupOnce(.agents, needed: report.isNewSetup)
            }
        }
        .background {
            Button("Copy Files…", action: folder.chooseFiles)
                .keyboardShortcut("o").disabled(folder.isCopying).hidden()
        }
        .onAppear {
            tools.refresh()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            tools.refresh()
        }
    }
}
