import AppKit
import SwiftUI

enum SettingsPage: String, CaseIterable, Identifiable {
    case home = "設定"
    case clipboard = "クリップボード"
    case shortcuts = "ショートカット"
    case agents = "AI連携"
    case about = "cc: について"

    var id: Self { self }
    static let details = allCases.filter { $0 != .home }
}

@MainActor
struct SettingsView: View {
    @ObservedObject var model: ShelfSession
    let shortcutController: ShortcutController
    @ObservedObject var agentTools: AgentToolsStatusController
    @ObservedObject var updates: AppUpdateController
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var focused: SettingsPage?
    @State private var hovered: SettingsPage?
    static let helpURL = URL(string: "https://github.com/hayashiii-ghub/cc#readme")!

    var body: some View {
        if let page = model.settingsPage {
            ShelfSplitView(layout: model.layout, detailOnLeft: model.detailOnLeft, showsDetail: model.showsBothPanes) {
                home(selected: page)
            } detail: {
                detail(page)
            }
            .onAppear { agentTools.refresh() }
            .onDisappear { updates.clearResult() }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                agentTools.refresh()
            }
        }
    }

    private func home(selected: SettingsPage) -> some View {
        VStack(spacing: 0) {
            GlassEffectContainer(spacing: 4) {
                HStack(spacing: 10) {
                    Button(action: model.dismissSettings) {
                        Image(systemName: "chevron.left")
                            .shelfIcon("棚に戻る", help: selected == .home ? "棚に戻る（Esc）" : "棚に戻る（⌘W）")
                    }
                    .foregroundStyle(Color(nsColor: .labelColor)).shelfCapsule()
                    Text("設定").font(ShelfType.title).accessibilityAddTraits(.isHeader)
                    Spacer()
                    ShelfWordmark()
                    ShelfExpandButton(model: model)
                        .focused($focused, equals: .home)
                        .foregroundStyle(Color(nsColor: .labelColor)).shelfCapsule()
                }
                .font(ShelfType.toolbar)
            }
            .padding(.horizontal, 13).frame(height: 52)
            .background { WindowMoveBackground() }
            ScrollViewReader { reader in
                ShelfScrollView {
                    VStack(spacing: 12) {
                        GeneralPreferences(store: model.store, expanded: model.expanded).id(SettingsPage.home)
                        PreferenceGroup {
                            ForEach(SettingsPage.details) { page in
                                row(page, active: page == selected).id(page)
                            }
                        }
                    }
                    .font(ShelfType.action)
                    .padding(.horizontal, 13).padding(.vertical, 3)
                }
                .onChange(of: selected, initial: true) { _, page in
                    focused = page
                    reader.scrollTo(page)
                }
            }
            if selected == .home && updates.isConfigured { SettingsFooter(updates: updates) }
            HStack {
                Link(destination: Self.helpURL) {
                    Label("使い方", systemImage: "questionmark.circle")
                }
                Spacer()
                Button { NSApp.terminate(nil) } label: {
                    Label("cc: を終了", systemImage: "power")
                }.disabled(agentTools.isWorking)
            }
            .font(ShelfType.note).foregroundStyle(.secondary)
            .padding(.horizontal, 20).frame(height: 42)
        }
        .buttonStyle(.plain).labelStyle(ShelfLabelStyle())
    }

    private func row(_ page: SettingsPage, active: Bool) -> some View {
        Button { model.showSettings(active ? .home : page) } label: {
            HStack(spacing: 10) {
                Text(page.rawValue)
                    .font(active ? ShelfType.primaryAction : ShelfType.action)
                    .layoutPriority(1)
                Spacer(minLength: 4)
                Group {
                    switch page {
                    case .home: EmptyView()
                    case .clipboard:
                        Text(model.history.needsAccess ? "要許可" : model.history.isEnabled ? "記録中" : "停止中")
                    case .shortcuts: ShelfShortcutValue(preferences: shortcutController.preferences)
                    case .agents: Text(agentStatus)
                    case .about: Text(AboutSettings.version)
                    }
                }
                .font(ShelfType.note).foregroundStyle(.secondary)
                Image(systemName: model.detailOnLeft ? "chevron.left" : "chevron.right")
                    .font(ShelfType.metadata).foregroundStyle(active ? Color.ccAccent : .secondary)
                    .accessibilityHidden(true)
            }
            .lineLimit(1)
            .padding(.horizontal, 13).frame(height: model.expanded ? 54 : 40)
            .shelfRowBackground(active: active, hover: hovered == page || (!active && focused == page))
            .contentShape(Rectangle())
        }
        .focused($focused, equals: page)
        .focusEffectDisabled()
        .onKeyPress(.space, phases: .down) { _ in
            model.expanded.toggle()
            return .handled
        }
        .onHover { over in
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.14)) {
                if over { hovered = page } else if hovered == page { hovered = nil }
            }
        }
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private var agentStatus: String {
        if agentTools.isInstalling { return "設定中" }
        if agentTools.isChecking { return "確認中" }
        if agentTools.errorMessage != nil { return "要確認" }
        guard let report = agentTools.report else { return "確認中" }
        if report.isConfigured { return "設定済み" }
        if report.canSetUp { return report.status == .outdated ? "更新あり" : "未設定" }
        return "要確認"
    }

    private func detail(_ page: SettingsPage) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text(page.rawValue).font(ShelfType.title).accessibilityAddTraits(.isHeader)
                Spacer()
                Button(action: model.backInSettings) {
                    Image(systemName: "xmark").font(ShelfType.action)
                        .shelfIcon("詳細を閉じる", help: "詳細を閉じる（Esc）")
                }
                .buttonStyle(ClipSecondaryButton(horizontalPadding: 0))
            }
            .padding(.leading, 4).padding(.bottom, 10)
            .background { WindowMoveBackground() }
            ShelfScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    switch page {
                    case .home: EmptyView()
                    case .clipboard: ClipboardPreferences(history: model.history)
                    case .shortcuts:
                        ShortcutSettings(controller: shortcutController, preferences: shortcutController.preferences)
                    case .agents: AgentSettings(tools: agentTools, sound: model.store.soundPreferences)
                    case .about: AboutSettings(updates: updates, isBusy: agentTools.isWorking)
                    }
                }
                .font(ShelfType.action)
                .padding(.vertical, 3)
            }
            .id(page)
            if updates.isConfigured || page == .about { SettingsFooter(updates: updates) }
        }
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
            PreferenceSwitch("コピー履歴を記録", detail: history.needsAccess
                ? "システム設定でクリップボードへのアクセスを許可してください。"
                : "アプリ終了まで、このMacに直近\(ClipboardHistory.limit)件を保存。",
                isOn: $history.isEnabled)
            PreferenceSwitch("コピー元のアイコンを表示", isOn: $sources)
        }
        PreferenceGroup {
            PreferenceSwitch("画像から文字を読み取る", detail: "このMac上で処理します。", isOn: $ocr)
        }
    }
}

