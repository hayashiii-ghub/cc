import AppKit
import SwiftUI
import UniformTypeIdentifiers

final class ShelfItemDragWriter: NSObject, NSPasteboardWriting {
    let item: ShelfItem
    private(set) lazy var temporaryFile = item.clipboardImage.flatMap { try? DragImageFiles.write($0) }

    init(item: ShelfItem) {
        self.item = item
    }

    private var fileURL: URL? {
        if item.clipboardImage != nil { return temporaryFile }
        guard item.kind == .file || item.kind == .folder || item.kind == .image,
              let url = item.url, url.isFileURL else { return nil }
        return url
    }

    private var linkURL: URL? {
        guard item.kind == .link, let url = item.url, !url.isFileURL else { return nil }
        return url
    }

    func writableTypes(for pasteboard: NSPasteboard) -> [NSPasteboard.PasteboardType] {
        let contentTypes: [NSPasteboard.PasteboardType]
        if let image = item.clipboardImage {
            contentTypes = (fileURL == nil ? [] : [.fileURL]) + [.init(image.typeIdentifier)]
        } else if fileURL != nil {
            contentTypes = [.fileURL]
        } else if linkURL != nil {
            contentTypes = [.URL, .string]
        } else {
            contentTypes = [.string]
        }
        return contentTypes + [ShelfDragPayload.pasteboardType]
    }

    func pasteboardPropertyList(forType type: NSPasteboard.PasteboardType) -> Any? {
        if let image = item.clipboardImage, type.rawValue == image.typeIdentifier { return image.data }
        return switch type {
        case .fileURL:
            fileURL?.absoluteString
        case .URL:
            linkURL?.absoluteString
        case .string:
            fileURL == nil ? (linkURL?.absoluteString ?? item.text ?? item.title) : nil
        case ShelfDragPayload.pasteboardType:
            item.id.uuidString
        default:
            nil
        }
    }

    func writingOptions(
        forType type: NSPasteboard.PasteboardType,
        pasteboard: NSPasteboard
    ) -> NSPasteboard.WritingOptions {
        []
    }
}

struct ShelfItemsDragSource: NSViewRepresentable {
    let item: ShelfItem
    let session: ShelfSession

    func makeNSView(context: NSViewRepresentableContext<Self>) -> NSView {
        let source = ShelfItemsDragSourceView(items: [item], isEnabled: true)
        source.session = session
        return source
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSView, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions(by: nsView.intrinsicContentSize)
    }

    func updateNSView(_ nsView: NSView, context: NSViewRepresentableContext<Self>) {
        guard let dragSourceView = nsView as? ShelfItemsDragSourceView else { return }
        dragSourceView.items = session.dragItems(for: item)
        dragSourceView.allowsDragging = !session.busy
        dragSourceView.row = item
        let help = ShelfItemAppearance(item: session.material(for: item)).help
        dragSourceView.toolTip = dragSourceView.dragRequest == nil ? help :
            "AIへドラッグで指示と元の素材を渡す\n⌥ドラッグで表示中の素材や返信だけを渡す\n\(help)"
    }
}

struct MaterialDragSource: NSViewRepresentable {
    let item: ShelfItem

    func makeNSView(context: Context) -> ShelfItemsDragSourceView {
        ShelfItemsDragSourceView(items: [item], isEnabled: true)
    }

    func updateNSView(_ view: ShelfItemsDragSourceView, context: Context) {
        view.items = [item]
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: ShelfItemsDragSourceView, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions(by: nsView.intrinsicContentSize)
    }
}

final class ShelfItemsDragSourceView: NSImageView, NSDraggingSource {
    weak var session: ShelfSession?
    var row: ShelfItem?
    var items: [ShelfItem] {
        didSet { updateState() }
    }
    var allowsDragging: Bool {
        didSet { updateState() }
    }

    private var mouseDownEvent: NSEvent?
    private var isDraggingItems = false
    private var temporaryFiles: [URL] = []

    init(items: [ShelfItem], isEnabled: Bool) {
        self.items = items
        allowsDragging = isEnabled
        super.init(frame: .zero)

        updateState()
    }

