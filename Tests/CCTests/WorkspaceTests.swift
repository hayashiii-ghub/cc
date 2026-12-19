import AppKit
import Carbon.HIToolbox
import CCCore
import SwiftUI
import Testing
@testable import CC

@MainActor
struct WorkspaceTests {
    private let fixture = ShelfStoreTestFixture()

    private func press(_ code: Int, _ flags: NSEvent.ModifierFlags = [], in model: ShelfSession,
                       editing: Bool = false, repeating: Bool = false) throws -> Bool {
        let event = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0,
            context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: repeating,
            keyCode: UInt16(code)))
        return model.handle(event, editingSearch: model.searchFocused, editingText: editing)
    }

    @Test func tabsAndKeyboardGuideRespectTheCurrentSelection() throws {
        let model = ShelfSession(store: fixture.makeStore())
        model.showHistory(.text("A"))
        model.showHistory(.text("B"))
        #expect(try press(kVK_ANSI_1, .command, in: model))
        #expect(model.tab == .shelf)
        #expect(try press(kVK_Tab, .control, in: model))
        #expect(model.tab == .history)
        #expect(try press(kVK_ANSI_3, .command, in: model))
        #expect(model.tab == .pins)
        #expect(try press(kVK_Tab, [.control, .shift], in: model))
        #expect(model.tab == .history)
        #expect(try press(kVK_DownArrow, in: model))
        let selection = model.selected
        #expect(selection.count == 1)
        #expect(try press(kVK_ANSI_Slash, .command, in: model))
        #expect(model.detail == .shortcuts)
        for section in ShelfSession.KeySection.allCases.dropFirst() {
            #expect(try press(kVK_DownArrow, in: model))
            #expect(model.keySection == section)
        }
        #expect(try press(kVK_UpArrow, in: model))
        #expect(model.keySection == .handoff)
        #expect(try press(kVK_Delete, .command, in: model))
        #expect(try press(kVK_Escape, in: model))
        #expect(model.detail == .preview && model.selected == selection && model.history.items.count == 2)
    }

    @Test func composingKeepsTypingAndMaterialPickingSeparate() throws {
        let model = ShelfSession(store: fixture.makeStore())
        model.showHistory(.text("添付用"))
        #expect(try press(kVK_ANSI_N, .command, in: model))
        #expect(model.detail == .compose && model.composer.draft.items.isEmpty)
        model.composer.draft.text = "下書き"
        for key in [kVK_ANSI_C, kVK_ANSI_V, kVK_ANSI_A, kVK_ANSI_1, kVK_Delete, kVK_Return] {
            #expect(try !press(key, .command, in: model, editing: true))
        }
        #expect(try !press(kVK_Return, in: model, editing: true))
        #expect(try press(kVK_ANSI_A, [.command, .shift], in: model, editing: true))
        #expect(model.composer.picking)
        #expect(try press(kVK_Return, in: model))
        #expect(try press(kVK_Return, in: model, repeating: true))
        #expect(model.composer.draft.items.compactMap(\.text) == ["添付用"])
        #expect(try press(kVK_Delete, .command, in: model))
        #expect(model.history.items.count == 1)
        #expect(try press(kVK_ANSI_KeypadEnter, .command, in: model))
        #expect(!model.composer.picking && model.detail == .compose)
        #expect(try press(kVK_Escape, in: model, editing: true))
        #expect(try press(kVK_ANSI_N, .command, in: model))
        #expect(model.composer.draft.text == "下書き" && model.composer.draft.items.count == 1)
        #expect(try fixture.repository.list().isEmpty)
    }

    @Test func shortcutsCopyTheRequestButContinueWithTheDisplayedVariant() throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let repo = fixture.repository
        let id = try repo.createRequest(title: "確認", target: "手動", instruction: "直す", inputs: [.text("元の素材")])
        let reply = try repo.addText("返信", source: "codex", note: CCHandoff(.reply, id: id, label: "文案").note)
        let model = ShelfSession(store: fixture.makeStore(), clipboard: { board })
        #expect(model.preview?.id == reply.id)
        let row = try #require(model.focused)
        #expect(ShelfItemAppearance(item: model.material(for: row)).visibleSubtitle == "Codex · 文案")
        #expect(try press(kVK_LeftArrow, .option, in: model))
        #expect(model.preview?.text == "元の素材")
        #expect(ShelfItemAppearance(item: model.material(for: row)).visibleSubtitle == "元の素材 1")
        #expect(try press(kVK_ANSI_C, .command, in: model))
        #expect(board.string(forType: .string) == "元の素材")
        #expect(try press(kVK_ANSI_C, [.command, .shift], in: model))
        let reference = try #require(board.string(forType: .string))
        #expect(reference.contains("request \(id.uuidString)") && reference.contains("reply \(id.uuidString)"))
        #expect(!reference.contains(reply.id.uuidString))
        #expect(try press(kVK_RightArrow, .option, in: model))
        #expect(try press(kVK_Return, .command, in: model))
        #expect(model.composer.draft.items.map(\.id) == [reply.id])
        #expect(try press(kVK_Escape, in: model))
        #expect(try press(kVK_ANSI_KeypadEnter, in: model))
        #expect(model.detail == .edit && model.preview?.id == reply.id)
    }

    @Test(arguments: [kVK_Delete, kVK_ForwardDelete])
    func plainDeleteUsesTheHighlightedRowAndDoesNotRepeat(_ key: Int) throws {
        let repo = fixture.repository
        let first = try repo.addText("残す")
        let second = try repo.addText("削除")
        let model = ShelfSession(store: fixture.makeStore())
        #expect(model.selected.isEmpty && model.preview?.id == second.id)
        #expect(try !press(key, in: model, editing: true))
        model.startSearch()
        #expect(try !press(key, in: model))
        model.endSearch()
        #expect(try repo.list() == [first, second])
        #expect(try press(key, in: model))
        #expect(try press(key, in: model, repeating: true))
        #expect(model.showsUndo && model.undoMessage == "削除しました")
        #expect(try repo.list() == [first])
        #expect(try press(kVK_ANSI_Z, .command, in: model))
        #expect(try repo.list() == [first, second])
        #expect(!model.showsUndo)
        model.selectAll()
        #expect(try press(key, in: model))
        #expect(model.undoMessage == "2件を削除しました")
        #expect(model.visible.isEmpty)
        model.undoRemoval()
        #expect(try repo.list() == [first, second])
    }

    @Test func settingsKeepHomeAnchoredAndOnlyCloseOneLevelPerEscape() throws {
        let model = ShelfSession(store: fixture.makeStore())
        model.showHistory(.text("編集中"))
        model.edit(try #require(model.preview))
        let screen = CGRect(x: -1600, y: 0, width: 1600, height: 1000)
        for expanded in [false, true] {
            model.expanded = expanded
            for x in [screen.minX + 24, screen.maxX - 24] {
                let anchor = ShelfLayout.Anchor.menu(x)
                model.showSettings()
                let home = model.placement(at: anchor, in: screen)
                #expect(home.frame.size == CGSize(width: 342, height: 400))
                for page in SettingsPage.details {
                    model.showSettings(page)
                    let split = model.placement(at: anchor, in: screen)
                    #expect(split.frame.size == CGSize(width: 698, height: 400))
                    #expect(split.detailOnLeft == (x > screen.midX))
                    #expect(split.frame.minX + split.listOffset == home.frame.minX)
                    #expect(split.frame.maxY == home.frame.maxY)
                    #expect(screen.contains(split.frame))
                }
                #expect(try press(kVK_Escape, in: model))
                #expect(try press(kVK_Escape, in: model, repeating: true))
                #expect(model.settingsPage == .home && model.placement(at: anchor, in: screen).frame == home.frame)
                #expect(try press(kVK_Escape, in: model))
                #expect(!model.showsSettings && model.detail == .edit && model.preview?.text == "編集中")
            }
        }
    }

    @Test func deletionKeepsTheNextRowInPlaceAndSkipsEditorsAndSettings() throws {
        let model = ShelfSession(store: fixture.makeStore())
        for label in ["A", "B", "C"] { model.showHistory(.text(label)) }
        model.click(model.visible[1])
        #expect(try press(kVK_Delete, in: model))
        #expect(model.preview?.text == "A" && model.showsUndo)
        #expect(try press(kVK_ANSI_Z, .command, in: model))
        #expect(model.visible.compactMap(\.text) == ["C", "B", "A"])
        #expect(model.selected.isEmpty && model.focused?.text == "B")
        #expect(model.revealID == model.focused?.id)
        #expect(try press(kVK_Delete, in: model))
        #expect(model.visible.compactMap(\.text) == ["C", "A"])
        #expect(try press(kVK_ANSI_Z, .command, in: model))
        model.handoff([])
        #expect(try !press(kVK_Delete, in: model))
        model.dismissDetail()
        model.showSettings()
        #expect(try !press(kVK_Delete, in: model))
        model.dismissSettings()
        #expect(model.history.items.count == 3)
    }

    @Test func removingOneShelfItemRequiresSelectionAndCanBeUndone() throws {
        let repo = fixture.repository
        let first = try repo.addText("First")
        let second = try repo.addText("Second")
        let model = ShelfSession(store: fixture.makeStore())
        #expect(model.preview?.id == second.id)
        model.remove()
        #expect(try repo.list() == [first, second])

        model.click(try #require(model.visible.last))
        model.remove()
        #expect(try repo.list() == [second])
        #expect(model.removed == [first.id])
        model.undoRemoval()
        #expect(try repo.list() == [first, second])
    }

    @Test func unreadCountsMatchShelfRowsAcrossRepliesAndRelaunch() throws {
        let repo = fixture.repository
        let store = fixture.makeStore()
        let model = ShelfSession(store: store)
        let request = try repo.createRequest(title: "画像", target: "手動", instruction: "確認", inputs: [.text("素材")])
        store.refresh()
        #expect(model.visible.count == 1)
        #expect(store.unreadRowIDs.isEmpty)
        #expect(store.unreadItemIDs.isEmpty)
        let second = try repo.createRequest(title: "資料", target: "手動", instruction: "", inputs: [.text("A"), .text("B")])
        let plain = try repo.addText("メモ", source: "codex")
        store.refresh()
        #expect(model.visible.count == 3)
        #expect(!store.unreadRowIDs.contains(second))
        #expect(store.unreadRowIDs == [plain.id])
        store.markSeen(rowID: plain.id)
        #expect(fixture.makeStore().unreadRowIDs.isEmpty)

        let tag = CCHandoff(.reply, id: request).note
        _ = try repo.addText("案1", source: "codex", note: tag)
        _ = try repo.addText("案2", source: "codex", note: tag)
        store.refresh()
        #expect(store.unreadRowIDs == [request])
        #expect(model.visible.first?.handoff?.id == request)
        store.markSeen(rowID: request)
        #expect(fixture.makeStore().unreadRowIDs.isEmpty)
        _ = try repo.addText("案3", source: "codex", note: tag)
        store.refresh()
        #expect(store.unreadRowIDs == [request])
        let other = try repo.addText("別の返信", source: "claude", note: CCHandoff(.reply, id: second).note)
        store.refresh()
        model.selectTab(.shelf)
        #expect(store.unreadRowIDs == [request, second])
        model.click(try #require(model.visible.first { $0.shelfRowID == request }))
        #expect(fixture.makeStore().unreadItemIDs == [other.id])
        model.click(try #require(model.visible.first { $0.shelfRowID == second }))
        #expect(store.unreadRowIDs.isEmpty)
        #expect(store.unreadItemIDs.isEmpty)
    }

    @Test(arguments: [false, true])
    func requestRowDragsOneReferenceAndKeepsTheDisplayedMaterialForOptionDrag(icons: Bool) throws {
        _ = NSApplication.shared
        let repo = fixture.repository
        let png = try #require(try sampleImage().clipboardImage?.data)
        let id = try repo.createRequest(title: "比較", target: "手動", instruction: "違いを教えて",
                                        inputs: [.image(png, "png"), .text("比較用のメモ")])
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let model = ShelfSession(store: fixture.makeStore())
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: icons ? 106 : 330, height: icons ? 86 : 51),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        defer { panel.close() }
        let container = try #require(panel.contentView)

        func checkRow() throws {
            let row = try #require(model.focused)
            let material = try #require(model.preview)
            let host = NSHostingView(rootView: ShelfItemRow(item: row, model: model, icons: icons))
            host.sizingOptions = []
            host.frame = container.bounds
            container.addSubview(host)
            defer { host.removeFromSuperview() }
            container.layoutSubtreeIfNeeded()
            let center = NSPoint(x: container.bounds.midX, y: container.bounds.midY)
            let source = try #require(container.hitTest(center) as? ShelfItemsDragSourceView)
            let payload = source.pasteboardItems(modifiers: [])
            board.clearContents()
            #expect(board.writeObjects(payload.map { ShelfItemDragWriter(item: $0) }))
            #expect(board.pasteboardItems?.count == 1)
            #expect(board.string(forType: .fileURL) == nil)
            #expect(board.string(forType: ShelfDragPayload.pasteboardType) == material.id.uuidString)
            let field = NSTextView()
            #expect(field.readSelection(from: board, type: .string))
            #expect(field.string == HandoffComposer.reference(for: id))
            #expect(source.pasteboardItems(modifiers: .option) == [material])
            #expect(source.items == [material])
        }

        #expect(model.preview?.kind == .image)
        try checkRow()
        let reply = try repo.addText("提案", source: "codex", note: CCHandoff(.reply, id: id).note)
        model.store.refresh()
        #expect(model.preview?.id == reply.id)
        try checkRow()
        model.search.query = "比較用のメモ"
        #expect(model.preview?.text == "比較用のメモ")
        try checkRow()
    }

    @Test func imageRequestDisplaysAndDragsTheActualMaterialAndRespectsVariantChoice() async throws {
        let model = ShelfSession(store: fixture.makeStore())
        let picture = try sampleImage()
        let bytes = try #require(picture.clipboardImage?.data)
        model.showHistory(.picture(bytes, "png"), title: "PNG Image - コピー.png")
        model.handoff(model.targets)
        let prepared = await model.composer.prepare()
        let id = try #require(prepared)
        model.store.refresh()
        #expect(model.store.unreadRowIDs.isEmpty)
        model.selectTab(.shelf)
        let row = try #require(model.visible.first)
        #expect(row.title == "PNG Image - コピー.png")
        #expect(model.material(for: row).kind == .image)
        let input = try #require(model.preview)
        #expect(input == model.material(for: row))
        #expect(try Data(contentsOf: #require(input.url)) == bytes)
        model.click(row)
        #expect(model.dragItems(for: row) == [input])
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        #expect(board.writeObjects([ShelfItemDragWriter(item: input)]))
        #expect(board.string(forType: .fileURL) == input.url?.absoluteString)
        #expect(board.string(forType: .string) == nil)
        let reply = try fixture.repository.addText("A", source: "codex", note: CCHandoff(.reply, id: id).note)
        model.store.refresh()
        let updated = try #require(model.visible.first)
        #expect(updated.id == reply.id)
        model.activeVariant = input.id
        #expect(model.dragItems(for: updated) == [input])
        model.detail = .edit
        #expect(model.editingImage && model.preview == input)
        #expect(model.workspaceSize == NSSize(width: 800, height: 560))
        model.dismissDetail()
        model.remove()
        #expect(model.pendingRemoval == nil && model.removed == [id])
        #expect(try fixture.repository.list().isEmpty)
        model.undoRemoval()
        #expect(try fixture.repository.list().count == 3)
        #expect(try Data(contentsOf: #require(input.url)) == bytes)
    }

    @Test func savedRequestDragsTheSameReferenceFromReceiptAndReplyPreview() async throws {
        _ = NSApplication.shared
        let board = NSPasteboard.withUniqueName()
        let drag = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally(); drag.releaseGlobally() }
        let model = ShelfSession(store: fixture.makeStore(), clipboard: { board })
        model.handoff([ShelfItem(clipboard: .text("原稿")), ShelfItem(clipboard: .text("メモ"))])
        model.composer.draft.text = "書き直して"
        await model.saveRequest()?.value
        let id = try #require(model.composer.draft.ready)
        let reference = try #require(board.string(forType: .string))
        #expect(reference.contains("request \(id.uuidString)"))
        board.clearContents()
        board.setString("別のコピー", forType: .string)

        func dragSources(_ view: NSView) -> [ShelfItemsDragSourceView] {
            if let source = view as? ShelfItemsDragSourceView { return [source] }
            return view.subviews.flatMap { dragSources($0) }
        }

        func checkHandle() throws {
            let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 310, height: 370),
                                styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.isReleasedWhenClosed = false
            defer { panel.close() }
            let container = try #require(panel.contentView)
            let host = NSHostingView(rootView: DetailPane(model: model))
            host.sizingOptions = []
            host.frame = container.bounds
            container.addSubview(host)
            container.layoutSubtreeIfNeeded()
            let handle = try #require(dragSources(host).first { $0.items.first?.text == reference })
            let center = handle.convert(NSPoint(x: handle.bounds.midX, y: handle.bounds.midY), to: container)
            let hitsHandle = container.hitTest(center) === handle
            #expect(hitsHandle, "ドラッグ位置 \(center)・領域 \(handle.bounds)")
            drag.clearContents()
            #expect(drag.writeObjects(handle.items.map { ShelfItemDragWriter(item: $0) }))
            #expect(drag.pasteboardItems?.count == 1)
            #expect(drag.string(forType: .fileURL) == nil)
            let field = NSTextView()
            #expect(field.readSelection(from: drag, type: .string))
            #expect(field.string == reference)
            #expect(board.string(forType: .string) == "別のコピー")
        }

        try checkHandle()
        model.dismissDetail()
        let reply = try fixture.repository.addText("返信", source: "codex", note: CCHandoff(.reply, id: id).note)
        model.store.refresh()
        #expect(model.preview?.id == reply.id)
        try checkHandle()
        let row = try #require(model.focused)
        #expect(model.dragItems(for: row).map(\.id) == [reply.id])
        #expect(try fixture.repository.request(id).compactMap(\.text) == ["書き直して", "原稿", "メモ"])
    }

    @Test func draggingClipboardImageProvidesBothFileURLAndOriginalBytes() throws {
        let image = try sampleImage()
        let writer = ShelfItemDragWriter(item: image)
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        #expect(board.writeObjects([writer]))
        let url = try #require(writer.temporaryFile)
        defer { try? FileManager.default.removeItem(at: url) }
        let urls = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]
        #expect(urls == [url])
        #expect(url.pathExtension == "png")
        #expect(try Data(contentsOf: url) == image.clipboardImage?.data)
        #expect(board.data(forType: .png) == image.clipboardImage?.data)
        #expect(board.string(forType: ShelfDragPayload.pasteboardType) == image.id.uuidString)
        #expect(try fixture.repository.list().isEmpty)
    }

    @Test func persistentPinsAreIsolatedFromClipboardAndSharedStore() async throws {
        let model = ShelfSession(store: fixture.makeStore())
        let original = fixture.rootURL.appendingPathComponent("private.txt")
        try Data("私用".utf8).write(to: original)
        model.showHistory(.text("個人メモ"))
        model.showHistory(.file(original))
        try await model.library.save(model.visible)
        #expect(model.visible.allSatisfy { model.library.pin(for: $0) != nil })
        model.history.clear()
        let next = ShelfSession(store: fixture.makeStore())
        next.selectTab(.pins)
        #expect(next.visible.count == 2)
        #expect(next.visible.first?.text == "個人メモ")
        let url = try #require(next.visible.last?.url)
        #expect(url != original)
        #expect(try String(contentsOf: url, encoding: .utf8) == "私用")
        #expect(try fixture.repository.list().isEmpty)
        next.selectAll()
        next.remove()
        #expect(next.visible.isEmpty)
        #expect(next.showsUndo && next.removed.count == 2)
        #expect(try press(kVK_ANSI_Z, .command, in: next))
        #expect(next.visible.count == 2 && !next.showsUndo)
        #expect(try String(contentsOf: url, encoding: .utf8) == "私用")
        next.selectAll()
        next.deleteFromList()
        next.library.finishUnpin()
        #expect(!next.showsUndo && !FileManager.default.fileExists(atPath: url.path))
        #expect(try String(contentsOf: original, encoding: .utf8) == "私用")
    }

    @Test func downloadsRefreshDoesNotImportChangeOrRemoveOriginals() async throws {
        let folder = fixture.rootURL.appendingPathComponent("Downloads", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for name in ["file.txt", ".hidden", "pending.crdownload"] {
            try Data(name.utf8).write(to: folder.appendingPathComponent(name))
        }
        let library = ClipboardLibrary(root: fixture.rootURL, downloads: folder)
        await library.refreshDownloads()
        let first = try #require(library.downloads.first)
        #expect(first.title == "file.txt" && library.downloads.count == 1)
        await library.refreshDownloads()
        #expect(library.downloads.first?.id == first.id)
        #expect(try fixture.repository.list().isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).count == 3)
    }

    @Test func orderedSelectionFlowsToClipboardDragAndRequest() async throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let model = ShelfSession(store: fixture.makeStore(), clipboard: { board })
        for text in ["One", "Two", "Three"] { model.showHistory(.text(text)) }
        let all = model.visible
        model.click(all[1])
        model.click(all[0], flags: .command)
        model.click(all[2], flags: .command)
        model.reorder(2, by: -1)
        #expect(model.dragItems(for: all[0]).compactMap(\.text) == ["Two", "One", "Three"])
        model.pasteToApp(model.targets)
        #expect(board.string(forType: .string) == "Two\nOne\nThree")
        model.handoff(model.targets)
        let prepared = await model.composer.prepare()
        let id = try #require(prepared)
        #expect(try fixture.repository.request(id).dropFirst().compactMap(\.text) == ["Two", "One", "Three"])
    }

    @Test func agentDetailsFoldBeforeLeavingSettings() throws {
        let model = ShelfSession(store: fixture.makeStore())
        model.showSettings(.agents)
        let size = model.workspaceSize
        model.agentDetailsExpanded = true
        #expect(try press(kVK_Escape, in: model))
        #expect(!model.agentDetailsExpanded && model.settingsPage == .agents && model.workspaceSize == size)
        #expect(try press(kVK_Escape, in: model, repeating: true))
        #expect(model.settingsPage == .agents)
        #expect(try press(kVK_Escape, in: model))
        #expect(model.settingsPage == .home)
        model.showSettings(.agents)
        model.agentDetailsExpanded = true
        model.showSettings(.clipboard)
        #expect(!model.agentDetailsExpanded)
    }

    @Test func rexRecognizesGrokWithoutTreatingOtherTerminalsAsGrok() throws {
        func route(_ records: [[String: Any]]) -> RexDestination? {
            RexDestination.destination(session: "s", block: "b", title: "仕事", records: records)
        }
        let owner: [String: Any] = ["pid": 42, "name": "agent-host-2.0.21-macos-aarch64"]
        let root: [String: Any] = ["id": "", "app": "grok", "owner": owner, "state": "blocked"]
        let child: [String: Any] = ["id": "worker", "effective_app": "grok", "state": "idle", "owner": owner]
        let blocked = try #require(route([child, root]))
        #expect(blocked.agent == "Grok Build" && !blocked.idle)
        #expect(route([child]) == nil)
        for (app, name) in [("grok", "Grok Build"), ("grok-build", "Grok Build"), ("codex", "Codex"),
                            ("claude", "Claude Code"), ("claude-code", "Claude Code")] {
            let waiting = try #require(route([["effective_app": app, "owner": owner, "state": "idle"]]))
            #expect(waiting.agent == name && waiting.idle)
        }
        for app in ["cursor", "cursor-agent", "agent", "grokbot", "shell"] {
            #expect(route([["app": app, "owner": owner, "state": "idle"]]) == nil)
        }
        #expect(route([["app": "grok", "state": "idle"]]) == nil)
        #expect(route([["app": "grok", "owner": owner, "state": "working"]])?.idle == false)
    }

    @Test func draftsTemplatesAndRepliesStayWithTheSelectedWork() async throws {
        let model = ShelfSession(store: fixture.makeStore())
        let composer = model.composer
        model.showHistory(.text("最初の素材"))
        let rule = HandoffTemplate(name: "表紙", text: "文字は左上")
        try composer.updateTemplates([rule])
        let a = RexDestination(session: "s", block: "a", process: 4, agent: "Codex", title: "仕事", state: "idle")
        let b = RexDestination(session: "s", block: "b", process: 5, agent: "Codex", title: "仕事", state: "idle")
        model.handoff(model.targets)
        composer.switchTo(a)
        composer.draft.text = "初稿"
        composer.draft.templates = [rule.id]
        composer.toggle(ShelfItem(clipboard: .text("追加の素材")))
        composer.switchTo(b)
        #expect(composer.draft.items.count == 1 && composer.draft.templates.isEmpty && composer.draft.text.isEmpty)
        composer.draft.text = "別の仕事"
        composer.switchTo(a)
        #expect(composer.draft.text == "初稿" && composer.draft.items.count == 2)
        #expect(try fixture.repository.list().isEmpty)
        let prepared = await composer.prepare()
        let id = try #require(prepared)
        let repo = fixture.repository
        #expect(try repo.request(id).first?.text == "初稿\n\n【表紙】\n文字は左上")
        #expect(composer.reference?.contains(id.uuidString) == true)
        #expect(composer.reference?.contains("初稿") == false)
        let reply = CCHandoff(.reply, id: id, label: "1").note
        let one = try repo.addText("案 A", source: "codex", note: reply)
        _ = try repo.addText("案 B", source: "codex", note: reply)
        model.store.refresh()
        model.selectTab(.shelf)
        #expect(model.visible.count == 1 && model.group.count == 5)
        model.activeVariant = one.id
        model.handoff(model.targets)
        #expect(composer.draft.items.compactMap(\.text) == ["案 A"])
        #expect(composer.draft.text.isEmpty)
        #expect(HandoffComposer(repository: repo).templates == [rule])
        model.dismissDetail()
        model.selectAll()
        model.remove()
        #expect(model.pendingRemoval == nil)
        #expect(model.removed == [id])
        #expect(try repo.list().isEmpty)
        model.undoRemoval()
        #expect(try repo.list().count == 5)
    }

    @Test func pastingIntoAnOpenDraftDoesNotPublishClipboardContents() throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let model = ShelfSession(store: fixture.makeStore(), clipboard: { board })
        model.showHistory(.text("One"))
        model.handoff(model.targets)
        board.setString("Two", forType: .string)
        model.paste()
        #expect(model.composer.draft.items.compactMap(\.text) == ["One", "Two"])
        #expect(try fixture.repository.list().isEmpty)
        model.dismissDetail()
        #expect(model.composer.hasUnsavedDrafts)
        model.handoff([])
        model.dismissDetail()
        #expect(model.composer.hasUnsavedDrafts)
        model.requestClearHistory()
        model.cancelRemoval()
        #expect(model.composer.hasUnsavedDrafts)
        model.handoff(model.targets)
        #expect(model.composer.draft.items.compactMap(\.text) == ["One", "Two"])
        model.dismissDetail()
        model.requestClearHistory()
        model.confirmRemoval()
        #expect(!model.composer.hasUnsavedDrafts)
        #expect(model.history.items.isEmpty && model.composer.draft.items.isEmpty)
    }

    @Test func colorFilteringAndFormatting() throws {
        let value = try #require(ClipColor(hex: "#6586a9"))
        #expect(value.string(.rgb) == "rgb(101, 134, 169)")
        #expect(ClipColor(hex: "#f00")?.string(.hsl) == "hsl(0, 100%, 50%)")
        #expect(ClipColor(hex: "#FFF")?.string(.hex) == "#FFFFFF")
        #expect(ClipColor(hex: "bad") == nil)
        let items = ["#6586A9", "メモ"].map { ShelfItem(clipboard: .text($0)) }
        #expect(ShelfSearch(kind: .colors).results(in: items) == [items[0]])
        #expect(ShelfSearch(kind: .text).results(in: items) == [items[1]])
    }

    @Test func imageEditingResizesAndRendersActualAnnotations() throws {
        let original = try sampleImage()
        let drawing = InkStroke(tool: .rectangle, color: ClipColor(255, 0, 0),
                                points: [CGPoint(x: 0.2, y: 0.2), CGPoint(x: 0.8, y: 0.5)])
        let source = try ClipImage.load(original)
        let data = try ClipImage.render(source, format: .png, percent: 100, strokes: [drawing])
        let result = try #require(NSBitmapImageRep(data: data))
        if let path = ProcessInfo.processInfo.environment["CC_TEST_RENDER"] {
            try data.write(to: URL(fileURLWithPath: path).appendingPathComponent("rendered.png"))
        }
        let changed = try #require(result.colorAt(x: 128, y: 72))
        #expect(changed.redComponent > 0.9 && changed.greenComponent < 0.1)
        let mirror = try #require(result.colorAt(x: 128, y: 288))
        #expect(mirror.greenComponent > 0.9)
        #expect(try ClipImage.load(original).width == 640)
        #expect(ClipImage.Format.supported.contains(.png))
        for format in ClipImage.Format.supported {
            let scaled = try ClipImage.render(source, format: format, percent: 50, strokes: [])
            let image = try ClipImage.load(ShelfItem(clipboard: .picture(scaled, format.rawValue)))
            #expect(image.width == 320 && image.height == 180)
        }
    }

    @Test func markupUsesOriginalCoordinatesAcrossMovingCroppingAndExport() throws {
        let original = try sampleImage()
        let image = try ClipImage.load(original)
        let red = ClipColor(255, 0, 0)
        let rectangle = InkStroke(tool: .rectangle, color: red,
                                  points: [CGPoint(x: 0.2, y: 0.2), CGPoint(x: 0.8, y: 0.5)])
        let area = CGRect(x: 64, y: 36, width: 448, height: 240)
        let starting = ImageMarkup(strokes: [rectangle], crop: area)
        let moved = starting.moved(0, by: CGSize(width: 0.1, height: 0.1))
        let result = try #require(NSBitmapImageRep(data: try moved.rendered(image)))
        #expect(result.pixelsWide == 448 && result.pixelsHigh == 240)
        let mark = try #require(result.colorAt(x: 128, y: 72))
        #expect(mark.redComponent > 0.95 && mark.greenComponent < 0.05)
        #expect(try #require(result.colorAt(x: 64, y: 36)).greenComponent > 0.95)
        #expect(starting.strokes == [rectangle])
        #expect(try ClipImage.load(original).width == 640)
        var example = ImageMarkup()
        for (index, tool) in InkStroke.Tool.allCases.enumerated() {
            let x = 0.08 + 0.21 * CGFloat(index % 4)
            let y: CGFloat = index < 4 ? 0.10 : 0.73
            let strokes = InkStroke(tool: tool, color: red,
                                    points: [CGPoint(x: x, y: y), CGPoint(x: x + 0.15, y: y + 0.14)],
                                    weight: .medium, text: "注釈")
            example.strokes.append(strokes)
        }
        let data = try example.rendered(image)
        let rep = try #require(NSBitmapImageRep(data: data))
        #expect(try #require(rep.colorAt(x: 72, y: 43)).greenComponent < 0.2)
        let marker = try #require(rep.colorAt(x: 502, y: 288))
        #expect(marker.greenComponent > 0.4 && marker.greenComponent < 0.9)
        if let path = ProcessInfo.processInfo.environment["CC_TEST_RENDER"] {
            try data.write(to: URL(fileURLWithPath: path).appendingPathComponent("tools.png"))
        }
    }

    @Test func recognizedImageTextIsSearchableOnlyInLocalHistory() async throws {
        let model = ShelfSession(store: fixture.makeStore())
        let item = try sampleImage()
        let string = await ClipImage.text(in: item)
        #expect(string.localizedCaseInsensitiveContains("Lake"))
        model.showHistory(try #require(item.clipboardPayload))
        model.history.index(string, for: try #require(model.focused?.id))
        model.search.query = "lake"
        #expect(model.visible.count == 1)
        #expect(try fixture.repository.list().isEmpty)
    }

    @Test func shelfMovesFromFooterWhitespaceWhileWholeRowDragsMaterials() async throws {
        _ = NSApplication.shared
        let suite = "cc.drag.test.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let item = try fixture.repository.addText("ABC")
        let model = ShelfSession(store: ShelfStore(repository: fixture.repository, defaults: defaults))
        let settings = SettingsView(model: model,
            shortcutController: ShortcutController(preferences: ShortcutPreferences(defaults: defaults),
                                                   onAddFinderSelection: {}, onToggleShelf: {}),
            agentTools: AgentToolsStatusController(defaults: defaults, installer: { false }, checker: { .unknown }),
            updates: AppUpdateController())
        let frame = NSRect(origin: NSPoint(x: 50, y: 50), size: model.workspaceSize)
        let window = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                             backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let container = ShelfDropView(model: model, frame: NSRect(origin: .zero, size: frame.size))
        let host = NSHostingView(rootView: ContentView(model: model, settings: settings))
        host.sizingOptions = []
        host.frame = container.bounds
        container.addSubview(host)
        window.contentView = container
        container.layoutSubtreeIfNeeded()

        let gap = NSPoint(x: 205, y: frame.height - ShelfLayout.headerHeight - 25)
        let source = try #require(container.hitTest(gap) as? ShelfItemsDragSourceView)
        #expect(container.hitTest(NSPoint(x: 60, y: gap.y)) === source)
        #expect(container.hitTest(NSPoint(x: 310, y: gap.y)) === source)
        var point = NSPoint(x: 172, y: 23)
        let footer = try #require(container.hitTest(point) as? WindowMoveBackground.MoveView)
        #expect(container.hitTest(NSPoint(x: 172, y: 136)) is WindowMoveBackground.MoveView)
        #expect(container.hitTest(NSPoint(x: 54, y: 23)) is WindowMoveBackground.MoveView)
        #expect(container.hitTest(NSPoint(x: 172, y: 23)) is WindowMoveBackground.MoveView)
        #expect(!(container.hitTest(NSPoint(x: 300, y: 23)) is WindowMoveBackground.MoveView))

        func event(_ type: NSEvent.EventType, dx: CGFloat = 0) throws -> NSEvent {
            try #require(NSEvent.mouseEvent(with: type, location: NSPoint(x: point.x + dx, y: point.y),
                modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
                eventNumber: 1, clickCount: 1, pressure: 1))
        }
        let start = window.frame.origin
        footer.mouseDown(with: try event(.leftMouseDown))
        let middle = try event(.leftMouseDragged, dx: 10)
        // Preserve the queued input's screen coordinates before the first move.
        let queued = try #require(try event(.leftMouseDragged, dx: 20).cgEvent)
        let last = try #require(NSEvent(cgEvent: queued))
        footer.mouseDragged(with: middle)
        #expect(window.frame.minX == start.x + 10)
        #expect(last.cgEvent?.unflippedLocation.x == start.x + point.x + 20)
        footer.mouseDragged(with: last)
        footer.mouseUp(with: try event(.leftMouseUp))
        #expect(window.frame.origin == NSPoint(x: start.x + 20, y: start.y))
        #expect(model.selected.isEmpty)

        point = gap
        source.mouseDown(with: try event(.leftMouseDown))
        source.mouseDragged(with: try event(.leftMouseDragged, dx: 1))
        source.mouseUp(with: try event(.leftMouseUp))
        #expect(model.selected == [item.id])
        #expect(window.frame.minX == start.x + 20)

        // NSView.hitTest only runs after WindowServer has chosen a window.
        guard ProcessInfo.processInfo.environment["CC_TEST_RENDER"] != nil else { return }
        window.backgroundColor = .clear
        window.isOpaque = false
        window.level = .popUpMenu
        window.center()
        window.orderFrontRegardless()
        try await Task.sleep(for: .milliseconds(210))
        func receivesClick(_ point: NSPoint) -> Bool {
            NSWindow.windowNumber(at: window.convertPoint(toScreen: point),
                                  belowWindowWithWindowNumber: 0) == window.windowNumber
        }
        #expect(receivesClick(NSPoint(x: 172, y: 23)))
        #expect(receivesClick(NSPoint(x: 172, y: 136)))
        #expect(receivesClick(NSPoint(x: 500, y: 136)))
        #expect(!receivesClick(NSPoint(x: 1, y: 1)))
        #expect(!receivesClick(NSPoint(x: model.layout.listSize.width + ShelfLayout.gap / 2, y: 136)))

        model.detailOnLeft = true
        container.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(210))
        let shift = frame.width - model.layout.listSize.width
        #expect(container.hitTest(NSPoint(x: gap.x + shift, y: gap.y)) is ShelfItemsDragSourceView)
        #expect(container.hitTest(NSPoint(x: 172 + shift, y: 23)) is WindowMoveBackground.MoveView)
        #expect(receivesClick(NSPoint(x: 172 + shift, y: 23)))
        #expect(receivesClick(NSPoint(x: 172, y: 136)))
        #expect(!receivesClick(NSPoint(x: shift - ShelfLayout.gap / 2, y: 136)))
    }

    @Test func escapeFromMenuSettingsNeverRevealsTheShelf() throws {
        let model = ShelfSession(store: fixture.makeStore())
        var closed = false
        model.close = { closed = true; model.leave() }
        defer { model.close = {} }
        model.showSettings(.home, fromMenuBar: true)
        #expect(try press(kVK_DownArrow, in: model))
        #expect(model.settingsPage == .clipboard && model.settingsFromMenuBar)
        #expect(try press(kVK_Escape, in: model))
        #expect(model.settingsPage == .home && !closed)
        #expect(try press(kVK_Escape, in: model))
        #expect(closed && !model.showsSettings && !model.settingsFromMenuBar)
        closed = false
        model.showSettings()
        #expect(try press(kVK_Escape, in: model))
        #expect(!closed && !model.showsSettings)
    }

    @Test func settingsPanelRoutesKeysAtTheRightScreenEdge() async throws {
        guard ProcessInfo.processInfo.environment["CC_TEST_RENDER"] != nil else { return }
        _ = NSApplication.shared
        let suite = "cc.settings.test.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = ShelfSession(store: ShelfStore(repository: fixture.repository, defaults: defaults))
        let controller = MenuBarShelfController(
            model: model,
            shortcuts: ShortcutController(preferences: ShortcutPreferences(defaults: defaults),
                                          onAddFinderSelection: {}, onToggleShelf: {}),
            agentTools: AgentToolsStatusController(defaults: defaults, installer: { false }, checker: { .unknown }),
            updates: AppUpdateController())
        let screen = try #require(NSScreen.main)
        let corner = CGPoint(x: screen.visibleFrame.maxX - 20, y: screen.visibleFrame.maxY - 20)
        defer { controller.hideShelf() }
        controller.showShelf(relativeTo: NSStatusBarButton(frame: .zero), clickLocation: corner, clickScreen: screen)
        try await Task.sleep(for: .milliseconds(150))
        let panel = try #require(NSApp.windows.first { $0.delegate === controller })
        let homeFrame = panel.frame
        func key(_ code: Int, _ chars: String, _ flags: NSEvent.ModifierFlags = []) async throws {
            try #require(panel.isKeyWindow)
            let event = try #require(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: panel.windowNumber, context: nil, characters: chars, charactersIgnoringModifiers: chars,
                isARepeat: false, keyCode: UInt16(code)))
            NSApp.sendEvent(event)
            try await Task.sleep(for: .milliseconds(100))
        }
        try await key(kVK_ANSI_Comma, ",", .command)
        try #require(model.settingsPage == .home && panel.frame == homeFrame)
        try await key(kVK_DownArrow, "\u{f701}")
        try #require(model.settingsPage == .clipboard)
        #expect(model.detailOnLeft && panel.frame.minX + controller.listOffset == homeFrame.minX)
        try await key(kVK_DownArrow, "\u{f701}")
        #expect(model.settingsPage == .shortcuts)
        try await key(kVK_Escape, "\u{1b}")
        #expect(model.settingsPage == .home && panel.frame == homeFrame)
        try await key(kVK_Escape, "\u{1b}")
        #expect(!model.showsSettings && controller.isShelfVisible)

        controller.hideShelf()
        model.close = { [weak controller] in controller?.hideShelf() }
        let icon = NSRect(x: screen.visibleFrame.midX - 16, y: screen.visibleFrame.maxY, width: 32, height: 24)
        let button = NSStatusBarButton(frame: icon)
        controller.toggleSettings(relativeTo: button, below: icon, on: screen)
        try await Task.sleep(for: .milliseconds(150))
        #expect(model.settingsPage == .home && model.settingsFromMenuBar)
        #expect(panel.frame.midX == icon.midX && panel.frame.maxY == icon.minY - 4)
        #expect(panel.frame.size == CGSize(width: 342, height: 400))
        controller.toggleSettings(relativeTo: button, below: icon, on: screen)
        #expect(!controller.isShelfVisible && !model.showsSettings)
        controller.toggleSettings(relativeTo: button, below: icon, on: screen)
        controller.toggleShelf(relativeTo: button, clickLocation: corner, clickScreen: screen, nearPointer: true)
        #expect(controller.isShelfVisible && !model.showsSettings)
        #expect(panel.frame.maxX < corner.x)
    }

    @Test func nativePreviewLayout() async throws {
        _ = NSApplication.shared
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let suite = "cc.view.test.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = ShelfSession(store: ShelfStore(repository: fixture.repository, defaults: defaults), clipboard: { board })
        let picture = try sampleImage()
        model.showHistory(.text("よろしくお願いします。"))
        model.showHistory(.text("見出しを左上に揃えてください。"))
        model.showHistory(.text("#6586A9"))
        model.showHistory(.link(try #require(URL(string: "https://cc.shigoto.dev/"))))
        model.showHistory(.text("お送りする表紙は2案です。\n\n1. 朝の湖を大きく見せる写真案\n2. タイトルを主役にした文字案\n\n読みやすさと、初めて見る人への伝わり方を比べてください。"))
        model.showHistory(try #require(picture.clipboardPayload), title: "湖畔の朝.png")
        model.history.index("Lake Sai", for: try #require(model.preview?.id))
        #expect(model.workspaceSize == CGSize(width: 698, height: 400))
        model.expanded = true
        #expect(model.workspaceSize == CGSize(width: 862, height: 880))
        model.expanded = false
        guard let path = ProcessInfo.processInfo.environment["CC_TEST_RENDER"] else { return }
        let shortcuts = ShortcutController(preferences: ShortcutPreferences(defaults: defaults),
                                           onAddFinderSelection: {}, onToggleShelf: {})
        actor PreviewTools {
            typealias Status = AgentToolsReport.Status
            private var grok = Status.notInstalled
            private var otherSkills = Status.upToDate
            func simulate(grok: Status, otherSkills: Status = .upToDate) {
                self.grok = grok
                self.otherSkills = otherSkills
            }
            func check() -> AgentToolsReport {
                let status: Status = grok == otherSkills ? grok : .outdated
                return AgentToolsReport(status: status, cli: status == .notInstalled ? .notInstalled : .upToDate,
                                        codex: otherSkills, claude: otherSkills, antigravity: otherSkills,
                                        grok: grok, legacyCLI: .absent)
            }
        }
        let preview = PreviewTools()
        let tools = AgentToolsStatusController(defaults: defaults, installer: {
            await preview.simulate(grok: .upToDate)
            return true
        }, checker: { await preview.check() })
        let updates = AppUpdateController()
        let settings = SettingsView(model: model, shortcutController: shortcuts, agentTools: tools, updates: updates)
        let host = NSHostingView(rootView: ContentView(model: model, settings: settings).defaultAppStorage(defaults))
        host.sizingOptions = []
        let window = NSPanel(contentRect: NSRect(origin: .zero, size: model.workspaceSize),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .aqua)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.close() }

        func render(_ name: String) async throws {
            window.setContentSize(model.workspaceSize)
            try await Task.sleep(for: .milliseconds(210))
            host.layoutSubtreeIfNeeded()
            let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            let data = try #require(bitmap.representation(using: .png, properties: [:]))
            try data.write(to: URL(fileURLWithPath: path).appendingPathComponent(name + ".png"))
        }
        func click(_ x: CGFloat, _ yFromTop: CGFloat) async throws {
            let point = NSPoint(x: x, y: host.bounds.height - yFromTop)
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                let event = try #require(NSEvent.mouseEvent(
                    with: type, location: point, modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                    eventNumber: 1, clickCount: 1, pressure: 1))
                window.sendEvent(event)
            }
            try await Task.sleep(for: .milliseconds(100))
            window.setContentSize(model.workspaceSize)
            host.layoutSubtreeIfNeeded()
        }
        try await render("image")
        model.expanded = true
        try await render("image-expanded")
        model.showSettings()
        #expect(model.workspaceSize == CGSize(width: 342, height: 400))
        model.showSettings(.shortcuts)
        #expect(model.workspaceSize == CGSize(width: 698, height: 400))
        model.dismissSettings()
        model.expanded = false
        for page in SettingsPage.allCases {
            model.showSettings(page)
            try await render("settings-\(page)")
        }
        model.backInSettings()
        window.setContentSize(model.workspaceSize)
        window.center()
        window.orderFrontRegardless()
        try await render("settings-returned")
        var closed = false
        model.close = { closed = true }
        try await click(313, 30)
        try #require(closed && !model.expanded)
        model.showSettings(.about)
        var cancelled = false
        updates.showUserInitiatedUpdateCheck { cancelled = true }
        try await render("settings-checking")
        try await click(644, 362)
        try #require(cancelled)
        var deferred = false
        updates.showReady(toInstallAndRelaunch: { deferred = $0 == .dismiss })
        try await render("settings-update")
        try await click(559, 362)
        try #require(deferred)
        updates.dismissUpdateInstallation()
        try await click(668, 30)
        try #require(model.settingsPage == .home)
        try await click(302, 75)
        #expect(model.store.staysOpen)
        try await click(302, 75)
        #expect(!model.store.staysOpen)
        try await click(100, 209)
        try #require(model.settingsPage == .clipboard)
        try await click(110, 289)
        try #require(model.settingsPage == .agents)
        try await render("agents-missing")
        try #require(model.agentDetailsExpanded && tools.report?.grok == .notInstalled)
        try await click(636, 174)
        try await render("agents-installed")
        try #require(tools.report?.isConfigured == true && !model.agentDetailsExpanded)
        tools.refresh()
        try await render("agents-ready")
        try await click(600, 80)
        try await render("agents-open")
        try #require(model.agentDetailsExpanded)
        await preview.simulate(grok: .outdated)
        try await click(630, 30)
        try #require(tools.report?.grok == .outdated)
        try await click(600, 80)
        try #require(!model.agentDetailsExpanded)
        await preview.simulate(grok: .upToDate)
        tools.refresh()
        try await render("agents-current")
        await preview.simulate(grok: .outdated)
        tools.refresh()
        window.appearance = NSAppearance(named: .darkAqua)
        try await render("agents-update-dark")
        try #require(model.agentDetailsExpanded && tools.report?.needsUpdate == true)
        window.appearance = NSAppearance(named: .aqua)
        await preview.simulate(grok: .notInstalled, otherSkills: .outdated)
        tools.refresh()
        try await render("agents-upgrade")
        try #require(tools.canSetUp && tools.report?.singleChange == nil)
        try await click(646, 80)
        try #require(tools.report?.isConfigured == true && !model.agentDetailsExpanded)
        await preview.simulate(grok: .notInstalled, otherSkills: .notInstalled)
        tools.refresh()
        try await render("agents-fresh")
        try #require(model.agentDetailsExpanded && tools.setupTitle == "Set Up")
        try await click(646, 80)
        try #require(tools.report?.isConfigured == true && !model.agentDetailsExpanded)
        try await click(668, 30)
        try #require(model.settingsPage == .home)
        try await click(29, 26)
        try #require(!model.showsSettings)
        try await click(313, 26)
        try #require(model.expanded)
        try await click(model.layout.listSize.width - 29, 26)
        try #require(!model.expanded)
        try await click(423, 371)
        try #require(model.editingImage)
        try await render("editor")
        model.showSettings()
        try await render("settings-over-editor")
        closed = false
        try await click(313, 30)
        #expect(!closed)
        try #require(!model.showsSettings)
        #expect(model.editingImage && model.workspaceSize == CGSize(width: 800, height: 560))
        window.orderOut(nil)
        model.detail = .convert
        try await render("convert")
        model.detail = .preview
        model.click(model.visible[3])
        try await render("color")
        model.click(model.visible[1], flags: .command)
        try await render("selection")
        model.beginItemDrag(model.selection)
        try await render("drag-targets")
        model.detailOnLeft = true
        try await render("drag-left")
        model.detailOnLeft = false
        model.endItemDrag()
        let stack = try #require(ShelfItemsDragSourceView.dragPreview(for: [picture] + model.selection))
        let tiff = try #require(stack.tiffRepresentation)
        let bitmap = try #require(NSBitmapImageRep(data: tiff))
        let badge = try #require(bitmap.representation(using: .png, properties: [:]))
        try badge.write(to: URL(fileURLWithPath: path).appendingPathComponent("drag-stack.png"))
        try model.composer.updateTemplates([HandoffTemplate(name: "表紙用", text: "見出しを左上に")])
        model.handoff(model.selection)
        if ProcessInfo.processInfo.environment["CC_TEST_REX"] == "1" {
            await model.composer.discover()
            print("Rex candidates", model.composer.routes.count, "unique", Set(model.composer.routes.map(\.id)).count)
            if let block = ProcessInfo.processInfo.environment["CC_TEST_GROK_BLOCK"] {
                let target = try #require(model.composer.routes.first { $0.block == block })
                #expect(target.agent == "Grok Build" && target.process > 0)
                print("Grok Build pane found", target.state)
            }
        }
        model.composer.draft.templates = model.composer.templates.map(\.id)
        model.composer.draft.text = "表紙案を2つ作って"
        try await render("compose")
        await model.saveRequest()?.value
        try await render("ready")
        let tag = CCHandoff(.reply, id: try #require(model.composer.draft.ready))
        _ = try fixture.repository.addText("朝の湖畔", source: "codex", note: tag.note)
        _ = try fixture.repository.addText("静かな湖畔に、朝が来た。", source: "codex", note: tag.note)
        model.store.refresh()
        model.selectTab(.shelf)
        model.click(try #require(model.visible.first))
        try await render("compare")
        model.search.query = "表紙案を2つ作って"
        try #require(model.preview?.handoff?.role == .request)
        try await render("instruction")
        model.endSearch()
        model.remove()
        try await render("remove-request")
        model.undoRemoval()
        let note = try fixture.repository.addText("会議メモ")
        model.store.refresh()
        model.click(try #require(model.visible.first { $0.id == note.id }))
        try await render("remove-item")
        model.remove()
        try await render("undo-removal")
        model.commitRemoval()
        model.selectTab(.history)
        window.appearance = NSAppearance(named: .darkAqua)
        try await render("darkSmall")
        model.showSettings()
        try await render("settings-home-dark")
        model.showSettings(.clipboard)
        model.detailOnLeft = true
        try await render("settings-dark")
        model.detailOnLeft = false
        model.dismissSettings()
        model.click(model.visible[0])
        model.detail = .edit
        try await render("editor-dark")
        model.dismissDetail()
        model.handoff(model.targets)
        model.composer.toggle(ShelfItem(clipboard: try #require(picture.clipboardPayload)))
        try await render("compose-dark")
        let prepared = await model.composer.prepare()
        #expect(prepared != nil)
        model.store.refresh()
        model.selectTab(.shelf)
        model.store.showsIcons = true
        try await render("request-grid")
        model.store.showsIcons = false
        model.selectTab(.history)
        model.expanded = true
        try await render("dark")
        model.expanded = false
        model.handoff([])
        model.composer.draft.text = "残したい下書き"
        model.dismissDetail()
        model.requestClearHistory()
        try await render("clear-history")
        model.cancelRemoval()
        model.selectTab(.pins)
        try await render("empty")

        func component(_ view: some View, name: String, size: CGSize) async throws {
            let host = NSHostingView(rootView: view.background(Color(nsColor: .windowBackgroundColor)))
            window.contentView = host
            host.sizingOptions = []
            window.setContentSize(size)
            try await Task.sleep(for: .milliseconds(100))
            host.layoutSubtreeIfNeeded()
            let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            let data = try #require(bitmap.representation(using: .png, properties: [:]))
            try data.write(to: URL(fileURLWithPath: path).appendingPathComponent(name + ".png"))
        }
        try await component(ShelfOptions(model: model), name: "options", size: CGSize(width: 292, height: 364))
        try await component(VStack(spacing: 6) {
            MarkupTools(tool: .constant(.draw(.pen)), color: .constant(InkPalette.colors[0]),
                        weight: .constant(.medium), sample: {})
            InkPalette(color: .constant(InkPalette.colors[0]), dismiss: {}, sample: {})
                .background(.black, in: RoundedRectangle(cornerRadius: 20))
        }.padding(12), name: "palette", size: CGSize(width: 368, height: 212))
    }

    private func sampleImage() throws -> ShelfItem {
        let rep = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 640, pixelsHigh: 360,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0))
        let context = try #require(NSGraphicsContext(bitmapImageRep: rep))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        NSColor.white.setFill()
        NSRect(x: 0, y: 0, width: 640, height: 360).fill()
        let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 64, weight: .bold),
                                                         .foregroundColor: NSColor.black]
        ("Lake Sai" as NSString).draw(at: NSPoint(x: 103, y: 130), withAttributes: attributes)
        NSGraphicsContext.restoreGraphicsState()
        let bitmap = try #require(rep.cgImage)
        let data = try ClipImage.render(bitmap, format: .png, percent: 100, strokes: [])
        return ShelfItem(clipboard: .picture(data, "png"))
    }
}
