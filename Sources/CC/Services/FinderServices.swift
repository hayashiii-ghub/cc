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

    @objc func copyToCC(_ board: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        folder.copyFiles(fileURLs(board))
    }

    @objc func copyText(_ board: NSPasteboard, userData: String?, error serviceError: AutoreleasingUnsafeMutablePointer<NSString?>) {
        do {
            try copyContents(fileURLs(board))
            folder.onCopyResult(.success)
        } catch {
            folder.onCopyResult(.failure)
        }
    }

    func copySnippetIfSelected(_ urls: [URL]) throws -> Bool {
        let pinned = folder.box.root.appendingPathComponent(CCBox.Folder.pinned.rawValue, isDirectory: true)
        if urls.count == 1, let file = urls.first, file.isFileURL, ClipText.supports(file),
           file.deletingLastPathComponent().resolvingSymlinksInPath().path == pinned.resolvingSymlinksInPath().path {
            // Finder can report ~/cc/Pinned/... or the storage URL. Read the validated
            // storage item so switching the entry cannot redirect a copy in progress.
            let item = try folder.box.get(CCBox.Folder.pinned.rawValue + "/" + file.lastPathComponent)
            try copyContents([URL(fileURLWithPath: item.path)])
            return true
        }
        let snippets = folder.box.root.appendingPathComponent(CCBox.Folder.snippets.rawValue, isDirectory: true)
        guard urls.contains(where: { $0.isFileURL && $0.standardizedFileURL.deletingLastPathComponent().path == snippets.path })
        else { return false }
        try copyContents(urls, source: .snippets)
        return true
    }

    private func copyContents(_ urls: [URL], source: CCBox.Folder? = nil) throws {
        guard urls.count == 1, let url = urls.first, ClipText.supports(url),
              let info = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .isAliasFileKey]),
              info.isRegularFile == true, info.isSymbolicLink != true, info.isAliasFile != true else {
            throw CCBoxError(code: "invalid_selection", message: "Select one plain text file in Finder.")
        }
        if let source {
            _ = try folder.box.get(source.rawValue + "/" + url.lastPathComponent)
        }
        let text: String
        do {
            text = try ClipText.load(url)
        } catch ClipText.ReadError.tooLarge {
            throw CCBoxError(code: "too_large", message: "Choose a text file up to 2 MB.")
        } catch {
            throw CCBoxError(code: "unreadable_text", message: "Could not read this file as UTF-8 or UTF-16 text.")
        }
        guard !text.isEmpty else {
            throw CCBoxError(code: "empty_text", message: "This file is empty.")
        }
        // The Services pasteboard holds Finder's selection. Write the text to the user's clipboard.
        let destination = clipboard()
        destination.clearContents()
        guard destination.setString(text, forType: .string) else {
            throw CCBoxError(code: "copy_failed", message: "Could not copy the text to the clipboard.")
        }
    }
}
