import AppKit
import Combine
import CCCore

@MainActor
final class ShelfSession: ObservableObject {
    enum Tab: CaseIterable { case shelf, history, pins, downloads }
    enum KeySection: Int, CaseIterable { case navigation, items, handoff, tools }
    @Published private(set) var keySection = KeySection.navigation
    enum Detail: Equatable { case preview, edit, convert, compose, templates, shortcuts }
    private var editingItem: ShelfItem?
    @Published var detail = Detail.preview {
        willSet {
            if newValue == .shortcuts { keySection = .navigation }
            if newValue == .edit || newValue == .convert {
                // Changing the SwiftUI editor's item ID would discard unsaved edits on refresh.
                editingItem = focused.map(material(for:))
                if selected.isEmpty, let current = focused {
                    let variant = activeVariant
                    toggle(current.id)
                    activeVariant = variant
                }
            } else { editingItem = nil }
        }
    }
    @Published var colorOutput: (source: UUID, item: ShelfItem)?
    @Published var multiple = false
    @Published var showsOptions = false
    @Published private(set) var settingsPage: SettingsPage? {
        didSet {
            if settingsPage == nil { settingsFromMenuBar = false }
            if settingsPage != .agents && agentDetailsExpanded { agentDetailsExpanded = false }
        }
    }
    @Published var agentDetailsExpanded = false
    private(set) var settingsFromMenuBar = false
    private var resumeSearch = false
    var showsSettings: Bool { settingsPage != nil }
    @Published private(set) var order: [UUID] = [] {
        didSet { selected = Set(order) }
    }
    private(set) var selected = Set<UUID>()
    let library: ClipboardLibrary
    let composer: HandoffComposer
    let directPaste = DirectPaste()
    lazy var colorSampler = NSColorSampler()
    @Published var activeVariant: UUID?
    private var editResult: (row: UUID, copy: UUID)?
    private var editedCopy: ShelfItem? {
        guard let editResult, focused?.shelfRowID == editResult.row else { return nil }
        return history.items.first { $0.id == editResult.copy }
    }
    var editedCopyID: UUID? { editedCopy?.id }

    func chooseVariant(_ id: UUID) {
        if let focused { markRead(focused) }
        activeVariant = id
    }
    private(set) var results = ShelfResults()
    var group: [ShelfItem] {
        focused.map(results.group(for:)) ?? []
    }
    var variants: [ShelfItem] {
        let includeRequest = search != ShelfSearch() && focused?.handoff?.role == .request
        var options = includeRequest ? group : group.filter { $0.handoff?.role != .request }
        if let editedCopy, let focused {
            if options.isEmpty { options = [focused] }
            options.append(editedCopy)
        }
        return options
    }

