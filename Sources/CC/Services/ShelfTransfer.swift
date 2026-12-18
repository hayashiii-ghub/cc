import AppKit
import UniformTypeIdentifiers

enum ShelfTransfer {
    enum Payload: Equatable {
        case file(URL)
        case link(URL)
        case text(String)
        case picture(Data, String)
    }

    static let imageTypes: [NSPasteboard.PasteboardType] = [
        .png, .init("public.jpeg"), .init("com.compuserve.gif"), .init("public.heic"),
        .init("org.webmproject.webp"), .init("public.avif"), .tiff,
    ]
    static let types: [NSPasteboard.PasteboardType] = [.fileURL, .URL, .string, .rtf] + imageTypes
    static let sourceType = NSPasteboard.PasteboardType("org.nspasteboard.source")
    static let sourceID = "work.hayashigoto.cc"

    static func webAddress(_ value: String) -> URL? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.rangeOfCharacter(from: .whitespacesAndNewlines) == nil,
            let url = URL(string: trimmed), let scheme = url.scheme?.lowercased(),
            scheme == "https" || scheme == "http", url.host?.isEmpty == false
        else { return nil }
        return url
    }

    @MainActor
    static func read(_ board: NSPasteboard) -> [Payload] {
        (board.pasteboardItems ?? []).compactMap { read($0) }
    }

    @MainActor
    static func read(_ item: NSPasteboardItem, forHistory: Bool = false) -> Payload? {
        if let path = item.string(forType: .fileURL), let url = URL(string: path), url.isFileURL {
            return .file(url)
        }
        if let type = imageTypes.first(where: { item.types.contains($0) }),
            let data = item.data(forType: type), !data.isEmpty
        {
            if !forHistory, type == .tiff, let bitmap = NSBitmapImageRep(data: data),
                let png = bitmap.representation(using: .png, properties: [:])
            {
                return .picture(png, "png")
            }
            return .picture(data, UTType(type.rawValue)?.preferredFilenameExtension ?? "png")
        }
        let address = item.string(forType: .URL)
        if let address, let url = webAddress(address) { return .link(url) }
        let string =
            item.string(forType: .string) ?? address
            ?? item.data(forType: .rtf).flatMap {
                NSAttributedString(rtf: $0, documentAttributes: nil)?.string
            }
        guard let string, !string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        if let url = webAddress(string) { return .link(url) }
        return .text(string)
    }

    @MainActor
    static func copy(_ items: [ShelfItem], to board: NSPasteboard) -> Bool {
        guard !items.isEmpty else { return false }
        var entries: [NSPasteboardItem] = []
        let textOnly = items.allSatisfy { $0.kind == .text || $0.kind == .link }
        if items.count > 1 && textOnly {
            // Most text fields paste only the first string on a multi-item pasteboard.
            let text = items.map { $0.url?.absoluteString ?? $0.text ?? $0.title }.joined(separator: "\n")
            let entry = NSPasteboardItem()
            entry.setString(text, forType: .string)
            entries.append(entry)
        } else {
            for item in items {
                let entry = NSPasteboardItem()
                if let image = item.clipboardImage {
                    entry.setData(image.data, forType: .init(image.typeIdentifier))
                } else if let url = item.url, url.isFileURL {
                    guard FileManager.default.fileExists(atPath: url.path) else { return false }
                    entry.setString(url.absoluteString, forType: .fileURL)
                    if item.kind == .image && item.isManagedFile && items.count == 1,
                        let type = UTType(filenameExtension: url.pathExtension),
                        imageTypes.contains(.init(type.identifier)),
                        let bytes = try? Data(contentsOf: url, options: .mappedIfSafe)
                    {
                        entry.setData(bytes, forType: .init(type.identifier))
                    }
                } else if let url = item.url {
                    entry.setString(url.absoluteString, forType: .URL)
                    entry.setString(url.absoluteString, forType: .string)
                } else if let text = item.text {
                    entry.setString(text, forType: .string)
                } else {
                    return false
                }
                entries.append(entry)
            }
        }
        for entry in entries { entry.setString(sourceID, forType: sourceType) }
        board.clearContents()
        return board.writeObjects(entries)
    }
}