    required init?(coder: NSCoder) { nil }

    override var intrinsicContentSize: NSSize { NSSize(width: 24, height: 24) }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        if event.modifierFlags.contains(.control) { rightMouseDown(with: event); return }
        mouseDownEvent = event
    }

    override func mouseUp(with event: NSEvent) {
        defer { mouseDownEvent = nil }
        guard let row, let session, let down = mouseDownEvent, !isDraggingItems,
              bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
        if session.acceptsDraftItems {
            if down.clickCount == 1 { session.click(row) }
        } else if down.clickCount == 2 && !down.modifierFlags.contains(.command) {
            session.activate([session.material(for: row)])
        } else {
            if !session.showsIcons, session.tab != .shelf, !session.composer.picking,
               convert(down.locationInWindow, from: nil).x < 39, down.modifierFlags.isDisjoint(with: [.shift, .command]) {
                session.multiple = true
            }
            session.click(row, flags: down.modifierFlags)
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        guard let row, let session else { return }
        let multiple = session.dragItems(for: row).count > 1
        let material = session.material(for: row)
        let menu = NSMenu()
        func append(_ title: String, _ selector: Selector) {
            menu.addItem(withTitle: title, action: selector, keyEquivalent: "").target = self
        }
        if session.tab == .history {
            append("cc: に追加", #selector(saveItems))
        }
        if !multiple && material.canEdit && !session.acceptsDraftItems {
            append("cc: で編集", #selector(editItem))
        }
        if !multiple && material.url != nil && material.kind != .text {
            append("標準アプリで開く", #selector(openItem))
        }
        append(multiple ? "選択項目をコピー" : "コピー", #selector(copyItems))
        append("AIに渡す", #selector(handoffItems))
        append(!multiple && session.library.pin(for: material) != nil ? "ピンを外す" : "ピン留め", #selector(pinItems))
        if !multiple && material.url?.isFileURL == true { append("Finderで表示", #selector(revealItem)) }
        if session.tab != .downloads && session.tab != .pins && session.detail == .preview {
            menu.addItem(.separator())
            let title = multiple ? "選択した\(session.selected.count)件を削除" : (row.handoff == nil ? "削除" : "依頼ごと削除")
            append(title, #selector(removeItems))
        }
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }

    @objc private func handoffItems() {
        if let row, let session { session.handoff(session.dragItems(for: row)) }
    }
    @objc private func pinItems() {
        if let row, let session { session.pin(session.dragItems(for: row)) }
    }
    @objc private func openItem() { if let row, let session { session.store.open(session.material(for: row)) } }
    @objc private func editItem() { if let row, let session { session.edit(session.material(for: row)) } }
    @objc private func saveItems() {
        if let row, let session { session.saveToShelf(session.dragItems(for: row)) }
    }
    @objc private func revealItem() { if let row, let session { session.store.reveal(session.material(for: row)) } }
    @objc private func copyItems() {
        if let row, let session { session.copy(session.dragItems(for: row)) }
    }
    @objc private func removeItems() {
        if let row, let session { session.remove(session.selected.contains(row.id) ? session.selected : [row.id]) }
    }

    var dragRequest: ShelfItem? {
        guard items.count == 1, let row else { return nil }
        return session?.results.header(for: row)
    }

    func pasteboardItems(modifiers: NSEvent.ModifierFlags) -> [ShelfItem] {
        guard !modifiers.contains(.option), let request = dragRequest, let material = items.first else { return items }
        // The internal drop marker must still resolve to the displayed material.
        return [ShelfItem(id: material.id, kind: .text, title: request.title, detail: "",
                          text: HandoffComposer.reference(for: request.id))]
    }

    override func mouseDragged(with event: NSEvent) {
        guard isEnabled, !isDraggingItems, let mouseDownEvent else { return }
        let a = event.locationInWindow, b = mouseDownEvent.locationInWindow
        guard hypot(a.x - b.x, a.y - b.y) >= 3 else { return }
        let location = convert(b, from: nil)
        let payload = pasteboardItems(modifiers: event.modifierFlags)
        guard let preview = Self.dragPreview(for: payload) else { return }
        isDraggingItems = true
        let frame = NSRect(x: location.x - preview.size.width / 2, y: location.y - preview.size.height / 2,
                           width: preview.size.width, height: preview.size.height)
        let draggingItems = payload.enumerated().map { index, shelfItem in
            let writer = ShelfItemDragWriter(item: shelfItem)
            if let file = writer.temporaryFile { temporaryFiles.append(file) }
            let item = NSDraggingItem(pasteboardWriter: writer)
            // One composite preview, but a native pasteboard writer for every selected item.
            item.setDraggingFrame(frame, contents: index == 0 ? preview : nil)
            return item
        }
        session?.beginItemDrag(items)
        beginDraggingSession(with: draggingItems, event: event, source: self)
    }

    static func dragPreview(for items: [ShelfItem]) -> NSImage? {
        guard let first = items.first else { return nil }
        if items.count == 1 { return icon(for: first) }
        let icons = items.prefix(3).map { icon(for: $0) }
        let count = NSAttributedString(string: String(items.count), attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .bold),
            .foregroundColor: NSColor.white
        ])
        let badge = NSRect(x: 43, y: 44, width: max(21, ceil(count.size().width) + 10), height: 21)
        return NSImage(size: NSSize(width: badge.maxX + 2, height: 67), flipped: false) { _ in
            for (index, icon) in icons.enumerated().reversed() {
                let offset = CGFloat(index) * 6
                let rect = NSRect(x: 2 + offset, y: 3 + offset, width: 46, height: 46)
                let card = NSBezierPath(roundedRect: rect, xRadius: 9, yRadius: 9)
                NSColor.controlBackgroundColor.setFill()
                card.fill()
                NSColor.separatorColor.setStroke()
                card.stroke()
                let scale = 38 / max(icon.size.width, icon.size.height)
                let size = NSSize(width: icon.size.width * scale, height: icon.size.height * scale)
                icon.draw(in: NSRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2,
                                     width: size.width, height: size.height))
            }
            NSColor.systemBlue.setFill()
            NSBezierPath(roundedRect: badge, xRadius: 10.5, yRadius: 10.5).fill()
            count.draw(at: NSPoint(x: badge.midX - count.size().width / 2, y: badge.midY - count.size().height / 2))
            return true
        }
    }

    private static func icon(for item: ShelfItem) -> NSImage {
        if item.kind == .image, let thumbnail = try? ClipImage.load(item, maxPixels: 96) {
            let scale = 48 / CGFloat(max(thumbnail.width, thumbnail.height))
            return NSImage(cgImage: thumbnail, size: NSSize(width: CGFloat(thumbnail.width) * scale,
                                                           height: CGFloat(thumbnail.height) * scale))
        }
        let icon: NSImage
        if let url = item.url, url.isFileURL { icon = NSWorkspace.shared.icon(forFile: url.path) }
        else { icon = NSWorkspace.shared.icon(for: item.kind == .link ? .url : .plainText) }
        icon.size = NSSize(width: 32, height: 32)
        return icon
    }

    func draggingSession(
        _ session: NSDraggingSession,
        sourceOperationMaskFor context: NSDraggingContext
    ) -> NSDragOperation { context == .outsideApplication ? [.copy, .generic, .link] : .copy }

    func draggingSession(
        _ session: NSDraggingSession,
        endedAt screenPoint: NSPoint,
        operation: NSDragOperation
    ) {
        if operation.isEmpty {
            for url in temporaryFiles { try? FileManager.default.removeItem(at: url) }
        }
        self.session?.endItemDrag()
        temporaryFiles.removeAll()
        isDraggingItems = false
        mouseDownEvent = nil
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        addCursorRect(bounds, cursor: isEnabled ? .openHand : .arrow)
    }

    private func updateState() {
        isEnabled = allowsDragging && !items.isEmpty
        alphaValue = isEnabled ? 1 : 0.35
        if !isEnabled { mouseDownEvent = nil }
        window?.invalidateCursorRects(for: self)
    }
}
