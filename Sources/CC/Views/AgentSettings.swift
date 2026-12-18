import SwiftUI

struct AgentSettings: View {
    @ObservedObject var tools: AgentToolsStatusController
    @ObservedObject var sound: ShelfSoundPreferences
    @AppStorage("cc.rex") private var rex = true

    private var summary: String? {
        if tools.isInstalling { return "連携を設定しています…" }
        if tools.isChecking { return "連携状況を確認しています…" }
        if let error = tools.errorMessage { return error }
        if tools.operationMessage != nil { return "設定が完了しました。AIで新しいセッションを開いてください。" }
        if let reason = tools.report?.blocker { return reason }
        guard let report = tools.report else { return "連携状況を確認しています…" }
        if report.isConfigured { return nil }
        switch report.status {
        case .upToDate: return "連携状況をもう一度確認してください。"
        case .notInstalled: return "このMacのAIに、cc: に保存した資料を渡せるようにします。"
        case .outdated: return "連携ツールの更新があります。"
        case .userModified: return "変更済みのスキルがあります。設定前に内容を確認してください。"
        case .blocked: return "既存のファイルやリンクを確認してください。"
        case .unknown: return "連携状況を確認できませんでした。"
        }
    }

    var body: some View {
        PreferenceGroup {
            PreferenceRow("連携状況", detail: summary) {
                if tools.isWorking {
                    ProgressView().controlSize(.small)
                } else {
                    if let path = tools.report?.blockerPath {
                        Button("Finderで表示") {
                            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                        }.buttonStyle(ClipLinkButton())
                    } else if tools.report?.canSetUp == true {
                        Button(tools.report?.status == .outdated ? "更新" : "セットアップ", action: tools.setUp)
                            .buttonStyle(ClipPrimaryButton()).disabled(!tools.canSetUp)
                    }
                    Button(action: tools.refresh) {
                        Image(systemName: "arrow.clockwise").font(ShelfType.toolbar).shelfIcon("連携状況を再確認")
                    }.buttonStyle(ClipSecondaryButton(horizontalPadding: 0))
                }
            }
            status("cc-shelf", tools.report?.cli)
            status("Codex", tools.report?.codex)
            status("Claude Code", tools.report?.claude)
            status("Antigravity", tools.report?.antigravity)
        }
        PreferenceGroup {
            PreferenceSwitch("AIからの受信音", isOn: $sound.isEnabled)
            PreferenceSwitch("宛先にRexのペインを表示", isOn: $rex)
        }
    }

    private func status(_ title: String, _ status: AgentToolsReport.Status?) -> some View {
        let mark: (String, String, Color) = switch status {
        case .upToDate: ("設定済み", "checkmark.circle.fill", .green)
        case .notInstalled: ("未設定", "circle", .secondary)
        case .outdated: ("更新あり", "arrow.triangle.2.circlepath", .orange)
        case .blocked, .userModified: ("要確認", "exclamationmark.triangle", .orange)
        case .unknown: ("確認できません", "questionmark.circle", .secondary)
        case nil: ("確認中", "ellipsis", .secondary)
        }
        return PreferenceRow(title) {
            HStack(spacing: 7) {
                if status != .upToDate { Text(mark.0).font(ShelfType.note).foregroundStyle(.secondary) }
                Image(systemName: mark.1).foregroundStyle(mark.2).frame(width: 15)
                    .accessibilityLabel(mark.0).accessibilityHidden(status != .upToDate).help(mark.0)
            }
        }
    }
}
