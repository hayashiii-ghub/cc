import SwiftUI

@MainActor
struct ShelfToolbar: View {
    @ObservedObject var model: ShelfSession
    private var store: ShelfStore { model.store }
    @FocusState private var focusedTab: ShelfSession.Tab?
    @State private var pinTarget = false
    @State private var ccTarget = false

    private let actionsWidth: CGFloat = 74
    private var unread: Int { store.unreadRowIDs.count }

    var body: some View {
        GlassEffectContainer(spacing: 4) {
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    ShelfSearchBar(model: model)
                    HStack(spacing: 0) {
                        options
                        ShelfExpandButton(model: model)
                    }
                    .frame(width: actionsWidth).shelfCapsule()
                }
                HStack(spacing: 8) {
                    HStack(spacing: 2) {
                        tab(.shelf, "cc: 受け渡し", "⌘1", targeted: ccTarget) {
                            HStack(spacing: 4) {
                                ShelfWordmark()
                                if unread > 0 {
                                    Text(unread > 99 ? "99+" : "\(unread)")
                                        .font(ShelfType.metadata.bold()).monospacedDigit()
                                        .foregroundStyle(Color.ccOnAccent)
                                        .padding(.horizontal, 4).frame(minWidth: 16, minHeight: 16)
                                        .background(Color.ccAccent, in: Capsule())
                                }
                            }
                        }
                        .accessibilityValue(unread > 0 ? "未読\(unread)件" : "")
                        .onDrop(of: [ShelfDragPayload.typeIdentifier], isTargeted: $ccTarget) { drop($0, pin: false) }
                        tab(.history, "履歴", "⌘2") {
                            Image(systemName: model.history.isEnabled ? "clock" : "pause.circle")
                        }
                        tab(.pins, "ピン", "⌘3", targeted: pinTarget) {
                            Image(systemName: model.tab == .pins ? "pin.fill" : "pin")
                        }
                        .onDrop(of: [ShelfDragPayload.typeIdentifier], isTargeted: $pinTarget) { drop($0, pin: true) }
                        tab(.downloads, "ダウンロード", "⌘4") {
                            Image(systemName: model.tab == .downloads ? "arrow.down.circle.fill" : "arrow.down.circle")
                        }
                    }
                    .padding(3).shelfCapsule()
                    HStack(spacing: 0) {
                        Button(action: model.toggleLayout) {
                            Image(systemName: model.showsIcons ? "list.bullet" : "square.grid.2x2")
                                .shelfIcon(model.showsIcons ? "リストで表示" : "アイコンで表示")
                        }
                        if model.busy && model.pendingRemoval == nil {
                            ProgressView().controlSize(.small)
                        } else if model.tab == .shelf {
                            Button(action: model.chooseFiles) {
                                Image(systemName: "plus").shelfIcon("ファイルを追加", help: "ファイルを追加（⌘O）")
                            }
                        } else {
                            Button { model.handoff([]) } label: {
                                Image(systemName: "square.and.pencil").shelfIcon("新しい依頼", help: "新しい依頼（⌘N）")
                            }
                            .disabled(model.isEditing)
                        }
                    }
                    .frame(width: actionsWidth, height: 34).shelfCapsule()
                }
            }
        }
        .font(ShelfType.toolbar)
        .buttonStyle(.plain)
        .padding(.horizontal, 10).padding(.top, 4)
        .frame(height: ShelfLayout.headerHeight)
        .background { WindowMoveBackground() }
    }

    private func tab<Label: View>(_ tab: ShelfSession.Tab, _ name: String, _ shortcut: String, targeted: Bool = false,
                                   @ViewBuilder content: () -> Label) -> some View {
        let active = model.tab == tab
        return Button { model.selectTab(tab) } label: {
            content()
                .foregroundStyle(active || targeted ? Color.primary : Color.secondary)
                .frame(minWidth: tab == .shelf ? 74 : 38, maxWidth: .infinity, minHeight: 28)
                .background(targeted ? Color.ccAccent.opacity(0.24) : Color.primary.opacity(active ? 0.13 : 0), in: Capsule())
                .contentShape(Capsule())
        }
        .foregroundStyle(active ? Color.ccAccent : Color.primary)
        .focused($focusedTab, equals: tab).focusEffectDisabled()
        .shelfFocusRing(focusedTab == tab)
        .accessibilityLabel(name).accessibilityAddTraits(active ? .isSelected : [])
        .help("\(name)（\(shortcut)）")
    }

    private func drop(_ providers: [NSItemProvider], pin: Bool) -> Bool {
        guard !model.busy, let first = providers.first else { return false }
        if !model.draggedItems.isEmpty { return model.acceptItemDrop(pin ? .pin : .draft) }
        first.loadDataRepresentation(forTypeIdentifier: ShelfDragPayload.typeIdentifier) { data, _ in
            guard let data, let id = UUID(uuidString: String(decoding: data, as: UTF8.self)) else { return }
            Task { @MainActor in
                guard let item = model.visible.first(where: { model.material(for: $0).id == id }) else { return }
                let items = model.dragItems(for: item)
                if pin { model.pin(items, toggle: false) } else { model.handoff(items) }
            }
        }
        return true
    }

    private var options: some View {
        Button { model.showsOptions.toggle() } label: {
            Image(systemName: "ellipsis").font(.system(size: 16, weight: .semibold))
                .frame(width: 34, height: 34).contentShape(Rectangle())
                .background(Color.primary.opacity(model.showsOptions ? 0.1 : 0), in: Circle())
        }
        .accessibilityLabel("その他の操作").help("その他の操作")
        .popover(isPresented: $model.showsOptions, arrowEdge: .bottom) {
            ShelfOptions(model: model)
        }
    }
}

struct ShelfExpandButton: View {
    @ObservedObject var model: ShelfSession

    var body: some View {
        Button { model.expanded.toggle() } label: {
            Image(systemName: model.expanded ? "arrow.down.right.and.arrow.up.left" :
                "arrow.up.left.and.arrow.down.right")
                .frame(width: 34, height: 34).contentShape(Rectangle())
        }
        .help(model.expanded ? "元の大きさに戻す（Space）" : "拡大（Space）")
        .accessibilityLabel(model.expanded ? "元の大きさに戻す" : "拡大")
    }
}
