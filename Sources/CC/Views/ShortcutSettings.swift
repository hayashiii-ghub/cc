import SwiftUI

struct ShortcutSettings: View {
    let controller: ShortcutController
    @ObservedObject var preferences: ShortcutPreferences
    var usesFinder = false
    @State private var showsMore = false

    var body: some View {
        PreferenceGroup(usesFinder ? "Finder" : "Shelf") {
            let combined = preferences.values.addFinderSelection == nil
            let title = usesFinder ? "Open in Finder" : "Toggle shelf"
            let hint = usesFinder ? "Hold to copy files in Finder or text from Snippets." : "In Finder, hold to copy selected items."
            PreferenceRow(title, detail: combined ? hint : nil) {
                recorder(.toggleShelf, title)
            }
            if !combined {
                PreferenceRow("Add Finder selection", detail: usesFinder ? "Copies text from Snippets." : nil) {
                    recorder(.addFinderSelection, "Add Finder selection")
                }
            }
            if preferences.values != .defaults {
                Button("Reset to ⌥C") { controller.restoreDefaults() }
                    .buttonStyle(ClipLinkButton()).settingsCell()
            }
            if let message = preferences.errorMessage { SettingsNote(message, isWarning: true) }
        }
        if !usesFinder { shelfGuide }
    }

    @ViewBuilder private var shelfGuide: some View {
        PreferenceGroup("While the shelf is open") {
            PreferenceRow("Edit selection", detail: "Saves a copy in History.") {
                KeyCaps(keys: ["⌘", "E"])
            }
            PreferenceRow("Pick a screen color") {
                KeyCaps(keys: ["⌃", "⌘", "C"])
            }
            PreferenceRow("Capture screen text", detail: "Saves text in History.") {
                KeyCaps(keys: ["⌃", "⌘", "S"])
            }
        }
        DisclosureGroup("All shortcuts", isExpanded: $showsMore) {
            ShelfKeyGuide(english: true)
                .padding(.top, 8)
        }.padding(.horizontal, 12)
    }

    private func recorder(_ action: ShelfShortcut, _ name: String) -> some View {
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

struct ShelfKeyGuide: View {
    private typealias SectionID = ShelfSession.KeySection
    private typealias Entry = (title: String, keys: [String])
    @AppStorage("cc.returnPaste") private var returnPaste = true

    var english = false

    private func label(_ shelf: String, _ settings: String) -> String {
        english ? settings : shelf
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            section(label("移動と検索", "Navigation and search"), [
                (label("cc:・履歴・ピン・ダウンロード", "Switch tabs"), ["⌘", label("1〜4", "1–4")]),
                (label("次のタブ", "Next tab"), ["⌃", "Tab"]), (label("前のタブ", "Previous tab"), ["⌃", "⇧", "Tab"]),
                (label("検索", "Search"), ["⌘", "F"]), (label("検索から一覧へ", "Return to list"), ["↓"]),
                (label("項目を移動", "Move selection"), ["↑↓"]), (label("範囲選択", "Select a range"), ["⇧", "↑↓"]),
                (label("複数選択", "Select multiple items"), ["⌘", label("クリック", "Click")]), (label("すべて選択", "Select all"), ["⌘", "A"])
            ]).id(SectionID.navigation)
            section(label("項目の操作", "Items"), [
                (label("cc: で編集・開く", "Edit or open in cc:"), ["Return"]),
                (returnPaste ? label("ほかのタブで貼り付け", "Paste in other tabs") : label("ほかのタブでコピー", "Copy in other tabs"), ["Return"]),
                (label("コピー", "Copy"), ["⌘", "C"]), (label("編集", "Edit"), ["⌘", "E"]), (label("編集内容を保存", "Save edits"), ["⌘", "S"]),
                (label("ピン留め・解除", "Pin or unpin"), ["⌘", "P"]), (label("削除・ピンを外す", "Delete or unpin"), ["⌫"]),
                (label("削除を元に戻す", "Undo removal"), ["⌘", "Z"])
            ]).id(SectionID.items)
            section(label("AIとの受け渡し", "AI handoff"), [
                (label("新しい依頼", "New request"), ["⌘", "N"]), (label("選んだ素材をAIに渡す", "Send selection to AI"), ["⌘", "↩"]),
                (label("依頼中に素材を追加・完了", "Select attachments or finish"), ["⌘", "⇧", "A"]),
                (label("保存して依頼文をコピー", "Save and copy request"), ["⌘", "S"]), (label("依頼文をコピー", "Copy request"), ["⌘", "⇧", "C"]),
                (label("素材・返信を切り替え", "Browse files and replies"), ["⌥", "←→"]),
                (label("cc: にファイルを追加", "Add files to cc:"), ["⌘", "O"]), (label("cc: に貼り付け", "Paste into cc:"), ["⌘", "V"])
            ]).id(SectionID.handoff)
            section(label("表示とツール", "View and tools"), [
                (label("拡大・元に戻す", "Resize shelf"), ["Space"]), (label("画面の文字を抽出", "Capture screen text"), ["⌃", "⌘", "S"]),
                (label("画面の色を取得", "Pick a screen color"), ["⌃", "⌘", "C"]), (label("設定", "Settings"), ["⌘", ","]),
                (label("キー操作", "Shortcuts"), ["⌘", "/"]), (label("戻る", "Back"), ["Esc"]), (label("棚を閉じる", "Close shelf"), ["⌘", "W"])
            ]).id(SectionID.tools)
        }
    }

    private func section(_ title: String, _ items: [Entry]) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(ShelfType.action).foregroundStyle(.secondary)
            VStack(spacing: 0) {
                ForEach(items, id: \.title) { item in
                    HStack(spacing: 4) {
                        Text(item.title).font(ShelfType.body)
                        Spacer(minLength: 2)
                        KeyCaps(keys: item.keys)
                    }.frame(minHeight: 29)
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
        }
    }
}
