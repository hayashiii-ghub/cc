import AppKit

@MainActor
final class ShelfDropView: NSView {
    let model: ShelfSession
    var onClick: ((NSEvent) -> Void)?
    var showOnEntry = false
    init(model: ShelfSession, frame: NSRect) {
        self.model = model
        super.init(frame: frame)
        registerForDraggedTypes(ShelfTransfer.types)
    }

    required init?(coder: NSCoder) { nil }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        if onClick == nil { super.mouseDown(with: event) }
    }
    override func rightMouseDown(with event: NSEvent) {
        if onClick == nil { super.rightMouseDown(with: event) }
    }
    override func mouseUp(with event: NSEvent) {
        if let onClick { onClick(event) } else { super.mouseUp(with: event) }
    }
    override func rightMouseUp(with event: NSEvent) {
        if let onClick { onClick(event) } else { super.rightMouseUp(with: event) }
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard !model.busy, !model.editingImage, sender.draggingSourceOperationMask.contains(.copy),
            sender.draggingPasteboard.types?.contains(ShelfDragPayload.pasteboardType) != true
        else { return [] }
        if showOnEntry { model.present() }
        model.isTargeted = true
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        model.isTargeted ? .copy : []
    }

    override func draggingExited(_ sender: NSDraggingInfo?) { model.isTargeted = false }
    override func draggingEnded(_ sender: NSDraggingInfo) { model.isTargeted = false }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        model.isTargeted && !model.busy
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        model.isTargeted = false
        return model.receive(sender.draggingPasteboard, isDrop: true)
    }
}
