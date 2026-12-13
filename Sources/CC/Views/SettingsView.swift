import AppKit
import SwiftUI

@MainActor
struct SettingsView: View {
    @ObservedObject var openingPreferences: ShelfOpenPreferences
    @ObservedObject var soundPreferences: ShelfSoundPreferences
    @ObservedObject var shortcutPreferences: ShortcutPreferences
    @ObservedObject var agentTools: AgentToolsStatusController
    let shortcutController: ShortcutController
    @ObservedObject var updates: AppUpdateController
    let onClose: () -> Void

    private enum Details { case opening, tools, updates }
    @State private var expanded: Details?
    static let helpURL = URL(string: "https://github.com/hayashiii-ghub/cc#readme")!
    private static let wordmark = SettingsWordmark(
        punctuationWidth: 4.25,
        light: Color(red: 0.19, green: 0.43, blue: 0.80),
        dark: Color(red: 0.55, green: 0.73, blue: 0.98)
    )

    private var needsAttention: Bool {
        agentTools.report?.isConfigured == false || agentTools.errorMessage != nil
    }

    var body: some View {
        PanelChrome(title: "cc:", titleIcon: Self.wordmark, onClose: onClose) {
            VStack(spacing: 13) {
                if needsAttention {
                    SettingsSection {
                        setupRow
                        if expanded == .tools { agentToolRows }
                    }
                }
                shortcuts
                SettingsSection {
                    SettingsDisclosure(
                        title: "Open with",
                        value: openingPreferences.mappings.isEmpty ? "macOS Default" : "\(openingPreferences.mappings.count) custom",
                        isExpanded: $expanded.disclosure(.opening)
                    )
                    if expanded == .opening {
                        ShelfOpeningSettings(preferences: openingPreferences)
                    }
                    if !needsAttention {
                        SettingsDisclosure(
                            title: "AI Tools",
                            value: agentTools.report?.isConfigured == true ? "3 connected" : "Checking…",
                            isExpanded: $expanded.disclosure(.tools)
                        )
                        if let message = agentTools.operationMessage { SettingsNote(message) }
                        if expanded == .tools { agentToolRows }
                    }
                }
                SystemSettingsSection(updates: updates, showsUpdates: $expanded.disclosure(.updates),
                                      isBusy: agentTools.isWorking)
                SettingsActions(appName: "cc:", helpURL: Self.helpURL, isBusy: agentTools.isWorking)
            }
            .font(.system(size: 14))
            .padding([.horizontal, .bottom], 4)
            .padding(.top, 6)
        } footer: {
            SettingsFooter(updates: updates)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            agentTools.refresh()
        }
    }

    private var setupRow: some View {
        HStack(spacing: 0) {
            SettingsDisclosure(
                title: "AI Tools", detail: setupDetail,
                isWarning: agentTools.errorMessage != nil || reviewReason != nil,
                isExpanded: $expanded.disclosure(.tools)
            )
            if let path = agentTools.report?.blockerPath {
                Button("Show in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                }
            } else if agentTools.report?.canSetUp == true {
                Button(agentTools.setupTitle) { agentTools.setUp() }
                    .buttonStyle(.borderedProminent)
                    .disabled(!agentTools.canSetUp)
            } else {
                Button("Check Again") { agentTools.refresh() }
                    .disabled(agentTools.isWorking)
            }
        }
        .padding(.trailing, 12)
        .padding(.vertical, 5)
    }

    private var setupDetail: String {
        if agentTools.isWorking { return agentTools.message }
        if let message = agentTools.errorMessage ?? agentTools.report?.blocker ?? reviewReason { return message }
        if agentTools.report?.status == .notInstalled { return "Connect Codex, Claude Code and Antigravity." }
        return agentTools.message
    }

    private var shortcuts: some View {
        SettingsSection {
            if shortcutPreferences.values.addFinderSelection == nil {
                HStack(spacing: 12) {
                    Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
                        GridRow {
                            Text("Tap").foregroundStyle(.secondary)
                            Text("Show or hide shelf")
                        }
                        GridRow {
                            Text("Hold").foregroundStyle(.secondary)
                            Text("Add Finder selection")
                        }
                    }
                    Spacer(minLength: 0)
                    recorder(for: .toggleShelf, name: "Shelf")
                }
                .settingsCell()
                .frame(minHeight: 66)
            } else {
                SettingsRow("Show shelf") {
                    recorder(for: .toggleShelf, name: "Show or Hide Shelf")
                }
                .frame(minHeight: 46)
                SettingsRow("Add Finder selection") {
                    recorder(for: .addFinderSelection, name: "Add Finder Selection")
                }
                .frame(minHeight: 46)
            }
            if shortcutPreferences.values != .defaults {
                let binding = ShortcutConfiguration.defaults.toggleShelf
                ShortcutResetButton(shortcut: binding.keycaps.joined(), spokenShortcut: binding.accessibilityString) {
                    shortcutController.restoreDefaults()
                }
            }
            if let message = shortcutPreferences.errorMessage {
                SettingsNote(message, isWarning: true)
                    .accessibilityLabel("Shortcut error: \(message)")
            }
        }
    }

