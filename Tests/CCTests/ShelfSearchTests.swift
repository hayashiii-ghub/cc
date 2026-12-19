import AppKit
import Carbon.HIToolbox
import Testing
@testable import CC

@MainActor
struct ShelfSearchTests {
    private let fixture = ShelfStoreTestFixture()

    @Test func statusMenuKeepsShelfControlsInsideTheShelf() throws {
        _ = NSApplication.shared
        let store = fixture.makeStore()
        let app = CCApplication(store: store)
        let status = app.makeStatusMenu()
        let menu = status.menu
        app.menuNeedsUpdate(menu)
        let commands = menu.items.filter { !$0.isSeparatorItem && !$0.isHidden }
        #expect(commands.map(\.title) == [
            "Add Files", "Paste", "Copy All to Folder", "Clear All", "Settings", "Help", "Quit cc:"
        ])
        #expect(commands.filter { $0.target === app }.allSatisfy { $0.image == nil })
        #expect(menu.item(withTitle: "Copy All to Folder")?.isEnabled == false)
        #expect(menu.item(withTitle: "Clear All")?.isEnabled == false)
        let mine = try fixture.repository.addText("Draft")
        let theirs = try fixture.repository.addText("Notes", source: "codex")
        store.refresh()
        app.menuNeedsUpdate(menu)
        #expect(menu.item(withTitle: "Copy All to Folder")?.isEnabled == true)
        #expect(menu.item(withTitle: "Clear All")?.isEnabled == true)
        #expect(try fixture.repository.list() == [mine, theirs])
    }

    @Test func termsMatchAcrossFieldsWithoutReadingFiles() throws {
        let repo = fixture.repository
        let text = try repo.addText("Heading\n春の企画", title: "Résumé", source: "claude", note: "Draft")
        let link = try repo.addLink(#require(URL(string: "https://example.org/資料")))
        let model = ShelfSession(store: fixture.makeStore())
        model.startSearch()
        model.search.query = "resume  企画　Code DRAFT "
        #expect(model.visible.map(\.id) == [text.id])
        model.search.query = "資料"
        #expect(model.visible.map(\.id) == [link.id])
        model.search.agentsOnly = true
        #expect(model.visible.isEmpty)
        model.search.query = " "
        #expect(model.visible.map(\.id) == [text.id])

        let entries: [ShelfItem] = [
            .init(kind: .folder, title: "Assets", detail: ""),
            .init(kind: .file, title: "File", detail: "", url: URL(fileURLWithPath: "/private/example.pdf")),
            .init(kind: .image, title: "Photo", detail: "", source: "Other Agent")
        ]
        #expect(ShelfSearch(kind: .files).results(in: entries) == [entries[1], entries[0]])
        #expect(ShelfSearch(query: "pdf").results(in: entries) == [entries[1]])
        #expect(ShelfSearch(query: "private").results(in: entries).isEmpty)
        #expect(ShelfSearch(kind: .images, agentsOnly: true).results(in: entries) == [entries[2]])
    }

    @Test func hiddenItemsAreExcludedFromCopyRemoveAndUndo() throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let repo = fixture.repository
        let mine = try repo.addText("Personal")
        let agent = try repo.addText("Shared", source: "codex")
        let model = ShelfSession(store: fixture.makeStore(), clipboard: { board })
        model.selectAll()
        model.startSearch()
        model.search.agentsOnly = true
        #expect(model.selected == [agent.id])
        model.selectAll()
        model.copy()
        #expect(board.string(forType: .string) == "Shared")
        model.remove()
        #expect(try repo.list() == [mine])
        #expect(model.visible.isEmpty)
        model.undoRemoval()
        #expect(model.visible.map(\.id) == [agent.id])
        model.leave()
        #expect(!model.showsSearch && !model.searchFocused)
        #expect(model.visible.map(\.id) == [agent.id, mine.id])
    }

    @Test func externalChangesRespectFiltersAndLocalAddsBecomeVisible() throws {
        let repo = fixture.repository
        let model = ShelfSession(store: fixture.makeStore())
        model.startSearch()
        model.search.agentsOnly = true
        model.search.kind = .links
        _ = try repo.addText("Notes", source: "codex")
        let link = try repo.addLink(#require(URL(string: "https://example.org")), source: "codex")
        model.store.refresh()
        #expect(model.visible.map(\.id) == [link.id])
        model.selectAll()
        try repo.remove(link.id)
        model.store.refresh()
        #expect(model.visible.isEmpty && model.selected.isEmpty)
        model.add([.text("Local")])
        #expect(!model.showsSearch)
        #expect(model.visible.map(\.text) == ["Local", "Notes"])
    }

    @Test func keyboardFocusRangeNavigationAndEscape() throws {
        var reads = 0
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let model = ShelfSession(store: fixture.makeStore(), clipboard: { reads += 1; return board })
        var closed = false
        model.close = { closed = true }
        model.add([.text("One"), .text("Two"), .text("Three"), .text("Four")])
        let all = model.visible
        func key(_ code: Int, _ flags: NSEvent.ModifierFlags = [], editing: Bool = false) throws -> Bool {
            let event = try #require(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "",
                isARepeat: false, keyCode: UInt16(code)))
            return model.handle(event, editingSearch: editing)
        }
        #expect(try key(kVK_ANSI_F, .command))
        #expect(model.searchFocused)
        #expect(try !key(kVK_Space, editing: true))
        #expect(!model.expanded)
        for command in [kVK_ANSI_C, kVK_ANSI_V, kVK_ANSI_A, kVK_Delete, kVK_ForwardDelete, kVK_ANSI_Z] {
            #expect(try !key(command, .command, editing: true))
        }
        #expect(reads == 0 && model.selected.isEmpty)
        #expect(try key(kVK_DownArrow, editing: true))
        #expect(!model.searchFocused)
        #expect(model.selection == [all[0]])
        #expect(try key(kVK_Space))
        #expect(model.expanded && !model.showsIcons)
        #expect(try key(kVK_Space))
        #expect(!model.expanded)
        model.moveSelection(by: 2, extending: true)
        #expect(model.selection == Array(all.prefix(3)))
        model.moveSelection(by: -1, extending: true)
        #expect(model.selection == Array(all.prefix(2)))
        #expect(try key(kVK_Escape))
        #expect(model.selected.isEmpty && model.showsSearch)
        #expect(try key(kVK_Escape))
        #expect(!model.showsSearch && !closed)
        #expect(try key(kVK_Escape))
        #expect(closed && reads == 0)
    }

    @Test func settingsNavigateIndependentlyAndResumeTheFilteredSelection() throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        var reads = 0
        let model = ShelfSession(store: fixture.makeStore(), clipboard: { reads += 1; return board })
        model.showHistory(.text("first draft"))
        model.showHistory(.text("second draft"))
        model.showHistory(.text("other"))
        model.startSearch()
        model.search.query = "draft"
        model.selectAll()
        model.reorder(0, by: 1)
        let order = model.order
        model.startSearch()
        model.expanded = true
        let size = model.workspaceSize

        func key(_ code: Int, _ flags: NSEvent.ModifierFlags = []) throws -> Bool {
            let event = try #require(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "",
                isARepeat: false, keyCode: UInt16(code)))
            return model.handle(event, editingSearch: model.searchFocused)
        }
        #expect(try key(kVK_ANSI_Comma, .command))
        #expect(model.settingsPage == .home && !model.searchFocused)
        #expect(model.workspaceSize == CGSize(width: 342, height: 400))
        #expect(try key(kVK_UpArrow))
        #expect(model.settingsPage == .home)
        for page in SettingsPage.details {
            #expect(try key(kVK_DownArrow))
            #expect(model.settingsPage == page)
            #expect(model.workspaceSize == CGSize(width: 698, height: 400))
        }
        #expect(try key(kVK_DownArrow))
        #expect(model.settingsPage == .about)
        for code in [kVK_Delete, kVK_ANSI_C, kVK_ANSI_V, kVK_ANSI_1, kVK_ANSI_E] {
            _ = try key(code, .command)
        }
        _ = try key(kVK_Return)
        #expect(!model.add([.text("hidden import")]))
        #expect(!model.receive(board, isDrop: true))
        #expect(reads == 0 && model.history.items.count == 3)
        #expect(try key(kVK_Escape))
        #expect(model.settingsPage == .home && !model.searchFocused)
        #expect(model.workspaceSize == CGSize(width: 342, height: 400))
        #expect(try key(kVK_Escape))
        #expect(!model.showsSettings && model.tab == .history)
        #expect(model.workspaceSize == size)
        #expect(model.expanded && model.searchFocused && model.search.query == "draft")
        #expect(model.detail == .preview && model.order == order && order.count == 2)
    }

    @Test func settingsKeepEditsAndDraftsAndLeaveResetsThePanel() throws {
        let model = ShelfSession(store: fixture.makeStore())
        model.showHistory(.text("Before"))
        let draftItem = try #require(model.preview)
        model.edit(draftItem)
        let event = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
            windowNumber: 0, context: nil, characters: ",", charactersIgnoringModifiers: ",",
            isARepeat: false, keyCode: UInt16(kVK_ANSI_Comma)))
        #expect(model.handle(event, editingText: true))
        #expect(model.showsSettings && model.detail == .edit)
        model.dismissSettings()
        #expect(model.detail == .edit && model.preview == draftItem)
        model.handoff([draftItem])
        model.composer.draft.text = "未保存の依頼"
        model.showSettings(.agents)
        #expect(model.settingsPage == .agents)
        model.backInSettings()
        #expect(model.settingsPage == .home && model.detail == .compose)
        model.dismissSettings()
        #expect(model.detail == .compose && model.composer.draft.text == "未保存の依頼")
        #expect(model.composer.draft.items == [draftItem])
        #expect(try fixture.repository.list().isEmpty)
        model.showSettings()
        model.leave()
        #expect(!model.showsSettings && model.detail == .preview)
        model.requestClearHistory()
        model.showSettings()
        #expect(!model.showsSettings && model.pendingRemoval != nil)
    }

    @Test func returningFromSettingsDoesNotMarkUnseenItemsRead() throws {
        let model = ShelfSession(store: fixture.makeStore())
        model.showSettings(.about)
        let item = try fixture.repository.addText("Incoming", source: "codex")
        model.store.refresh()
        #expect(model.store.unreadItemIDs == [item.id])
        model.backInSettings()
        #expect(model.settingsPage == .home && !model.showsBothPanes)
        #expect(model.store.unreadItemIDs == [item.id])
        model.leave()
        #expect(model.store.unreadItemIDs == [item.id])
        model.showSettings()
        model.dismissSettings()
        #expect(model.store.unreadItemIDs == [item.id])
        #expect(model.preview?.id == item.id)
    }

    @Test(arguments: [kVK_Delete, kVK_ForwardDelete])
    func commandSelectRemoveAndUndoOnlyAffectSearchResults(deleteKey: Int) throws {
        let repo = fixture.repository
        let one = try repo.addText("Match 1")
        let hidden = try repo.addText("Hidden")
        let two = try repo.addText("Match 2")
        let model = ShelfSession(store: fixture.makeStore())
        func command(_ code: Int, editing: Bool = false) throws -> Bool {
            let event = try #require(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
                windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "",
                isARepeat: false, keyCode: UInt16(code)))
            return model.handle(event, editingSearch: editing)
        }
        #expect(try command(kVK_ANSI_A))
        #expect(model.selected == [one.id, hidden.id, two.id])
        #expect(try command(kVK_ANSI_F))
        model.search.query = "Match"
        #expect(try !command(deleteKey, editing: true))
        #expect(try repo.list() == [one, hidden, two])
        model.toggle(one.id)
        #expect(model.selected == [two.id])
        #expect(try command(kVK_ANSI_A))
        #expect(model.selected == [one.id, two.id])
        #expect(try command(deleteKey))
        #expect(try repo.list() == [hidden])
        #expect(model.selected.isEmpty && model.visible.isEmpty)
        #expect(try command(kVK_ANSI_Z))
        #expect(try repo.list() == [one, hidden, two])
        #expect(model.visible.map(\.id) == [two.id, one.id])
    }

    @Test func commandClicksToggleEachRowWithoutOpeningIt() throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let first = try fixture.repository.addText("First")
        let second = try fixture.repository.addText("Second")
        let model = ShelfSession(store: fixture.makeStore(), clipboard: { board })
        model.toggle(first.id)
        let row = try #require(model.visible.first)
        let source = ShelfItemsDragSourceView(items: [row], isEnabled: true)
        source.session = model
        source.row = row
        source.frame = NSRect(x: 0, y: 0, width: 100, height: 40)
        func click(_ count: Int) throws {
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                let event = try #require(NSEvent.mouseEvent(
                    with: type, location: NSPoint(x: 10, y: 10), modifierFlags: .command, timestamp: 0,
                    windowNumber: 0, context: nil, eventNumber: 0, clickCount: count, pressure: 1))
                if type == .leftMouseDown { source.mouseDown(with: event) } else { source.mouseUp(with: event) }
            }
        }
        try click(1)
        #expect(model.selected == [first.id, second.id])
        try click(2)
        #expect(model.selected == [first.id])
        #expect(board.string(forType: .string) == nil)
    }

    @Test func shelfPreferencesSurviveRelaunchAndGridNavigationUsesColumns() throws {
        let suite = "cc.shelf.test.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = ShelfStore(repository: fixture.repository, defaults: defaults)
        #expect(!store.staysOpen)
        store.showsIcons = true
        store.staysOpen = true
        let reopened = ShelfStore(repository: fixture.repository, defaults: defaults)
        #expect(reopened.showsIcons && reopened.staysOpen)
        let model = ShelfSession(store: reopened)
        model.add([.text("A"), .text("B"), .text("C"), .text("D")])
        let event = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "",
            isARepeat: false, keyCode: UInt16(kVK_DownArrow)))
        #expect(model.handle(event))
        #expect(model.handle(event))
        #expect(model.selection.first?.text == "A")
        model.expanded = true
        #expect(!model.showsIcons && reopened.showsIcons)
        model.leave()
        #expect(model.showsIcons && !model.expanded)
        model.startSearch()
        model.search.query = "missing"
        #expect(model.workspaceSize == ShelfLayout(expanded: false).listSize)
    }
}
