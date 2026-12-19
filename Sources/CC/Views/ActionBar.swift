import SwiftUI

struct ShelfUndoBar: View {
    @ObservedObject var model: ShelfSession
    let edge: ShelfLayout.UndoPlacement.Edge
    @Environment(\.accessibilityReduceTransparency) private var opaque

    var body: some View {
        HStack(spacing: 6) {
            Text(model.undoMessage)
                .font(ShelfType.action).lineLimit(1)
            Spacer(minLength: 0)
            Button(action: model.undoRemoval) {
                HStack(spacing: 5) {
                    Text("元に戻す")
                    Text("⌘ Z").foregroundStyle(.secondary)
                }
                .font(ShelfType.note.weight(.semibold))
                .padding(.horizontal, 10).frame(height: 27)
                .background(Color.primary.opacity(0.1), in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("元に戻す").help("元に戻す（⌘Z）")
        }
        .padding(.leading, 14).padding(.trailing, 6)
        .frame(height: ShelfLayout.UndoPlacement.barHeight)
        .frame(maxHeight: .infinity, alignment: edge == .bottom ? .bottom : .top)
        .background {
            let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
            shape.fill(Color(nsColor: .windowBackgroundColor).opacity(opaque ? 1 : 0.96))
                .overlay { shape.strokeBorder(Color.primary.opacity(0.17)) }
        }
    }
}

@MainActor
struct ActionBar: View {
    @ObservedObject var model: ShelfSession

    var body: some View {
        HStack(spacing: 8) {
            if let request = model.pendingRemoval {
                if model.tab == .history {
                    let drafts = model.composer.hasUnsavedDrafts ? "と下書き" : ""
                    Text("履歴\(request.ids.count)件\(drafts)を消去？").lineLimit(2)
                } else {
                    Text("cc: を全件消去？")
                }
                Spacer(minLength: 0)
                Button("取消", action: model.cancelRemoval)
                    .buttonStyle(ClipSecondaryButton())
                Button("消去", role: .destructive, action: model.confirmRemoval)
                    .buttonStyle(.borderedProminent).tint(.red)
            } else if model.composer.picking {
                Text("素材 \(model.composer.draft.items.count)件")
                Spacer()
                Button("選択を完了") { model.composer.picking = false }
                    .buttonStyle(ClipPrimaryButton()).help("選択を完了（⌘⇧A）")
            } else if let notice = model.notice {
                Text(notice).lineLimit(2).help(notice)
                Spacer(minLength: 0)
                Button { model.announce(nil) } label: { Image(systemName: "xmark").shelfIcon("閉じる") }
                    .buttonStyle(ClipIconButton())
            } else if model.tab == .shelf && model.selected.count <= 1 && !model.multiple {
                if model.detail == .preview, let row = model.focused {
                    let isRequest = row.handoff != nil
                    Group {
                        if isRequest {
                            Button(action: model.deleteFromList) {
                                Label("依頼ごと削除", systemImage: "trash").frame(height: 28)
                                    .contentShape(Rectangle())
                            }
                        } else {
                            Button(action: model.deleteFromList) {
                                Image(systemName: "trash").accessibilityLabel("削除")
                            }.buttonStyle(ClipIconButton())
                        }
                    }
                    .disabled(model.busy)
                    .help(isRequest ? "依頼・素材・返信をまとめて削除（⌫）" : "削除（⌫）")
                }
                Spacer()
                if !model.isEditing {
                    Button { model.handoff([]) } label: { Label("新しい依頼", systemImage: "square.and.pencil") }
                        .foregroundStyle(Color.ccAccent).help("新しい依頼（⌘N）")
                }
            } else if !model.visible.isEmpty {
                if model.multiple || model.selected.count > 1 {
                    Button { model.clearSelection() } label: {
                        Label("\(model.selected.count)件を選択中", systemImage: "xmark.circle.fill")
                    }
                } else {
                    Button {
                        if model.selected.isEmpty, let first = model.focused { model.toggle(first.id) }
                        model.multiple = true
                    } label: { Label("複数選択", systemImage: "checklist") }
                        .help("⌘クリックで複数選択")
                }
                Spacer(minLength: 2)
                if !model.selected.isEmpty {
                    Button { model.copy() } label: { Label("コピー", systemImage: "doc.on.doc") }
                        .buttonStyle(ClipLinkButton())
                        .help("コピー（⌘C）")
                }
                if model.tab != .downloads, model.detail == .preview,
                   !model.multiple || !model.selected.isEmpty {
                    let label = model.tab == .pins ? "ピンを外す" : "削除"
                    Button(action: model.deleteFromList) {
                        Image(systemName: model.tab == .pins ? "pin.slash" : "trash")
                    }.buttonStyle(ClipIconButton()).accessibilityLabel(label)
                        .help("\(label)（⌫）").disabled(model.busy)
                }
            } else if model.tab == .history {
                Button { model.history.isEnabled.toggle() } label: {
                    Label(model.history.isEnabled ? "記録を一時停止" : "記録を再開",
                          systemImage: model.history.isEnabled ? "pause" : "play")
                }
                Spacer()
            } else {
                Spacer()
            }
        }
        .font(ShelfType.action).buttonStyle(.plain).labelStyle(ShelfLabelStyle())
        .padding(.horizontal, 16).lineLimit(1)
    }
}