    private func recorder(for action: ShelfShortcut, name: String) -> some View {
        ShortcutRecorder(
            binding: shortcutPreferences.values.binding(for: action),
            isRecording: shortcutPreferences.recordingAction == action,
            actionName: name,
            onBegin: { shortcutController.beginRecording(action) },
            onCancel: { shortcutController.cancelRecording(action) },
            onRecord: { shortcutController.setShortcut($0, for: action) }
        )
    }

    @ViewBuilder private var agentToolRows: some View {
        let tools: [(title: String, status: AgentToolsReport.Status)] = [
            ("cc-shelf command", agentTools.report?.cli ?? .unknown),
            ("Codex", agentTools.report?.codex ?? .unknown),
            ("Claude Code", agentTools.report?.claude ?? .unknown),
            ("Antigravity", agentTools.report?.antigravity ?? .unknown)
        ]
        // The installer checks in this order and reports the first thing in its way, so the
        // explanation belongs under the first tool that needs review.
        let blocked = tools.first { $0.status == .blocked || $0.status == .userModified }?.title
        ForEach(tools, id: \.title) { tool in
            toolStatus(tool.title, status: tool.status,
                       detail: tool.title == blocked ? agentTools.report?.blocker : nil)
        }
        SettingsToggle("Sound when agents add items", isOn: $soundPreferences.isEnabled)
        Button("Check AI Tools") { agentTools.refresh() }
            .disabled(agentTools.isWorking)
            .buttonStyle(.link)
            .settingsCell()
    }

    private var reviewReason: String? {
        guard !agentTools.isWorking, let report = agentTools.report else { return nil }
        switch report.status {
        case .userModified, .blocked, .unknown: return report.message
        case .upToDate: return report.isConfigured ? nil : report.message
        case .notInstalled, .outdated: return nil
        }
    }

    private func toolStatus(_ title: String, status: AgentToolsReport.Status, detail: String?) -> some View {
        let needsReview = status == .blocked || status == .userModified
        return SettingsRow(title, detail: detail, isWarning: true) {
            HStack(spacing: 6) {
                Text(toolStatusTitle(status))
                    .font(SettingsStyle.caption)
                Image(systemName: toolStatusSymbol(status))
                    .font(SettingsStyle.statusSymbol)
                    .accessibilityHidden(true)
            }
            .foregroundStyle(needsReview ? Color.orange : Color.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private func toolStatusSymbol(_ status: AgentToolsReport.Status) -> String {
        switch status {
        case .upToDate: "checkmark"
        case .notInstalled: "circle"
        case .outdated: "arrow.triangle.2.circlepath"
        case .userModified, .blocked: "exclamationmark.triangle"
        case .unknown: "questionmark.circle"
        }
    }

    private func toolStatusTitle(_ status: AgentToolsReport.Status) -> String {
        switch status {
        case .upToDate: "Connected"
        case .notInstalled: "Not set up"
        case .outdated: "Update available"
        case .userModified, .blocked: "Needs review"
        case .unknown: "Unavailable"
        }
    }
}