    func moveVariant(by offset: Int) {
        guard selected.count < 2, let current = preview else { return }
        let choices = variants
        guard let index = choices.firstIndex(where: { $0.id == current.id }),
              choices.indices.contains(index + offset) else { return }
        let next = choices[index + offset]
        chooseVariant(next.id)
    }
    var focused: ShelfItem? {
        if let cursor, selected.isEmpty || selected.contains(cursor) {
            return results.row(cursor)
        }
        return order.first.flatMap(results.row) ?? visible.first
    }
    func material(for row: ShelfItem) -> ShelfItem {
        if row.id == focused?.id, let activeVariant, activeVariant == editResult?.copy, let editedCopy {
            return editedCopy
        }
        return results.material(for: row, variant: activeVariant)
    }
    var preview: ShelfItem? { editingItem ?? focused.map(material(for:)) }
    var editingImage: Bool { detail == .edit && preview?.kind == .image }
    var targets: [ShelfItem] {
        if selected.count > 1 { return selection.map(material(for:)) }
        if let colorOutput, colorOutput.source == preview?.id { return [colorOutput.item] }
        return preview.map { [$0] } ?? []
    }
    var showsDetail: Bool { detail != .preview || preview != nil }
    var acceptsDraftItems: Bool {
        detail == .compose && composer.draft.ready == nil && !composer.choosingDestination && !composer.saving
    }
    var isEditing: Bool { detail != .preview && detail != .shortcuts }
    @Published var detailOnLeft = false
    var layout: ShelfLayout {
        showsSettings ? .compact : ShelfLayout(expanded: expanded, imageEditor: editingImage)
    }
    var showsBothPanes: Bool {
        if let settingsPage { return settingsPage != .home }
        return showsDetail && !editingImage
    }
    var workspaceSize: NSSize { layout.size(showsDetail: showsBothPanes) }
    func placement(at anchor: ShelfLayout.Anchor, in visible: CGRect) -> ShelfLayout.Placement {
        layout.placement(at: anchor, showsDetail: showsBothPanes, in: visible)
    }
    var rowHeight: CGFloat {
        if showsIcons { return ShelfLayout.iconRowHeight }
        if tab == .shelf { return expanded ? 76 : 51 }
        return expanded ? 152 : 43
    }
    let store: ShelfStore
    @Published private(set) var tab: Tab = .shelf
    @Published private var historyClear: ShelfRemovalRequest?
    var history: ClipboardHistory { store.history }
    var items: [ShelfItem] {
        switch tab {
        case .shelf: store.items
        case .history: history.items
        case .pins: library.pinned
        case .downloads: library.downloads
        }
    }
    var pendingRemoval: ShelfRemovalRequest? { historyClear ?? store.pendingRemoval }
    private let clipboard: () -> NSPasteboard
    private var observations = Set<AnyCancellable>()
    private var noticeTask: Task<Void, Never>?
    private var removalTask: Task<Void, Never>?
    private var countBeforeImport: Int?
    private var errorsBeforeImport = 0
    private var anchor: UUID?
    private var cursor: UUID?
    var present: () -> Void = {}
    var close: () -> Void = {}
    var isChoosing = false
    @Published var isTargeted = false
    @Published private(set) var draggedItems: [ShelfItem] = []
    @Published private(set) var notice: String?
    @Published private var receipt: (removal: CCRepository.Removal, rowIDs: Set<UUID>)?
    private var removedFiles = Set<URL>()
    private var unpinOrigin: Tab?
    private var canUndoUnpin: Bool { (tab == .pins || tab == unpinOrigin) && library.unpinned != nil }
    var removed: Set<UUID> {
        if canUndoUnpin, let unpinned = library.unpinned { return unpinned.ids }
        if tab == .history { return history.removed }
        return tab == .shelf ? receipt?.rowIDs ?? [] : []
    }
    var showsUndo: Bool {
        !removed.isEmpty && detail == .preview && !showsSettings && pendingRemoval == nil
    }
    var undoMessage: String {
        if canUndoUnpin { return removed.count > 1 ? "ピンを\(removed.count)件外しました" : "ピンを外しました" }
        return removed.count > 1 ? "\(removed.count)件を削除しました" : "削除しました"
    }
    @Published private(set) var revealID: UUID?
    @Published var expanded = false
    var showsIcons: Bool { store.showsIcons && !expanded }
    func toggleLayout() {
        let icons = !showsIcons
        expanded = false
        store.showsIcons = icons
    }
    @Published private(set) var showsSearch = false
    @Published var searchFocused = false
    @Published var search = ShelfSearch() {
        didSet {
            guard oldValue != search else { return }
            activeVariant = nil
            updateResults(items)
            revealID = visible.first?.id
        }
    }
    var visible: [ShelfItem] { results.rows }

