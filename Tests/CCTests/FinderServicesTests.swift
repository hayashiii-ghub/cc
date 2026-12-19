import AppKit
import CCCore
import Testing
@testable import CC

@MainActor
struct FinderServicesTests {
    @Test func finderOpensOnlyRegisteredShelfItemsWithoutImportingThem() async throws {
        let fixture = ShelfStoreTestFixture()
        let shelf = fixture.repository
        let box = CCBox(root: fixture.rootURL.appendingPathComponent("unused"))
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let services = FinderServices(folder: BoxController(box: box), clipboard: { board })
        var opened: [URL] = []
        let opener = ShelfItemOpener { opened.append($0) }
        let note = try shelf.addText(" Stored note.\n")
        let link = try shelf.addLink(#require(URL(string: "https://example.com/path")))
        let source = fixture.rootURL.appendingPathComponent("source.md")
        try Data("saved".utf8).write(to: source)
        let file = try shelf.addFile(source)
        let saved = try #require(try shelf.contentURL(for: file))
        try await services.openShelfItem(note.id, in: shelf, with: opener)
        #expect(board.string(forType: .string) == note.text)
        let token = board.changeCount
        try await services.openShelfItem(file.id, in: shelf, with: opener)
        try await services.openShelfItem(link.id, in: shelf, with: opener)
        let nested = try shelf.addLink(#require(URL(string: "cc://item/\(note.id.uuidString)")))
        for id in [nested.id, UUID()] {
            await #expect(throws: CCRepositoryError.self) {
                try await services.openShelfItem(id, in: shelf, with: opener)
            }
        }
        #expect(opened == [saved, URL(string: "https://example.com/path")!])
        #expect(board.changeCount == token)
        #expect(!FileManager.default.fileExists(atPath: box.root.path))
    }

    private func withFixture(_ body: (CCBox, FinderServices, NSPasteboard) throws -> Void) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let board = NSPasteboard.withUniqueName()
        defer {
            board.releaseGlobally()
            try? FileManager.default.removeItem(at: root)
        }
        let box = CCBox(root: root.appendingPathComponent("cc"))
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

    @Test func holdOnlyCopiesTextInTheConfiguredSnippetsFolder() throws {
        try withFixture { box, services, clipboard in
            let text = "  First line\n返信の定型文\n"
            let item = try box.addText(text, title: "Reply", to: .snippets)
            let file = URL(fileURLWithPath: item.path)
            #expect(try services.copySnippetIfSelected([file]))
            #expect(clipboard.string(forType: .string) == text)
            let revision = "Updated\r\n"
            try revision.data(using: .utf16)?.write(to: file)
            #expect(try services.copySnippetIfSelected([file]))
            #expect(clipboard.string(forType: .string) == revision)
            let token = clipboard.changeCount
            for name in ["Reply.txt", "Pinned/Reply.txt", "Snippets/Other/a.txt", "Snippets2/Reply.txt"] {
                #expect(try !services.copySnippetIfSelected([box.root.appendingPathComponent(name)]))
            }
            #expect(try !services.copySnippetIfSelected([]))
            #expect(try !services.copySnippetIfSelected([box.root.deletingLastPathComponent().appendingPathComponent("Snippets/Reply.txt")]))
            #expect(clipboard.changeCount == token)
            #expect(try box.list().isEmpty)
            #expect(try box.list(in: .snippets).map(\.id) == [item.id])
        }
    }

    @Test func invalidSelectionsNeverClearTheClipboard() throws {
        try withFixture { box, services, clipboard in
            let file = box.root.appendingPathComponent("Snippets/Test.txt")
            let other = box.root.appendingPathComponent("Snippets/Other.txt")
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
                #expect(error != nil)
                #expect(throws: CCRepositoryError.self) { try services.copySnippetIfSelected([file]) }
            }
            try Data("ok".utf8).write(to: file)
            try FileManager.default.createSymbolicLink(at: other, withDestinationURL: file)
            #expect(throws: CCRepositoryError.self) { try services.copySnippetIfSelected([other]) }
            #expect(throws: CCRepositoryError.self) { try services.copySnippetIfSelected([file, other]) }
            #expect(clipboard.changeCount == token)
            #expect(clipboard.string(forType: .string) == "keep")
        }
    }
}
