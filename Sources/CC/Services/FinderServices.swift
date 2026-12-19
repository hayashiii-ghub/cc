import AppKit
import CCCore

@MainActor
final class FinderServices: NSObject {
    private let folder: BoxController
    private let clipboard: () -> NSPasteboard

    init(folder: BoxController, clipboard: @escaping () -> NSPasteboard = { .general }) {
        self.folder = folder
        self.clipboard = clipboard
    }

    private func fileURLs(_ board: NSPasteboard) -> [URL] {
        board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }

    func openShelfItem(_ id: UUID, in repository: CCRepository, with opener: ShelfItemOpener) async throws {
        // Recover only the registered item. Starting the shelf would also start clipboard history.
        let item = try await Task.detached(priority: .userInitiated) {
            let record = try repository.get(id)
            return ShelfItem(record: record, url: try repository.contentURL(for: record))
        }.value
        if item.kind == .text {
            guard ShelfTransfer.copy([item], to: clipboard()) else {
                throw CCRepositoryError(code: "copy_failed", message: "Could not copy the text to the clipboard.")
            }
        } else {
            // External cc:// links must not dispatch another app command or recurse into cc:.
            if item.kind == .link, ShelfTransfer.webAddress(item.text ?? "") == nil {
                throw CCRepositoryError(code: "unsupported_link", message: "Only HTTP and HTTPS shelf links can be opened. Use cc-box shelf copy to save this link as text.")
            }
            try await opener.open(item)
        }
    }

    @objc func copyToCC(_ board: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let urls = fileURLs(board)
        guard !urls.isEmpty, !folder.isCopying else {
            error.pointee = "Select files in Finder and wait for any copy to finish."
            return
        }
        folder.copyFiles(urls)
    }

    @objc func copyText(_ board: NSPasteboard, userData: String?, error serviceError: AutoreleasingUnsafeMutablePointer<NSString?>) {
        do {
            try copyContents(fileURLs(board))
        } catch {
            serviceError.pointee = error.localizedDescription as NSString
        }
    }

    func copySnippetIfSelected(_ urls: [URL]) throws -> Bool {
        let snippets = folder.box.root.appendingPathComponent(CCBox.Folder.snippets.rawValue, isDirectory: true)
        guard urls.contains(where: { $0.isFileURL && $0.standardizedFileURL.deletingLastPathComponent().path == snippets.path })
        else { return false }
        try copyContents(urls, snippet: true)
        return true
    }

    private func copyContents(_ urls: [URL], snippet: Bool = false) throws {
        guard urls.count == 1, let url = urls.first, ClipText.supports(url),
              let info = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .isAliasFileKey]),
              info.isRegularFile == true, info.isSymbolicLink != true, info.isAliasFile != true else {
            throw CCRepositoryError(code: "invalid_selection", message: "Select one plain text file in Finder.")
        }
        if snippet {
            // Validate the configured folder and its Snippets directory before reading the selection.
            _ = try folder.box.get(CCBox.Folder.snippets.rawValue + "/" + url.lastPathComponent)
        }
        let text: String
        do {
            text = try ClipText.load(ShelfItem(clipboard: .file(url)))
        } catch ClipText.ReadError.tooLarge {
            throw CCRepositoryError(code: "too_large", message: "Choose a text file up to 2 MB.")
        } catch {
            throw CCRepositoryError(code: "unreadable_text", message: "Could not read this file as UTF-8 or UTF-16 text.")
        }
        guard !text.isEmpty else {
            throw CCRepositoryError(code: "empty_text", message: "This file is empty.")
        }
        // The Services pasteboard holds Finder's selection. Write the text to the user's clipboard.
        guard ShelfTransfer.copy([ShelfItem(clipboard: .text(text))], to: clipboard()) else {
            throw CCRepositoryError(code: "copy_failed", message: "Could not copy the text to the clipboard.")
        }
    }
}
