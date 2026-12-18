import SwiftUI

struct ShortcutSettings: View {
    let controller: ShortcutController
    @ObservedObject var preferences: ShortcutPreferences
    @State private var showsMore = false

    var body: some View {
        PreferenceGroup("棚の呼び出し") {
            let combined = preferences.values.addFinderSelection == nil
            PreferenceRow("棚を開く・閉じる", detail: combined
                ? "Finderで長押しすると、選択項目をcc: に追加します。" : nil) {
                recorder(.toggleShelf, "棚の表示")
            }
            if !combined {
                PreferenceRow("Finderの選択項目を追加") { recorder(.addFinderSelection, "Finderから追加") }
            }
            if preferences.values != .defaults {
                Button("標準の ⌥C に戻す") { controller.restoreDefaults() }
                    .buttonStyle(ClipLinkButton()).settingsCell()
            }
            if let message = preferences.errorMessage { SettingsNote(message, isWarning: true) }
        }
        PreferenceGroup("棚を開いているとき") {
            PreferenceRow("選択した項目を編集", detail: "編集後のコピーを履歴に保存") {
                KeyCaps(keys: ["⌘", "E"])
            }
            PreferenceRow("画面の色を取得") {
                KeyCaps(keys: ["⌃", "⌘", "C"])
            }
            PreferenceRow("画面の文字を抽出", detail: "選択範囲から履歴に保存") {
                KeyCaps(keys: ["⌃", "⌘", "S"])
            }
        }
        DisclosureGroup("キー操作一覧", isExpanded: $showsMore) {
            ShelfKeyGuide()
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

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            section("移動と検索", [
                ("cc:・履歴・ピン・ダウンロード", ["⌘", "1〜4"]),
                ("次のタブ", ["⌃", "Tab"]), ("前のタブ", ["⌃", "⇧", "Tab"]),
                ("検索", ["⌘", "F"]), ("検索から一覧へ", ["↓"]),
                ("項目を移動", ["↑↓"]), ("範囲選択", ["⇧", "↑↓"]),
                ("複数選択", ["⌘", "クリック"]), ("すべて選択", ["⌘", "A"])
            ]).id(SectionID.navigation)
            section("項目の操作", [
                ("cc: で編集・開く", ["Return"]),
                (returnPaste ? "ほかのタブで貼り付け" : "ほかのタブでコピー", ["Return"]),
                ("コピー", ["⌘", "C"]), ("編集", ["⌘", "E"]), ("編集内容を保存", ["⌘", "S"]),
                ("ピン留め・解除", ["⌘", "P"]), ("削除・ピンを外す", ["⌫"]),
                ("削除を元に戻す", ["⌘", "Z"])
            ]).id(SectionID.items)
            section("AIとの受け渡し", [
                ("新しい依頼", ["⌘", "N"]), ("選んだ素材をAIに渡す", ["⌘", "↩"]),
                ("依頼中に素材を追加・完了", ["⌘", "⇧", "A"]),
                ("依頼を保存", ["⌘", "S"]), ("依頼文をコピー", ["⌘", "⇧", "C"]),
                ("素材・返信を切り替え", ["⌥", "←→"]),
                ("cc: にファイルを追加", ["⌘", "O"]), ("cc: に貼り付け", ["⌘", "V"])
            ]).id(SectionID.handoff)
            section("表示とツール", [
                ("拡大・元に戻す", ["Space"]), ("画面の文字を抽出", ["⌃", "⌘", "S"]),
                ("画面の色を取得", ["⌃", "⌘", "C"]), ("設定", ["⌘", ","]),
                ("キー操作", ["⌘", "/"]), ("戻る", ["Esc"]), ("棚を閉じる", ["⌘", "W"])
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
