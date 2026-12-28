import AppKit
import CCCore
import Testing
@testable import CC

@MainActor
struct FinderServicesTests {
    private func withFixture(_ body: (CCBox, FinderServices, NSPasteboard) throws -> Void) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let board = NSPasteboard.withUniqueName()
        defer {
            board.releaseGlobally()
            try? FileManager.default.removeItem(at: root)
        }
        let box = CCBox(root: root.appendingPathComponent("cc/.local"))
        try box.prepare()
        let services = FinderServices(folder: BoxController(box: box), clipboard: { board })
        try body(box, services, board)
    }

    @Test func serviceCopiesPlainTextAndLeavesTheSelectedFileAlone() throws {
        try withFixture { box, services, clipboard in
            #expect(services.responds(to: NSSelectorFromString("copyText:userData:error:")))
            #expect(services.responds(to: NSSelectorFromString("copyToCC:userData:error:")))
            let selection = NSPasteboard.withUniqueName()
            defer { selection.releaseGlobally() }
            let file = box.root.deletingLastPathComponent().appendingPathComponent("A note.md")
            let text = "# 日本語\n\n  Text with spaces. 🌲\n"
            let data = Data([0xef, 0xbb, 0xbf]) + Data(text.utf8)
            try data.write(to: file)
            try #require(selection.writeObjects([file as NSURL]))
            var error: NSString?
            services.copyText(selection, userData: nil, error: &error)
            #expect(error == nil)
            #expect(clipboard.string(forType: .string) == text)
            #expect(clipboard.string(forType: .fileURL) == nil)
            #expect(selection.string(forType: .fileURL) != nil)
            #expect(try Data(contentsOf: file) == data)
            #expect(try box.list().isEmpty)
        }
    }

    @Test func holdCopiesTextFromPinnedAndLeavesOtherFilesForInbox() throws {
        try withFixture { box, services, clipboard in
            let item = try box.addText("定型文", title: "Reply", to: .pinned)
            let file = URL(fileURLWithPath: item.path)
            let image = box.root.appendingPathComponent("Pinned/File.png")
            #expect(try services.copyPinnedTextIfSelected([file]))
            #expect(clipboard.string(forType: .string) == "定型文")
            let library = FinderLibrary(home: box.root.deletingLastPathComponent().deletingLastPathComponent())
            try library.prepareEntry(storage: box)
            clipboard.clearContents()
            #expect(try services.copyPinnedTextIfSelected([library.entry.appendingPathComponent("Pinned/Reply.txt")]))
            #expect(clipboard.string(forType: .string) == "定型文")
            #expect(try !services.copyPinnedTextIfSelected([image]))
            #expect(try !services.copyPinnedTextIfSelected([file, image]))
        }
    }

    @Test func holdCopiesRevisedPinnedTextOnlyFromDirectChildren() throws {
        try withFixture { box, services, clipboard in
            let text = "  First line\n返信の定型文\n"
            let item = try box.addText(text, title: "Reply", to: .pinned)
            let file = URL(fileURLWithPath: item.path)
            #expect(try services.copyPinnedTextIfSelected([file]))
            #expect(clipboard.string(forType: .string) == text)
            let revision = "Updated\r\n"
            try revision.data(using: .utf16)?.write(to: file)
            #expect(try services.copyPinnedTextIfSelected([file]))
            #expect(clipboard.string(forType: .string) == revision)
            let token = clipboard.changeCount
            for name in ["Reply.txt", "Pinned/Other/a.txt", "Pinned2/Reply.txt"] {
                #expect(try !services.copyPinnedTextIfSelected([box.root.appendingPathComponent(name)]))
            }
            #expect(try !services.copyPinnedTextIfSelected([]))
            #expect(try !services.copyPinnedTextIfSelected([box.root.deletingLastPathComponent().appendingPathComponent("Pinned/Reply.txt")]))
            #expect(clipboard.changeCount == token)
            #expect(try box.list().isEmpty)
            #expect(try box.list(in: .pinned).map(\.id) == [item.id])
        }
    }

    @Test func invalidSelectionsNeverClearTheClipboard() throws {
        try withFixture { box, services, clipboard in
            let file = box.root.appendingPathComponent("Pinned/Test.txt")
            let other = box.root.appendingPathComponent("Pinned/Other.txt")
            let selection = NSPasteboard.withUniqueName()
            defer { selection.releaseGlobally() }
            try #require(clipboard.setString("keep", forType: .string))
            let token = clipboard.changeCount
            for data in [Data(), Data([65, 0, 66]), Data([0xfe]), Data(repeating: 65, count: 2 * 1024 * 1024 + 1)] {
                try data.write(to: file)
                selection.clearContents()
                try #require(selection.writeObjects([file as NSURL]))
                var error: NSString?
                services.copyText(selection, userData: nil, error: &error)
                #expect(error == nil)
                #expect(throws: CCBoxError.self) { try services.copyPinnedTextIfSelected([file]) }
            }
            try Data("ok".utf8).write(to: file)
            try FileManager.default.createSymbolicLink(at: other, withDestinationURL: file)
            #expect(throws: CCBoxError.self) { try services.copyPinnedTextIfSelected([other]) }
            #expect(try !services.copyPinnedTextIfSelected([file, other]))
            #expect(clipboard.changeCount == token)
            #expect(clipboard.string(forType: .string) == "keep")
        }
    }
}
