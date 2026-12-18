import SwiftUI

struct KeyCaps: View {
    let keys: [String]

    var body: some View {
        HStack(spacing: 4) {
            ForEach(keys.indices, id: \.self) { index in
                Text(verbatim: keys[index]).font(.system(size: 11, weight: .semibold))
                    .padding(.horizontal, 4).frame(minWidth: 20, minHeight: 20)
                    .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(.primary.opacity(0.22)))
            }
        }
        .foregroundStyle(.secondary)
        .fixedSize()
    }
}

@MainActor
struct ShelfOptions: View {
    @ObservedObject var model: ShelfSession
    private var store: ShelfStore { model.store }
    @FocusState private var focusedRow: String?
    @State private var hoveredRow: String?

    var body: some View {
        VStack(spacing: 1) {
            row("画面の文字を抽出", "text.viewfinder", keys: ["⌃", "⌘", "S"], action: model.captureText)
                .keyboardShortcut("s", modifiers: [.command, .control])
            row("画面の色を取得", "eyedropper", keys: ["⌃", "⌘", "C"], action: model.sampleColor)
                .keyboardShortcut("c", modifiers: [.command, .control])
            separator
            row("新しい依頼", "square.and.pencil", keys: ["⌘", "N"]) { model.handoff([]) }
                .disabled(model.isEditing)
            row("「いつもの」を編集", "square.stack") { model.detail = .templates }
            if model.tab == .shelf {
                row("クリップボードから追加", "doc.on.clipboard", keys: ["⌘", "V"], action: model.paste)
                    .keyboardShortcut("v").disabled(model.busy)
                row("すべてフォルダに書き出す…", "folder", action: model.exportAll)
                    .disabled(model.busy || model.items.isEmpty)
            }
            separator
            row(model.history.isEnabled ? "履歴の記録を一時停止" : "履歴の記録を再開",
                model.history.isEnabled ? "pause.circle" : "play.circle") { model.history.isEnabled.toggle() }
            if model.tab == .history && !model.items.isEmpty && model.search == ShelfSearch() {
                row("履歴を消去…", "trash", action: model.requestClearHistory).disabled(model.busy)
            }
            row("開いたままにする", "pin", checked: store.staysOpen) { store.staysOpen.toggle() }
            separator
            row("キー操作", "keyboard", keys: ["⌘", "/"]) { model.detail = .shortcuts }
                .disabled(model.isEditing)
            row("設定…", "gearshape", keys: ["⌘", ","], action: model.showSettings)
                .keyboardShortcut(",")
        }
        .padding(6).frame(width: 292)
        .onChange(of: focusedRow) { hoveredRow = nil }
        .onExitCommand { model.showsOptions = false }
    }

    private var separator: some View { Divider().padding(.horizontal, 10).padding(.vertical, 5) }

    private func row(_ title: String, _ icon: String, keys: [String] = [], checked: Bool = false,
                     action: @escaping () -> Void) -> some View {
        Button {
            model.showsOptions = false
            DispatchQueue.main.async { action() }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: icon).font(.system(size: 15, weight: .medium)).frame(width: 20)
                Text(title).font(.system(size: 14, weight: .medium))
                Spacer()
                if checked { Image(systemName: "checkmark").foregroundStyle(Color.ccAccent) }
                if !keys.isEmpty { KeyCaps(keys: keys) }
            }
            .padding(.horizontal, 10).frame(height: 34).contentShape(Rectangle())
        }
        .buttonStyle(OptionStyle(highlighted: (hoveredRow ?? focusedRow) == title))
        .focused($focusedRow, equals: title)
        .focusEffectDisabled()
        .onHover { inside in
            if inside { hoveredRow = title }
            else if hoveredRow == title { hoveredRow = nil }
        }
        .accessibilityAddTraits(checked ? .isSelected : [])
    }

    private struct OptionStyle: ButtonStyle {
        @Environment(\.isEnabled) private var enabled
        let highlighted: Bool

        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .background(Color.primary.opacity(configuration.isPressed ? 0.15 : highlighted ? 0.085 : 0),
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .opacity(enabled ? 1 : 0.4)
        }
    }
}