private struct GeneralPreferences: View {
    @ObservedObject var store: ShelfStore
    let expanded: Bool
    @AppStorage("cc.returnPaste") private var returnPaste = true
    @State private var opensAtLogin = LaunchAtLogin.isEnabled
    @State private var loginError: String?

    var body: some View {
        let pasteHelp = "履歴・ピン・ダウンロードで有効です。オフにするとコピーします。"
        PreferenceGroup {
            PreferenceSwitch("棚を開いたままにする", isOn: $store.staysOpen)
                .frame(minHeight: expanded ? 54 : 40)
            PreferenceSwitch("Returnで貼り付け", detail: expanded ? pasteHelp : nil, isOn: $returnPaste)
                .help(pasteHelp)
            PreferenceSwitch("ログイン時に起動", isOn: Binding(
                get: { opensAtLogin },
                set: { requested in
                    do {
                        try LaunchAtLogin.setEnabled(requested)
                        loginError = nil
                    } catch { loginError = error.localizedDescription }
                    opensAtLogin = LaunchAtLogin.isEnabled
                }
            )).frame(minHeight: expanded ? 54 : 40)
            if let loginError { SettingsNote(loginError, isWarning: true) }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            opensAtLogin = LaunchAtLogin.isEnabled
        }
    }
}

private struct AboutSettings: View {
    @ObservedObject var updates: AppUpdateController
    let isBusy: Bool

    static var version: String {
        guard let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
              version != "0.0.0" else { return "開発版" }
        return version
    }

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                ShelfWordmark(width: 67).frame(height: 28)
                Text(Self.version)
                    .font(ShelfType.note).foregroundStyle(.secondary)
            }
            Spacer()
            if updates.isConfigured {
                Button("アップデートを確認…", action: updates.checkForUpdates)
                    .buttonStyle(ClipSecondaryButton())
                    .disabled(!updates.canCheckForUpdates || isBusy)
            }
        }.padding(.horizontal, 12).padding(.top, 12)
        if updates.isConfigured {
            PreferenceGroup("アップデート") {
                PreferenceSwitch("自動でアップデートを確認", isOn: $updates.checksAutomatically)
                if updates.checksAutomatically {
                    PreferenceSwitch("自動でインストール", detail: "バックグラウンドで取得し、cc: の終了時に適用します。",
                                     isOn: $updates.installsAutomatically)
                }
            }
        }
        PreferenceGroup("サポート") {
            PreferenceRow("使い方") {
                Link(destination: SettingsView.helpURL) { Label("GitHub", systemImage: "arrow.up.right") }
                    .buttonStyle(ClipLinkButton())
            }
            PreferenceRow("更新履歴") {
                Link(destination: URL(string: "https://github.com/hayashiii-ghub/cc/releases")!) {
                    Label("リリース", systemImage: "arrow.up.right")
                }
                    .buttonStyle(ClipLinkButton())
            }
        }
    }
}
