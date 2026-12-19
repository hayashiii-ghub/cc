import AppKit
import CCCore
import Testing

@testable import CC

@MainActor
struct ShelfSessionTests {
    private let fixture = ShelfStoreTestFixture()

    @Test func directPickingAndSavingPreserveOrigin() async throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let model = ShelfSession(store: fixture.makeStore(), clipboard: { board })
        let extra = try fixture.repository.addText("extra")
        model.store.refresh()
        model.showHistory(.text("original"))
        model.startSearch()
        model.search.query = "orig"
        let origin = try #require(model.focused)
        model.handoff(model.targets)
        model.composer.draft.text = "instructions"
        model.selectTab(.shelf)
        let row = try #require(model.visible.first)
        model.click(row)
        #expect(model.detail == .compose && !model.composer.picking)
        #expect(model.composer.draft.items.map(\.id) == [origin.id, extra.id])
        model.click(row)
        #expect(model.composer.draft.items.count == 1)
        model.click(row)
        await model.saveRequest()?.value
        let id = try #require(model.composer.draft.ready)
        #expect(board.string(forType: .string) == HandoffComposer.reference(for: id))
        #expect(model.composer.draft.copied && model.store.unreadRowIDs.isEmpty)
        #expect(try fixture.repository.request(id).count == 3)
        #expect(model.saveRequest() == nil)
        model.dismissDetail()
        #expect(model.tab == .history && model.focused?.id == origin.id)
        #expect(model.search.query == "orig" && model.showsSearch)
    }

    @Test func failedSaveLeavesClipboardAndDraftAlone() async throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.setString("keep", forType: .string)
        let model = ShelfSession(store: fixture.makeStore(), clipboard: { board })
        let missing = fixture.repository.rootURL.appendingPathComponent("missing-file")
        model.handoff([ShelfItem(clipboard: .file(missing))])
        model.composer.draft.text = "retry"
        await model.saveRequest()?.value
        #expect(board.string(forType: .string) == "keep")
        #expect(model.composer.draft.ready == nil && model.composer.error != nil)
        #expect(model.composer.draft.text == "retry")
    }

    @Test func editedReplyStaysOnTheRequestAndCanBeHandedOff() throws {
        let repo = fixture.repository
        let id = try repo.createRequest(title: "request", target: "manual", instruction: "fix", inputs: [])
        let reply = try repo.addText("before", source: "codex", note: CCHandoff(.reply, id: id).note)
        let model = ShelfSession(store: fixture.makeStore())
        model.search.query = "before"
        model.edit(try #require(model.preview))
        model.finishEditing(.text("after"))
        #expect(model.focused?.id == reply.id && model.preview?.text == "after")
        #expect(model.tab == .shelf && model.search.query == "before")
        let copy = try #require(model.editedCopyID)
        model.chooseVariant(reply.id)
        #expect(model.preview?.text == "before")
        model.chooseVariant(copy)
        model.handoff(model.targets)
        #expect(model.composer.draft.items.first?.text == "after")
    }

    @Test func incomingReplyPreservesSelectionOrderAndFocus() throws {
        let repo = fixture.repository
        let id = try repo.createRequest(title: "確認", target: "手動", instruction: "確認", inputs: [.text("素材")])
        let note = try repo.addText("メモ")
        let model = ShelfSession(store: fixture.makeStore())
        model.toggle(note.id)
        model.toggle(id)
        let reply = try repo.addText("返信", source: "codex", note: CCHandoff(.reply, id: id).note)
        model.store.refresh()
        #expect(model.order == [note.id, reply.id])
        #expect(model.selected == Set(model.order))
        #expect(model.focused?.id == reply.id)
        #expect(model.targets.map(\.text) == ["メモ", "返信"])
        model.search.query = "メモ"
        #expect(model.order == [note.id])
    }

    @Test func editorDoesNotSwitchToANewReplyOrAnotherSearchResult() throws {
        let repo = fixture.repository
        let id = try repo.createRequest(title: "下書き", target: "手動", instruction: "確認", inputs: [.text("原稿")])
        _ = try repo.addText("別のメモ")
        let model = ShelfSession(store: fixture.makeStore())
        model.toggle(id)
        let original = try #require(model.preview)
        model.edit(original)
        let reply = try repo.addText("新しい返信", source: "codex", note: CCHandoff(.reply, id: id).note)
        model.store.refresh()
        #expect(model.preview == original)
        model.search.query = "別のメモ"
        #expect(model.preview == original)
        model.dismissDetail()
        #expect(model.preview?.text == "別のメモ")
        model.endSearch()
        #expect(model.preview?.id == reply.id)
    }

    @Test func filteringRepliesDoesNotCopyAPreviouslyDisplayedVariant() throws {
        let repo = fixture.repository
        let id = try repo.createRequest(title: "確認", target: "手動", instruction: "確認", inputs: [.text("素材")])
        let reply = try repo.addText("最新案", source: "codex", note: CCHandoff(.reply, id: id).note)
        let model = ShelfSession(store: fixture.makeStore())
        model.moveVariant(by: -1)
        #expect(model.preview?.text == "素材")
        model.search.query = "最新案"
        #expect(model.targets.map(\.id) == [reply.id])
    }

    @Test func matchingOnlyTheInstructionDoesNotCopyAnUnrelatedAttachment() throws {
        let repo = fixture.repository
        let id = try repo.createRequest(title: "資料", target: "手動", instruction: "要約して",
                                        inputs: [.text("長い文章")])
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let model = ShelfSession(store: fixture.makeStore(), clipboard: { board })
        #expect(model.preview?.text == "長い文章")
        model.search.query = "要約"
        #expect(model.targets.map(\.id) == [id])
        model.copy(model.targets)
        #expect(board.string(forType: .string) == "要約して")
        model.moveVariant(by: 1)
        #expect(model.preview?.text == "長い文章")
        model.moveVariant(by: -1)
        #expect(model.preview?.text == "要約して")
    }

    @Test func lateRepliesPreventPartialRequestRemoval() throws {
        let repo = fixture.repository
        let id = try repo.createRequest(title: "確認", target: "手動", instruction: "確認", inputs: [.text("原稿")])
        let snapshot = try repo.request(id)
        let store = fixture.makeStore { error in
            #expect((error as? CCRepositoryError)?.code == "conflict")
        }
        let model = ShelfSession(store: store)
        let late = try repo.addText("追加の返信", source: "codex", note: CCHandoff(.reply, id: id).note)
        model.deleteFromList()
        #expect(store.errorCount == 1 && model.selected.isEmpty && !model.showsUndo)
        #expect(model.preview?.id == late.id)
        #expect(try repo.list() == snapshot + [late])
    }

    @Test func removalIsImmediateAndUndoPreservesConcurrentChanges() throws {
        let repo = fixture.repository
        let first = try repo.addText("First")
        let second = try repo.addText("Second")
        let third = try repo.addText("Third")
        let model = ShelfSession(store: fixture.makeStore())
        model.remove([first.id, third.id])
        #expect(try repo.list() == [second])
        let incoming = try repo.addText("External", source: "codex")
        try repo.remove(second.id)
        model.undoRemoval()
        #expect(try repo.list() == [first, third, incoming])
        #expect(model.visible.map(\.id) == [incoming.id, third.id, first.id])
    }

    @Test func restartFinishesOnlyUnregisteredCopies() throws {
        let repo = fixture.repository
        let file = fixture.rootURL.appendingPathComponent("Before.txt")
        _ = try repo.list()
        try Data("123".utf8).write(to: file)
        let original = try repo.addFile(file)
        let copy = try #require(try repo.contentURL(for: original))
        let removed = try repo.removeForUndo([original.id])
        #expect(try repo.list().isEmpty)
        #expect(FileManager.default.fileExists(atPath: copy.path))
        let next = try repo.addFile(file)
        try fixture.repository.finishRemoval()
        #expect(!FileManager.default.fileExists(atPath: copy.path))
        #expect(try Data(contentsOf: file) == Data("123".utf8))
        #expect(try repo.get(next.id) == next)
        #expect(throws: (any Error).self) { try repo.undoRemoval(removed) }
    }

    @Test func restoredAssetsSurviveStaleCleanup() throws {
        let repo = fixture.repository
        _ = try repo.list()
        let file = fixture.rootURL.appendingPathComponent("Original.txt")
        try Data("Keep".utf8).write(to: file)
        let record = try repo.addFile(file)
        let receipt = try repo.removeForUndo([record.id])
        let journal = fixture.rootURL.appendingPathComponent(".pending-removal.json")
        let stale = try Data(contentsOf: journal)
        try repo.undoRemoval(receipt)
        try stale.write(to: journal)
        try repo.finishRemoval()
        #expect(try repo.get(record.id) == record)
    }

    @Test func listSizeStaysFixedAcrossRowsTabsEditsFiltersAndSettings() throws {
        let suite = "cc.layout.test.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = ShelfSession(store: ShelfStore(repository: fixture.repository, defaults: defaults))
        let list = CGSize(width: 342, height: 400)
        let both = CGSize(width: 698, height: 400)
        #expect(model.workspaceSize == list)
        model.showSettings()
        #expect(model.settingsPage == .home && model.workspaceSize == list)
        model.showSettings(.clipboard)
        #expect(model.layout.listSize == list && model.workspaceSize == both)
        model.backInSettings()
        #expect(model.settingsPage == .home && model.workspaceSize == list)
        model.dismissSettings()
        #expect(model.workspaceSize == list)
        for count in 1...18 {
            model.showHistory(.text("Item \(count)"))
            #expect(model.workspaceSize == both)
        }
        model.store.showsIcons = true
        #expect(model.showsIcons && model.layout.listSize == list && model.workspaceSize == both)
        model.edit(try #require(model.preview))
        #expect(model.workspaceSize == both)
        model.handoff(model.targets)
        #expect(model.workspaceSize == both)
        model.dismissDetail()
        model.startSearch()
        model.search.query = "missing"
        #expect(model.workspaceSize == list)
        model.showSettings(.clipboard)
        #expect(model.layout.listSize == list && model.workspaceSize == both)
        model.dismissSettings()
        #expect(model.workspaceSize == list)
        model.selectTab(.pins)
        #expect(model.workspaceSize == list)
        model.selectTab(.history)
        #expect(model.workspaceSize == both)
    }

    @Test func noClipboardReadOnDisplaySelectionOrDismissal() {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        var reads = 0
        let model = ShelfSession(
            store: fixture.makeStore(),
            clipboard: {
                reads += 1
                return board
            })
        board.setString("https://example.com/test?x=1", forType: .string)
        model.add([.text("Example")])
        model.selectAll()
        _ = model.workspaceSize
        model.leave()
        #expect(reads == 0)
        model.paste()
        #expect(reads == 1)
        #expect(model.visible.first?.kind == .link)
    }

    @Test func urlRecognitionRequiresAnEntireWebAddress() {
        #expect(ShelfTransfer.webAddress("https://example.com/日本語\n")?.host == "example.com")
        #expect(ShelfTransfer.webAddress("https://example.com/ other words") == nil)
        #expect(ShelfTransfer.webAddress("file:///tmp/demo") == nil)
        #expect(ShelfTransfer.webAddress("javascript:alert(0)") == nil)
        #expect(ShelfTransfer.webAddress("Read https://example.com") == nil)
    }

    @Test func dropPasteAndDuplicateUseTheSameModel() throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let model = ShelfSession(store: fixture.makeStore(), clipboard: { board })
        let value = "https://example.com/preview?theme=dark"
        board.setString(value, forType: .string)
        #expect(model.receive(board, isDrop: true))
        let first = try #require(model.visible.first)
        #expect(first.kind == .link)
        board.clearContents()
        board.setString(value, forType: .URL)
        model.paste()
        #expect(model.visible == [first])
        #expect(model.notice == "すでにcc: にあります")
        board.clearContents()
        #expect(board.writeObjects([ShelfItemDragWriter(item: first)]))
        #expect(!model.receive(board, isDrop: true))
        board.clearContents()
        board.setString("   ", forType: .string)
        model.paste()
        #expect(model.notice == "貼り付けられる項目がありません")
        #expect(model.visible == [first])
    }

    @Test func selectionRangeCopyDragRemoveAndUndo() throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let model = ShelfSession(store: fixture.makeStore(), clipboard: { board })
        model.add([.text("A"), .text("B"), .text("C"), .text("D")])
        let all = model.visible
        model.toggle(all[0].id)
        model.toggle(all[2].id, range: true)
        #expect(model.selection == Array(all.prefix(3)))
        model.toggle(all[1].id)
        #expect(model.dragItems(for: all[2]) == [all[0], all[2]])
        #expect(model.dragItems(for: all[1]) == [all[1]])
        model.copy()
        #expect(board.string(forType: .string) == "D\nB")
        model.remove()
        #expect(model.visible == [all[1], all[3]])
        model.undoRemoval()
        #expect(model.visible == all)
        model.selectAll()
        model.remove()
        model.commitRemoval()
        #expect(try fixture.repository.list().isEmpty)
    }

    @Test func multipleFilesAndFoldersKeepOriginals() async throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let model = ShelfSession(store: fixture.makeStore(), clipboard: { board })
        let file = fixture.rootURL.appendingPathComponent("A.txt")
        let folder = fixture.rootURL.appendingPathComponent("B", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("test".utf8).write(to: file)
        #expect(board.writeObjects([file as NSURL, folder as NSURL]))
        model.paste()
        try await waitForImports(model)
        #expect(model.visible.map(\.kind) == [.folder, .file])
        model.selectAll()
        model.copy()
        let copies = ShelfTransfer.read(board)
        #expect(copies.count == 2)
        #expect(!copies.contains(.file(file)))
        model.remove()
        model.commitRemoval()
        #expect(try Data(contentsOf: file) == Data("test".utf8))
        #expect(FileManager.default.fileExists(atPath: folder.path))
    }

    @Test func fileDataBeatsItsTextRepresentationAndRoundTrips() async throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let model = ShelfSession(store: fixture.makeStore(), clipboard: { board })
        let png = Data(
            base64Encoded:
                "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=")!
        let entry = NSPasteboardItem()
        entry.setData(png, forType: .png)
        entry.setString("fallback", forType: .string)
        #expect(board.writeObjects([entry]))
        #expect(model.receive(board, isDrop: true))
        try await waitForImports(model)
        let first = try #require(model.visible.first)
        #expect(first.kind == .image)
        model.copy([first])
        #expect(board.data(forType: .png) == png)
        let url = try #require(first.url)
        #expect(ShelfTransfer.read(board) == [.file(url)])
        model.paste()
        try await waitForImports(model)
        #expect(model.visible == [first])
    }

    private func waitForImports(_ model: ShelfSession) async throws {
        for _ in 0..<120 {
            if !model.store.isImporting { return }
            try await Task.sleep(for: .milliseconds(15))
        }
        Issue.record("Import timed out")
    }
}
