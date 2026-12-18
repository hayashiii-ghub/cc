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
        .task(id: ocr ? model.history.items.map(\.id) : []) {
            if ocr { await model.indexHistory() }
            else { model.history.clearIndex() }
        }
        .tint(.ccAccent)
    }

    private var workspace: some View {
        ShelfSplitView(
            layout: model.layout, detailOnLeft: model.detailOnLeft, showsDetail: model.showsDetail,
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

struct ShelfSplitView<ListContent: View, Detail: View>: View {
    let layout: ShelfLayout
    let detailOnLeft: Bool
    var showsDetail = true
    var showsMarker = true
    var isTargeted = false
    @ViewBuilder let list: ListContent
    @ViewBuilder let detail: Detail
    @State private var marker: CGFloat = 112

    var body: some View {
        GeometryReader { space in
            let width = showsDetail ? layout.listWidth(in: space.size.width) : space.size.width
            // Keep both children mounted so moving the detail doesn't reset the editor.
            ZStack {
                list
                    .coordinateSpace(name: "cc-list")
                    .onPreferenceChange(PreviewMarker.self) { if let y = $0 { marker = y } }
                    .frame(width: width, height: space.size.height)
                    .modifier(ClipPanel())
                    .overlay {
                        if isTargeted {
                            RoundedRectangle(cornerRadius: 23).strokeBorder(Color.ccAccent, lineWidth: 2)
                                .allowsHitTesting(false)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: detailOnLeft ? .trailing : .leading)
                if showsDetail {
                    detail
                        .padding(14)
                        .frame(width: max(0, space.size.width - width - ShelfLayout.gap), height: space.size.height)
                        .modifier(ClipPanel(marker: showsMarker ? marker : nil, pointsRight: detailOnLeft))
                        .frame(maxWidth: .infinity, alignment: detailOnLeft ? .leading : .trailing)
                }
            }.frame(width: space.size.width, height: space.size.height)
        }
    }
}

struct PreviewMarker: PreferenceKey {
    static var defaultValue: CGFloat? { nil }
    static func reduce(value: inout CGFloat?, nextValue: () -> CGFloat?) { value = nextValue() ?? value }
}

struct WindowMoveBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> MoveView { MoveView() }
    func updateNSView(_ view: MoveView, context: Context) {}

    @MainActor
    struct Drag {
        private let pane: ShelfLayout.Pane
        private let offset: NSPoint

        init(_ down: NSEvent) {
            let point = down.locationInWindow
            let controller = down.window?.delegate as? MenuBarShelfController
            let handle = controller?.dragHandle(at: point.x) ?? (.list, point.x)
            pane = handle.pane
            offset = NSPoint(x: handle.offset, y: point.y)
        }

        func move(_ window: NSWindow, with event: NSEvent) {
            // Queued events can still be relative to the panel's previous origin.
            let point = event.cgEvent?.unflippedLocation ?? window.convertPoint(toScreen: event.locationInWindow)
            let origin = NSPoint(x: point.x - offset.x, y: point.y - offset.y)
            if let controller = window.delegate as? MenuBarShelfController {
                controller.drag(pane, to: origin, pointer: point)
            } else {
                window.setFrameOrigin(origin)
            }
        }
    }

    final class MoveView: NSView {
        private var drag: Drag?
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override var mouseDownCanMoveWindow: Bool { false }

        override func mouseDown(with event: NSEvent) { drag = Drag(event) }

        override func mouseDragged(with event: NSEvent) {
            guard let window else { return }
            drag?.move(window, with: event)
        }

        override func mouseUp(with event: NSEvent) { drag = nil }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    }
}

private struct ClipPanel: ViewModifier {
    var marker: CGFloat?
    var pointsRight = false
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let shape = PanelOutline(marker: marker)
        content
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .background {
                // Disabling hit testing on the material lets WindowServer route clicks to the app behind the shelf.
                Group {
                    if reduceTransparency { shape.fill(Color(nsColor: .windowBackgroundColor)) }
                    else { shape.fill(.regularMaterial) }
                }
                .overlay { shape.stroke(.primary.opacity(contrast == .increased ? 0.35 : 0.15), lineWidth: 1) }
                .padding(.leading, marker == nil ? 0 : -8)
                .scaleEffect(x: pointsRight ? -1 : 1, y: 1)
                WindowMoveBackground().clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
    }
}

private struct PanelOutline: Shape {
    let marker: CGFloat?

    func path(in rect: CGRect) -> Path {
        let inset = rect.insetBy(dx: 0.5, dy: 0.5)
        guard let marker else {
            return RoundedRectangle(cornerRadius: 22, style: .continuous).path(in: inset)
        }
        let body = CGRect(x: inset.minX + 8, y: inset.minY, width: inset.width - 8, height: inset.height)
        let y = min(body.maxY - 34, max(body.minY + 34, marker))
        var path = Path()
        let x = body.minX
        path.move(to: CGPoint(x: x, y: y + 10))
        path.addCurve(to: CGPoint(x: x - 7, y: y + 1.5),
                      control1: CGPoint(x: x, y: y + 6), control2: CGPoint(x: x - 5, y: y + 4))
        path.addQuadCurve(to: CGPoint(x: x - 7, y: y - 1.5), control: CGPoint(x: x - 8.5, y: y))
        path.addCurve(to: CGPoint(x: x, y: y - 10),
                      control1: CGPoint(x: x - 5, y: y - 4), control2: CGPoint(x: x, y: y - 6))
        path.closeSubpath()
        let panel = RoundedRectangle(cornerRadius: 22, style: .continuous).path(in: body)
        return panel.union(path)
    }
}

extension View {
    func shelfRowBackground(active: Bool, hover: Bool, marked: Bool = false) -> some View {
        self
            .background(
                (marked || active ? Color.ccAccent : Color.primary)
                    .opacity(active || marked ? (hover ? 0.21 : 0.14) : (hover ? 0.075 : 0)),
                in: RoundedRectangle(cornerRadius: 11, style: .continuous)
            )
            .background {
                if active {
                    GeometryReader { frame in
                        Color.clear.preference(key: PreviewMarker.self, value: frame.frame(in: .named("cc-list")).midY)
                    }
                }
            }
    }
}
