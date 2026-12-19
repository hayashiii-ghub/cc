import SwiftUI

@MainActor
struct ContentView: View {
    @ObservedObject var model: ShelfSession
    @AppStorage("cc.ocr") private var ocr = true
    let settings: SettingsView

    var body: some View {
        Group {
            if model.editingImage, let item = model.preview {
                ImageEditor(model: model, item: item).id(item.id)
                    // The hidden editor toolbar must not widen the single-pane settings overlay.
                    .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                    .modifier(ClipPanel())
            } else {
                workspace
            }
        }
        // Keeping the editor mounted preserves its unsaved text, image annotations and undo stack.
        .opacity(model.showsSettings ? 0 : 1)
        .allowsHitTesting(!model.showsSettings)
        .accessibilityHidden(model.showsSettings)
        .disabled(model.showsSettings)
        .overlay {
            if model.showsSettings { settings }
        }
        .font(ShelfType.body)
        .task(id: ocr ? model.history.items.map(\.id) : nil) {
            if ocr { await model.indexHistory() }
            else { model.history.clearIndex() }
        }
        .tint(.ccAccent)
    }

    private var workspace: some View {
        PanelSplitView(
            layout: model.layout, detailOnLeft: model.detailOnLeft, accent: .ccAccent, showsDetail: model.showsDetail,
            showsMarker: model.detail == .preview && model.pendingRemoval == nil && !model.showsDropTargets,
            isTargeted: model.isTargeted
        ) {
            VStack(spacing: 0) {
                ShelfToolbar(model: model).disabled(model.pendingRemoval != nil || model.composer.saving)
                if let error = model.store.storageError, model.tab == .shelf {
                    ShelfStorageErrorView(message: error, onRetry: model.store.refresh)
                } else if !model.visible.isEmpty {
                    ShelfContentView(model: model).disabled(model.pendingRemoval != nil || model.composer.saving)
                } else {
                    emptyState
                }
                Divider().padding(.horizontal, 12)
                ActionBar(model: model)
                    .frame(maxWidth: .infinity).frame(height: 46)
                    .background { WindowMoveBackground() }
            }
        } detail: {
            DetailPane(model: model).disabled(model.pendingRemoval != nil)
                .opacity(model.showsDropTargets ? 0 : 1)
                .allowsHitTesting(!model.showsDropTargets)
                .accessibilityHidden(model.showsDropTargets)
                .overlay {
                    if model.showsDropTargets { ShelfDropTargets(model: model) }
                }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 7) {
            Image(systemName: emptyIcon).font(.system(size: 22)).foregroundStyle(.secondary)
            if !model.items.isEmpty {
                Text("該当する項目はありません")
                Button("絞り込みを解除") { model.endSearch() }.buttonStyle(ClipLinkButton())
            } else {
                switch model.tab {
                case .shelf:
                    Text("ここに素材をドロップ")
                case .history:
                    if model.history.needsAccess {
                        Text("クリップボードへのアクセスが必要です")
                        Text("システム設定で cc: の許可を確認してください。").foregroundStyle(.secondary)
                    } else if model.history.isEnabled {
                        Text("コピー履歴はありません")
                    } else {
                        Text("履歴の記録を一時停止中")
                    }
                case .pins:
                    Text(model.library.pinError ?? "履歴から ⌘P でピン留め")
                case .downloads:
                    Text(model.library.downloadError ?? "最近のダウンロードはありません")
                    Button("Finderで開く") { NSWorkspace.shared.open(model.library.downloadsURL) }.buttonStyle(ClipLinkButton())
                }
            }
        }.font(ShelfType.body).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.horizontal, 16)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyIcon: String {
        if !model.items.isEmpty { return "magnifyingglass" }
        switch model.tab {
        case .history: return "clock"
        case .pins: return "pin"
        case .downloads: return "folder"
        case .shelf: return "arrow.up.right.and.arrow.down.left"
        }
    }
}

private struct ShelfDropTargets: View {
    @ObservedObject var model: ShelfSession
    @State private var draftTargeted = false
    @State private var pinTargeted = false

    var body: some View {
        VStack(spacing: 12) {
            target("依頼の下書きに追加", icon: "square.and.pencil", color: .ccAccent, active: draftTargeted)
                .onDrop(of: [ShelfDragPayload.typeIdentifier], isTargeted: $draftTargeted) { _ in
                    model.acceptItemDrop(.draft)
                }
            target("ピン留め", icon: "pin.fill", color: .orange, active: pinTargeted)
                .onDrop(of: [ShelfDragPayload.typeIdentifier], isTargeted: $pinTargeted) { _ in
                    model.acceptItemDrop(.pin)
                }
        }
    }

    private func target(_ label: String, icon: String, color: Color, active: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return VStack(spacing: 9) {
            Image(systemName: icon).font(.system(size: 24, weight: .medium)).foregroundStyle(color)
            Text(label).font(ShelfType.section)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(color.opacity(active ? 0.20 : 0.06), in: shape)
        .overlay {
            shape.strokeBorder(color.opacity(active ? 1 : 0.6),
                style: StrokeStyle(lineWidth: active ? 2 : 1, dash: active ? [] : [5, 4]))
        }
        .contentShape(shape)
    }
}
