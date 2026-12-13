import AppKit
import Carbon.HIToolbox
import Combine
import CCCore

@MainActor
final class ShelfSession: ObservableObject {
    let store: ShelfStore
    private let clipboard: () -> NSPasteboard
    private var observations = Set<AnyCancellable>()
    private var noticeTask: Task<Void, Never>?
    private var removalTask: Task<Void, Never>?
    private var countBeforeImport: Int?
    private var errorsBeforeImport = 0
    private var anchor: UUID?
    var present: () -> Void = {}
    var close: () -> Void = {}
    var isChoosing = false
    @Published var staysOpen = false
    @Published var isTargeted = false
    var showSettings: () -> Void = {}
    @Published private(set) var notice: String?
    @Published private(set) var selected = Set<UUID>()
    @Published private var receipt: CCRepository.Removal?
    private var removedFiles = Set<URL>()
    var removed: Set<UUID> { receipt?.ids ?? [] }
    @Published private(set) var revealID: UUID?

    init(store: ShelfStore, clipboard: @escaping () -> NSPasteboard = { .general }) {
        self.store = store
        self.clipboard = clipboard
        store.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &observations)
        store.$items.dropFirst().sink { [weak self] items in
            guard let self else { return }
            self.selected.formIntersection(items.map(\.id))
            if items.count > self.store.items.count { self.revealID = items.last?.id }
        }.store(in: &observations)
        store.$isImporting.removeDuplicates().filter { !$0 }.sink { [weak self] _ in
            self?.finishReceipt()
        }.store(in: &observations)
    }

    var visible: [ShelfItem] { Array(store.items.reversed()) }
    var selection: [ShelfItem] { visible.filter { selected.contains($0.id) } }
    var busy: Bool { store.isImporting || store.isExporting || store.storageError != nil || store.pendingRemoval != nil }
    var hasFooter: Bool { store.pendingRemoval != nil || !selected.isEmpty || !removed.isEmpty || notice != nil }
    var size: NSSize {
        ShelfLayout.size(
            itemCount: visible.count, showsIcons: store.showsIcons, footer: hasFooter,
            hasError: store.storageError != nil)
    }

    func announce(_ value: String?) {
        noticeTask?.cancel()
        notice = value
        guard value != nil else { return }
        noticeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2.2))
            if !Task.isCancelled { self?.notice = nil }
        }
    }

    func clearSelection() {
        selected.removeAll()
        anchor = nil
    }

    func toggle(_ id: UUID, range: Bool = false) {
        announce(nil)
        let ids = visible.map(\.id)
        if range, let anchor, let a = ids.firstIndex(of: anchor), let b = ids.firstIndex(of: id) {
            selected = Set(ids[min(a, b)...max(a, b)])
        } else if ids.contains(id) {
            if !selected.insert(id).inserted { selected.remove(id) }
            anchor = id
        }
    }

    func selectAll() {
        announce(nil)
        selected = Set(visible.map(\.id))
        anchor = visible.first?.id
    }

    func dragItems(for item: ShelfItem) -> [ShelfItem] {
        selected.contains(item.id) ? selection : [item]
    }

    func copy(_ items: [ShelfItem]? = nil) {
        let targets = items ?? selection
        guard !targets.isEmpty else { return }
        announce(ShelfTransfer.copy(targets, to: clipboard()) ? "Copied \(targets.count)" : "Couldn’t copy")
    }

    func open(_ item: ShelfItem) {
        if item.kind == .text { copy([item]) } else { store.open(item) }
    }

    func remove(_ ids: Set<UUID>? = nil) {
        let targets = (ids ?? selected).intersection(visible.map(\.id))
        guard !targets.isEmpty, !busy else { return }
        announce(nil)
        clearSelection()
        let files = visible.filter { targets.contains($0.id) }.compactMap { $0.url?.standardizedFileURL }
        guard let receipt = store.removeForUndo(targets) else { return }
        self.receipt = receipt
        removedFiles = Set(files.filter(\.isFileURL))
        removalTask?.cancel()
        removalTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(7))
            if !Task.isCancelled { self?.commitRemoval() }
        }
    }

    func undoRemoval() {
        guard let receipt else { return }
        removalTask?.cancel()
        store.restore(receipt)
        self.receipt = nil
        removedFiles.removeAll()
        announce(nil)
    }

    func commitRemoval() {
        guard receipt != nil else { return }
        removalTask?.cancel()
        store.finishRemoval()
        receipt = nil
        removedFiles.removeAll()
    }

    func paste() {
        guard !busy else { return }
        receive(clipboard(), isDrop: false)
    }

    @discardableResult
    func receive(_ board: NSPasteboard, isDrop: Bool) -> Bool {
        guard !busy else { return false }
        if isDrop && board.types?.contains(ShelfDragPayload.pasteboardType) == true { return false }
        let data = ShelfTransfer.read(board)
        guard !data.isEmpty else {
            announce(isDrop ? "Can’t add this item" : "Nothing to paste")
            return false
        }
        return add(data)
    }

    @discardableResult
    func add(_ contents: [ShelfTransfer.Payload]) -> Bool {
        guard !busy, !contents.isEmpty else { return false }
        if receipt != nil {
            let restoring = contents.contains {
                if case .file(let url) = $0 { return removedFiles.contains(url.standardizedFileURL) }
                return false
            }
            if restoring { undoRemoval() } else { commitRemoval() }
        }
        announce(nil)
        clearSelection()
        countBeforeImport = store.items.count
        errorsBeforeImport = store.errorCount
        store.receive(contents)
        if !store.isImporting { finishReceipt() }
        return true
    }

    private func finishReceipt() {
        guard let countBeforeImport else { return }
        self.countBeforeImport = nil
        if store.items.count == countBeforeImport && store.errorCount == errorsBeforeImport {
            announce("Already on shelf")
        }
    }

    func chooseFiles() {
        guard !busy, !isChoosing else { return }
        isChoosing = true
        let picker = FileActionService().makeSourcePanel()
        picker.level = .popUpMenu
        NSApp.activate()
        if picker.runModal() == .OK { add(picker.urls.map(ShelfTransfer.Payload.file)) }
        isChoosing = false
        present()
    }

    func exportAll() {
        guard !busy, !isChoosing else { return }
        isChoosing = true
        NSApp.activate()
        store.copyItemsToChosenFolder()
        isChoosing = false
    }

    func leave() {
        store.cancelRemoval()
        isTargeted = false
        clearSelection()
        announce(nil)
    }

    func handle(_ event: NSEvent) -> Bool {
        let key = Int(event.keyCode)
        let flags = event.modifierFlags.intersection([.command, .option, .shift, .control])
        if store.pendingRemoval != nil {
            if key == kVK_Escape || key == kVK_Return { store.cancelRemoval() }
            return true
        }
        if key == kVK_Escape {
            if !selected.isEmpty {
                clearSelection()
                announce(nil)
            } else {
                close()
            }
            return true
        }
        if flags.isEmpty && key == kVK_Return, let item = selection.first, selected.count == 1, item.kind != .text {
            if !event.isARepeat { open(item) }
            return true
        }
        guard flags == .command else { return false }
        if event.isARepeat { return true }
        switch key {
        case kVK_ANSI_V: paste()
        case kVK_ANSI_A: selectAll()
        case kVK_ANSI_C: copy()
        case kVK_ANSI_O: chooseFiles()
        case kVK_Delete: remove()
        case kVK_ANSI_Z: undoRemoval()
        case kVK_ANSI_W: close()
        case kVK_ANSI_Q: return false
        default: return false
        }
        return true
    }
}