    init(store: ShelfStore, clipboard: @escaping () -> NSPasteboard = { .general }) {
        self.store = store
        self.clipboard = clipboard
        library = ClipboardLibrary(root: store.repository.rootURL)
        composer = HandoffComposer(repository: store.repository)
        library.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &observations)
        composer.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &observations)
        library.$pinned.sink { [weak self] items in
            guard let self, self.tab == .pins else { return }
            self.updateResults(items)
        }.store(in: &observations)
        library.$downloads.sink { [weak self] items in
            guard let self, self.tab == .downloads else { return }
            self.updateResults(items)
        }.store(in: &observations)
        store.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &observations)
        store.$items.sink { [weak self] items in
            guard let self, self.tab == .shelf else { return }
            self.updateResults(items)
            if items.count > self.store.items.count, items.last?.id == self.visible.first?.id {
                self.revealID = items.last?.id
            }
        }.store(in: &observations)
        history.objectWillChange.sink { [weak self] in
            self?.objectWillChange.send()
        }.store(in: &observations)
        history.$items.sink { [weak self] items in
            guard let self, self.tab == .history else { return }
            if let clearing = self.historyClear, clearing.ids != Set(items.map(\.id)) { self.historyClear = nil }
            self.updateResults(items)
            if self.selected.isEmpty { self.revealID = self.visible.first?.id }
        }.store(in: &observations)
        store.$isImporting.removeDuplicates().filter { !$0 }.sink { [weak self] _ in
            self?.finishReceipt()
        }.store(in: &observations)
    }

    func showSettings() { showSettings(nil) }

    func showSettings(_ page: SettingsPage?, fromMenuBar: Bool = false) {
        guard pendingRemoval == nil, !isChoosing, !composer.saving else { return }
        if !showsSettings {
            settingsFromMenuBar = fromMenuBar
            showsOptions = false
            isTargeted = false
            resumeSearch = searchFocused
            searchFocused = false
        }
        settingsPage = page ?? settingsPage ?? .home
    }

    func backInSettings() {
        guard let settingsPage else { return }
        if settingsPage != .home { self.settingsPage = .home }
        else if settingsFromMenuBar { closeSettingsWindow() }
        else { dismissSettings() }
    }

    func closeSettingsWindow() {
        // Hiding the shelf unmounts its editor and discards unsaved edits.
        if isEditing { dismissSettings() }
        else { close() }
    }

    func dismissSettings() {
        guard showsSettings else { return }
        settingsPage = nil
        searchFocused = resumeSearch && showsSearch
    }

    func selectTab(_ value: Tab) {
        dismissSettings()
        if !acceptsDraftItems { draftOrigin = nil; detail = .preview }
        guard value != tab else { return }
        library.stopWatching()
        if value == .downloads { library.watchDownloads() }
        if value == .history { history.poll() }
        cancelRemoval()
        clearSelection()
        announce(nil)
        tab = value
        endSearch()
        updateResults(items)
        revealID = visible.first?.id
    }

    func saveToShelf(_ targets: [ShelfItem]? = nil) {
        guard tab == .history, !busy else { return }
        let ids = Set((targets ?? selection).map(\.id))
        let payloads = history.items.filter { ids.contains($0.id) }.compactMap(\.clipboardPayload)
        add(payloads)
    }

    func requestClearHistory() {
        guard tab == .history, search == ShelfSearch(), !history.items.isEmpty, !busy else { return }
        clearSelection()
        historyClear = ShelfRemovalRequest(ids: Set(history.items.map(\.id)), clearsShelf: false)
    }

    func cancelRemoval() {
        historyClear = nil
        store.cancelRemoval()
    }

    func confirmRemoval() {
        if let request = historyClear {
            historyClear = nil
            if request.ids == Set(history.items.map(\.id)) {
                composer.clearDrafts()
                detail = .preview
                history.clear()
            }
        } else {
            store.confirmRemoval()
        }
    }

    private func updateResults(_ items: [ShelfItem]) {
        let previous = results
        results = ShelfResults(items, search: search, groupingRequests: tab == .shelf)
        // A reply replaces the representative item without replacing the request row.
        func updatedID(_ id: UUID) -> UUID? {
            previous.row(id).flatMap(results.currentID(for:))
        }
        order = order.compactMap(updatedID)
        anchor = anchor.flatMap(updatedID)
        cursor = cursor.flatMap(updatedID)
    }

    func startSearch() {
        guard pendingRemoval == nil, store.storageError == nil else { return }
        showsSearch = true
        searchFocused = true
    }

    func endSearch() {
        searchFocused = false
        showsSearch = false
        search = ShelfSearch()
    }

    var selection: [ShelfItem] {
        order.compactMap(results.row)
    }
    var busy: Bool {
        showsSettings || library.saving || composer.saving || store.isImporting || store.isExporting
            || store.storageError != nil || pendingRemoval != nil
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
        order = []
        multiple = false
        activeVariant = nil
        anchor = nil
        cursor = nil
    }

    func toggle(_ id: UUID, range: Bool = false) {
        announce(nil)
        searchFocused = false
        let ids = visible.map(\.id)
        guard ids.contains(id) else { return }
        activeVariant = nil
        cursor = id
        if range, anchor == nil { anchor = visible.first?.id }
        if range, let anchor, let a = ids.firstIndex(of: anchor), let b = ids.firstIndex(of: id) {
            order = Array(ids[min(a, b)...max(a, b)])
        } else {
            if selected.contains(id) { order.removeAll { $0 == id } }
            else { order.append(id) }
            anchor = id
        }
    }

    func selectAll() {
        announce(nil)
        searchFocused = false
        order = visible.map(\.id)
        anchor = visible.first?.id
        cursor = anchor
    }

    func moveSelection(by offset: Int, extending: Bool = false) {
        guard !visible.isEmpty else { return }
        let current = visible.firstIndex { $0.id == cursor }
        let next = current.map { min(max(0, $0 + offset), visible.count - 1) }
            ?? (offset < 0 ? visible.count - 1 : 0)
        let id = visible[next].id
        if !extending || anchor == nil { clearSelection() }
        toggle(id, range: extending)
        revealID = id
        if !extending, !acceptsDraftItems, let row = results.row(id) { markRead(row) }
    }

    private func markRead(_ item: ShelfItem) {
        if tab == .shelf { store.markSeen(rowID: item.shelfRowID) }
    }

    func click(_ item: ShelfItem, flags: NSEvent.ModifierFlags = []) {
        if acceptsDraftItems { composer.toggle(material(for: item)); return }
        if !multiple && flags.isDisjoint(with: [.command, .shift]) { markRead(item) }
        detail = .preview
        if !multiple && !flags.contains(.command) && !flags.contains(.shift) { clearSelection() }
        toggle(item.id, range: flags.contains(.shift))
    }

    func reorder(_ index: Int, by offset: Int) {
        guard order.indices.contains(index), order.indices.contains(index + offset) else { return }
        order.swapAt(index, index + offset)
    }

    func finishEditing(_ payload: ShelfTransfer.Payload, title: String? = nil) {
        guard detail == .edit || detail == .convert, let source = editingItem else { return }
        let rowID = source.id == editResult?.copy ? editResult?.row : source.shelfRowID
        guard let id = history.insert(payload, title: title) else {
            announce("履歴に追加できるサイズを超えています")
            return
        }
        detail = .preview
        if tab == .history, results.row(id) != nil {
            clearSelection()
            toggle(id)
            revealID = id
        } else if let row = visible.first(where: { $0.shelfRowID == rowID }) {
            clearSelection()
            toggle(row.id)
            editResult = (row.shelfRowID, id)
            activeVariant = id
            revealID = row.id
        } else {
            announce("編集したコピーを履歴に保存しました")
        }
    }

    func showHistory(_ payload: ShelfTransfer.Payload, title: String? = nil) {
        guard let id = history.insert(payload, title: title) else {
            announce("履歴に追加できるサイズを超えています")
            return
        }
        selectTab(.history)
        endSearch()
        clearSelection()
        toggle(id)
        revealID = id
    }

    func pin(_ items: [ShelfItem], toggle: Bool = true) {
        guard !busy, !items.isEmpty else { return }
        if items.count == 1, let item = items.first { markRead(item) }
        if toggle, items.count == 1, let pin = library.pin(for: items[0]) {
            removePins([pin.id])
        } else {
            Task {
                do {
                    try await library.save(items)
                    announce("ピン留めしました")
                } catch { announce(error.localizedDescription) }
            }
        }
    }

    @discardableResult
    private func removePins(_ ids: Set<UUID>) -> Bool {
        do {
            try library.unpin(ids)
            unpinOrigin = tab
            announce(nil)
            return true
        } catch {
            announce(error.localizedDescription)
            return false
        }
    }

    func copyRequest(_ id: UUID) {
        let copied = ShelfTransfer.copy([ShelfItem(clipboard: .text(HandoffComposer.reference(for: id)))], to: clipboard())
        if composer.draft.ready == id {
            composer.draft.copied = copied
            composer.error = copied ? nil : "依頼は保存済みです。コピーを再試行してください。"
        }
        announce(copied ? "依頼文をコピーしました" : "コピーできませんでした")
    }

    private struct DraftOrigin {
        let tab: Tab
        let search: ShelfSearch
        let showsSearch: Bool
        let order: [UUID]
        let focus: UUID?
        let variant: UUID?
        let multiple: Bool
    }
    private var draftOrigin: DraftOrigin?

    private func restoreDraftOrigin() {
        guard let origin = draftOrigin else { return }
        draftOrigin = nil
        if tab != origin.tab { selectTab(origin.tab) }
        showsSearch = origin.showsSearch
        search = origin.search
        let ids = Dictionary(uniqueKeysWithValues: visible.map { ($0.shelfRowID, $0.id) })
        order = origin.order.compactMap { ids[$0] }
        cursor = origin.focus.flatMap { ids[$0] }
        anchor = cursor
        multiple = origin.multiple
        activeVariant = origin.variant
        revealID = cursor ?? order.first ?? visible.first?.id
    }

    func handoff(_ items: [ShelfItem]) {
        guard !busy else { return }
        searchFocused = false
        if items.count == 1, let item = items.first { markRead(item) }
        draftOrigin = DraftOrigin(tab: tab, search: search, showsSearch: showsSearch,
                                  order: selection.map(\.shelfRowID), focus: focused?.shelfRowID,
                                  variant: activeVariant, multiple: multiple)
        composer.begin(items)
        detail = .compose
    }

    @discardableResult
    func saveRequest() -> Task<Void, Never>? {
        guard !busy, detail == .compose, !composer.choosingDestination, !composer.picking,
              composer.draft.canPrepare, composer.draft.ready == nil else { return nil }
        let changeCount = clipboard().changeCount
        return Task {
            guard detail == .compose, composer.draft.ready == nil, let id = await composer.prepare() else { return }
            store.refresh()
            guard detail == .compose else { return }
            // Do not replace something the user copied while large attachments were being saved.
            if clipboard().changeCount == changeCount { copyRequest(id) }
            else { composer.error = "保存中にクリップボードが変わりました。必要なら依頼文をコピーしてください。" }
        }
    }

    func dismissDetail() {
        let closingDraft = detail == .compose
        composer.choosingDestination = false
        if detail == .templates && composer.editingTemplates { detail = .compose }
        else { detail = .preview }
        composer.picking = false
        composer.editingTemplates = false
        if closingDraft { restoreDraftOrigin() }
    }

    func pasteToApp(_ items: [ShelfItem]) {
        guard !items.isEmpty else { return }
        if items.count == 1, let item = items.first { markRead(item) }
        let board = clipboard()
        guard ShelfTransfer.copy(items, to: board) else { announce("コピーできませんでした"); return }
        if !directPaste.pasteIfAvailable(board: board, close: close) {
            announce("コピーしました。⌘V で貼り付け")
        }
    }

    var prefersPaste: Bool { UserDefaults.standard.object(forKey: "cc.returnPaste") as? Bool != false }

    func activate(_ items: [ShelfItem]) {
        guard let first = items.first else { return }
        if tab == .shelf, items.count == 1 { open(first) }
        else if prefersPaste { pasteToApp(items) }
        else { copy(items) }
    }

    func dragItems(for item: ShelfItem) -> [ShelfItem] {
        (selected.contains(item.id) ? selection : [item]).map(material(for:))
    }

    enum DropTarget { case draft, pin }

    var showsDropTargets: Bool {
        !draggedItems.isEmpty && !busy && (detail == .preview ||
            (detail == .compose && composer.draft.ready == nil && !composer.choosingDestination))
    }

    func beginItemDrag(_ items: [ShelfItem]) {
        // The selection or the displayed reply can change while AppKit tracks the drag.
        draggedItems = items
    }

    func endItemDrag() {
        if !draggedItems.isEmpty { draggedItems = [] }
    }

    func acceptItemDrop(_ target: DropTarget) -> Bool {
        guard showsDropTargets else { return false }
        let items = draggedItems
        endItemDrag()
        switch target {
        case .draft:
            if detail != .compose { handoff(items) }
            var existing = Set(composer.draft.items.map(\.id))
            composer.draft.items += items.filter { existing.insert($0.id).inserted }
        case .pin:
            pin(items, toggle: false)
        }
        return true
    }

    func copy(_ items: [ShelfItem]? = nil) {
        let targets = items ?? selection.map(material(for:))
        guard !targets.isEmpty else { return }
        if targets.count == 1, let item = targets.first { markRead(item) }
        announce(ShelfTransfer.copy(targets, to: clipboard()) ? "\(targets.count)件をコピーしました" : "コピーできませんでした")
    }

    @discardableResult
    func open(_ item: ShelfItem) -> Task<Void, Never>? {
        markRead(item)
        if tab != .shelf { copy([item]) }
        else if item.canEdit && item.kind != .link { edit(item) }
        else { return store.open(item) }
        return nil
    }

    func edit(_ item: ShelfItem) {
        guard item.canEdit, !composer.picking, pendingRemoval == nil,
              let row = visible.first(where: { material(for: $0).id == item.id }) else { return }
        markRead(row)
        searchFocused = false
        if selected != [row.id] {
            clearSelection()
            toggle(row.id)
            if item.handoff != nil { activeVariant = item.id }
        }
        detail = .edit
    }

    func deleteFromList() {
        guard detail == .preview, let focused, !multiple || !selected.isEmpty else { return }
        remove(selected.isEmpty ? [focused.id] : selected)
    }

    func remove(_ ids: Set<UUID>? = nil) {
        guard tab != .downloads, detail == .preview else { return }
        var targets = (ids ?? selected).intersection(visible.map(\.id))
        guard !busy, let index = visible.firstIndex(where: { targets.contains($0.id) }) else { return }
        announce(nil)
        if tab == .shelf {
            let threads = Set(visible.compactMap { targets.contains($0.id) ? $0.handoff?.id : nil })
            if !threads.isEmpty {
                for item in store.items {
                    if let id = item.handoff?.id, threads.contains(id) { targets.insert(item.id) }
                }
            }
            guard removeFromStore(targets) else { return }
        } else if tab == .history {
            history.remove(targets)
        } else {
            guard removePins(targets) else { return }
        }
        if tab != .pins && canUndoUnpin { library.finishUnpin() }
        clearSelection()
        if !visible.isEmpty {
            let next = visible[min(index, visible.count - 1)]
            toggle(next.id)
            revealID = next.id
        }
    }

    private func removeFromStore(_ targets: Set<UUID>) -> Bool {
        let removedItems = store.items.filter { targets.contains($0.id) }
        let files = removedItems.compactMap { $0.url?.standardizedFileURL }
        guard let receipt = store.removeForUndo(targets) else { return false }
        self.receipt = (receipt, Set(removedItems.map(\.shelfRowID)))
        removedFiles = Set(files.filter(\.isFileURL))
        removalTask?.cancel()
        removalTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(7))
            if !Task.isCancelled { self?.commitRemoval() }
        }
        return true
    }

    func undoRemoval() {
        let ids = removed
        guard !ids.isEmpty else { return }
        if canUndoUnpin {
            do { try library.undoUnpin() }
            catch { announce(error.localizedDescription); return }
            if tab != .pins { return }
        } else if tab == .history {
            history.undoRemoval()
        } else if tab == .shelf, let receipt {
            removalTask?.cancel()
            store.restore(receipt.removal)
            self.receipt = nil
            removedFiles.removeAll()
        }
        announce(nil)
        clearSelection()
        // Keep the restored row in focus without adding it to the next multi-selection.
        cursor = visible.first { ids.contains($0.shelfRowID) }?.id
        revealID = cursor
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
            announce(isDrop ? "この項目は追加できません" : "貼り付けられる項目がありません")
            return false
        }
        return add(data)
    }

    @discardableResult
    func add(_ contents: [ShelfTransfer.Payload]) -> Bool {
        guard !busy, !contents.isEmpty else { return false }
        if acceptsDraftItems {
            for payload in contents { composer.toggle(ShelfItem(clipboard: payload)) }
            return true
        }
        selectTab(.shelf)
        if showsSearch { endSearch() }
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
            announce("すでにcc: にあります")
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
        endItemDrag()
        editResult = nil
        draftOrigin = nil
        settingsPage = nil
        showsOptions = false
        library.stopWatching()
        composer.picking = false
        composer.editingTemplates = false
        detail = .preview
        cancelRemoval()
        expanded = false
        if showsSearch || search != ShelfSearch() { endSearch() }
        colorOutput = nil
        isTargeted = false
        clearSelection()
        announce(nil)
    }

    func moveKeySection(by offset: Int) {
        if let next = KeySection(rawValue: keySection.rawValue + offset) { keySection = next }
    }
}
