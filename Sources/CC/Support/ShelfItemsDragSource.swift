import AppKit
import SwiftUI
import UniformTypeIdentifiers

final class ShelfItemDragWriter: NSObject, NSPasteboardWriting {
    let item: ShelfItem

    init(item: ShelfItem) {
        self.item = item
    }

    private var fileURL: URL? {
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
        if fileURL != nil {
            contentTypes = [.fileURL]
        } else if linkURL != nil {
            contentTypes = [.URL, .string]
        } else {
            contentTypes = [.string]
        }
        return contentTypes + [ShelfDragPayload.pasteboardType]
    }

    func pasteboardPropertyList(forType type: NSPasteboard.PasteboardType) -> Any? {
        switch type {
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

    func updateNSView(_ nsView: NSView, context: NSViewRepresentableContext<Self>) {
        guard let dragSourceView = nsView as? ShelfItemsDragSourceView else { return }
        dragSourceView.items = session.dragItems(for: item)
        dragSourceView.allowsDragging = !session.busy
        dragSourceView.row = item
        dragSourceView.toolTip = ShelfItemAppearance(item: item).help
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
        if down.clickCount == 2 {
            session.open(row)
        } else {
            session.toggle(row.id, range: down.modifierFlags.contains(.shift))
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        guard let row, let session else { return }
        let multiple = session.dragItems(for: row).count > 1
        let menu = NSMenu()
        func append(_ title: String, _ selector: Selector) {
            menu.addItem(withTitle: title, action: selector, keyEquivalent: "").target = self
        }
        if !multiple && row.kind != .text { append("Open", #selector(openItem)) }
        append(multiple ? "Copy Selected" : "Copy", #selector(copyItems))
        if !multiple && row.url?.isFileURL == true { append("Show in Finder", #selector(revealItem)) }
        menu.addItem(.separator())
        append(multiple ? "Remove Selected" : "Remove", #selector(removeItems))
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }

    @objc private func openItem() { if let row { session?.open(row) } }
    @objc private func revealItem() { if let row { session?.store.reveal(row) } }
    @objc private func copyItems() {
        if let row, let session { session.copy(session.dragItems(for: row)) }
    }
    @objc private func removeItems() {
        if let row, let session { session.remove(Set(session.dragItems(for: row).map(\.id))) }
    }

    override func mouseDragged(with event: NSEvent) {
        guard isEnabled, !isDraggingItems, let mouseDownEvent else { return }
        let a = event.locationInWindow, b = mouseDownEvent.locationInWindow
        guard hypot(a.x - b.x, a.y - b.y) >= 3 else { return }
        isDraggingItems = true
        let location = convert(mouseDownEvent.locationInWindow, from: nil)
        let draggingItems = items.enumerated().map { index, shelfItem in
            let item = NSDraggingItem(pasteboardWriter: ShelfItemDragWriter(item: shelfItem))
            let offset = CGFloat(min(index, 3)) * 2
            let frame = NSRect(
                x: location.x - 16 + offset,
                y: location.y - 16 - offset,
                width: 32,
                height: 32
            )
            let icon: NSImage
            if let url = shelfItem.url, url.isFileURL {
                icon = NSWorkspace.shared.icon(forFile: url.path)
            } else {
                icon = NSWorkspace.shared.icon(for: shelfItem.kind == .link ? .url : .plainText)
            }
            item.setDraggingFrame(frame, contents: icon)
            return item
        }

        let session = beginDraggingSession(with: draggingItems, event: event, source: self)
        session.draggingFormation = .stack
    }

    func draggingSession(
        _ session: NSDraggingSession,
        sourceOperationMaskFor context: NSDraggingContext
    ) -> NSDragOperation { .copy }

    func draggingSession(
        _ session: NSDraggingSession,
        endedAt screenPoint: NSPoint,
        operation: NSDragOperation
    ) {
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
