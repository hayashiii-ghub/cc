import AppKit
import Carbon.HIToolbox
import Testing
@testable import CC

@MainActor
struct ClipTextTests {
    private let fixture = ShelfStoreTestFixture()

    @Test func recognizesTextAndCodeWithoutInstalledEditors() {
        for name in ["draft.md", "notes.TXT", "main.swift", "app.ts", "view.tsx", "data.json", "script.py", "index.html"] {
            #expect(ClipText.supports(URL(fileURLWithPath: "/tmp/" + name)))
        }
        for name in ["archive.zip", "scan.pdf", "image.png", "notes.rtfd", "run.bin"] {
            #expect(!ClipText.supports(URL(fileURLWithPath: "/tmp/" + name)))
        }
        #expect(!ClipText.supports(URL(string: "https://example.com/file.txt")!))
        #expect(!ShelfItem(clipboard: .file(URL(fileURLWithPath: "/tmp/docs.md", isDirectory: true))).canEdit)
    }

    @Test func shelfEditsSelectedFileAsTextWithoutChangingEitherCopy() throws {
        let repo = fixture.repository
        _ = try repo.list()
        let url = fixture.rootURL.appendingPathComponent("memo.md")
        let original = Data("# 会議\n".utf8)
        try original.write(to: url)
        let file = try repo.addFile(url)
        _ = try repo.addText("Newest")
        let store = ShelfStore(repository: repo, itemOpener: ShelfItemOpener { _ in Issue.record("Opened external app") })
        let model = ShelfSession(store: store)
        let item = try #require(model.visible.last)
        #expect(model.open(item) == nil)
        #expect(model.detail == .edit && model.preview?.id == file.id)
        #expect(try ClipText.load(item) == "# 会議\n")
        model.showHistory(ClipText.edited("変更済み", from: item))
        #expect(model.tab == .history && model.preview?.text == "変更済み")
        #expect(try Data(contentsOf: url) == original)
        #expect(try Data(contentsOf: #require(item.url)) == original)
        #expect(try repo.list().count == 2)
    }

    @Test func returnOpensShelfTextWithoutCopyingOrLaunchingAnotherApp() throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        _ = try fixture.repository.addText("テキスト")
        let model = ShelfSession(store: fixture.makeStore(), clipboard: { board })
        let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
            timestamp: 0, windowNumber: 0, context: nil, characters: "\r", charactersIgnoringModifiers: "\r",
            isARepeat: false, keyCode: UInt16(kVK_Return)))
        #expect(model.handle(event))
        #expect(model.detail == .edit)
        #expect(board.string(forType: .string) == nil)
    }

    @Test func editingURLPreservesWebLinksAndAcceptsOrdinaryText() throws {
        let url = try #require(URL(string: "https://example.com/path"))
        let item = ShelfItem(clipboard: .link(url))
        #expect(try ClipText.load(item) == url.absoluteString)
        #expect(ClipText.edited(url.absoluteString, from: item) == .link(url))
        #expect(ClipText.edited("hello", from: item) == .text("hello"))
    }

    @Test func avoidsTruncationAndRejectsBinaryContent() throws {
        _ = try fixture.repository.list()
        let url = fixture.rootURL.appendingPathComponent("demo.txt")
        let item = ShelfItem(clipboard: .file(url))
        for data in [Data([65, 0, 66]), Data([0xff, 0xff]), Data(repeating: 65, count: 2 * 1024 * 1024 + 1)] {
            try data.write(to: url)
            #expect(throws: ClipText.ReadError.self) { try ClipText.load(item) }
        }
        try Data([0xef, 0xbb, 0xbf, 65]).write(to: url)
        #expect(try ClipText.load(item) == "A")
    }
}
