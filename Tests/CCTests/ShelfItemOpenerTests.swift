import AppKit
import CCCore
import Testing

@testable import CC

@MainActor
struct ShelfItemOpenerTests {
    private let fixture = ShelfStoreTestFixture()

    @Test func sendsFilesFoldersImagesAndLinksToTheSystemWithoutConsultingOverrides() async throws {
        let suite = "cc.open.test.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let legacy = Data(#"{"textAndCode":{"finder":{}}}"#.utf8)
        defaults.set(legacy, forKey: "cc.openDestinations")
        let urls = [
            URL(fileURLWithPath: "/tmp/note.md"), URL(fileURLWithPath: "/tmp/sample.png"),
            URL(fileURLWithPath: "/tmp/report.pdf"), URL(fileURLWithPath: "/tmp/", isDirectory: true),
            try #require(URL(string: "https://example.com"))
        ]
        var opened: [URL] = []
        let opener = ShelfItemOpener { opened.append($0) }
        let store = ShelfStore(repository: fixture.repository, defaults: defaults, itemOpener: opener)
        for url in urls {
            let item = ShelfItem(clipboard: url.isFileURL ? .file(url) : .link(url))
            try await opener.open(item)
        }
        try await opener.open(ShelfItem(clipboard: .text("No app needed")))
        #expect(opened == urls)
        #expect(defaults.data(forKey: "cc.openDestinations") == legacy)
        #expect(store.items.isEmpty)
    }

    @Test func shelfOpensItsStoredCopyAndReportsMissingCopies() async throws {
        let repo = fixture.repository
        _ = try repo.list()
        let source = fixture.rootURL.appendingPathComponent("original.md")
        try Data("Original".utf8).write(to: source)
        let record = try repo.addFile(source)
        let saved = try #require(try repo.contentURL(for: record))
        var calls: [URL] = []
        var errors: [Error] = []
        let store = ShelfStore(repository: repo, itemOpener: ShelfItemOpener { calls.append($0) },
                               errorPresenter: { errors.append($0) })
        let item = try #require(store.items.first)
        await store.open(item)?.value
        #expect(calls == [saved])
        #expect(saved != source)
        try FileManager.default.removeItem(at: saved)
        #expect(store.open(item) == nil)
        #expect(errors.count == 1)
        #expect(calls == [saved])
    }

    @Test func unsupportedFormatsAndLinksStayAvailableOutsideTheEditor() async throws {
        let repo = fixture.repository
        _ = try repo.list()
        let pdf = fixture.rootURL.appendingPathComponent("note.pdf")
        try Data("example".utf8).write(to: pdf)
        let record = try repo.addFile(pdf)
        let link = try #require(URL(string: "https://example.org/"))
        var urls: [URL] = []
        let store = ShelfStore(repository: repo, itemOpener: ShelfItemOpener { urls.append($0) })
        let model = ShelfSession(store: store)
        let item = try #require(model.preview)
        #expect(!item.canEdit)
        await model.open(item)?.value
        await model.open(ShelfItem(clipboard: .link(link)))?.value
        #expect(model.detail == .preview)
        let copy = try #require(try repo.contentURL(for: record))
        #expect(Set(urls) == [copy, link])
    }

    @Test func aFailedSystemOpenReportsAnErrorWithoutRetrying() async {
        var attempts = 0
        let store = ShelfStore(repository: fixture.repository, itemOpener: ShelfItemOpener { _ in
            attempts += 1
            throw CocoaError(.fileReadUnknown)
        }, errorPresenter: { _ in })
        await store.open(ShelfItem(clipboard: .link(URL(string: "https://example.org")!)))?.value
        #expect(store.errorCount == 1 && attempts == 1)
    }
}
