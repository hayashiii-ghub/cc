import CCCore
import Foundation
import UniformTypeIdentifiers

struct ClipboardImage: Equatable, Sendable {
    let data: Data
    let fileExtension: String
    var typeIdentifier: String { UTType(filenameExtension: fileExtension)?.identifier ?? UTType.png.identifier }
}

extension CCItemKind {
    var systemImage: String {
        switch self {
        case .file:
            "doc"
        case .folder:
            "folder"
        case .link:
            "link"
        case .text:
            "text.alignleft"
        case .image:
            "photo"
        }
    }
}

struct ShelfItem: Identifiable, Equatable, Sendable {
    var id: UUID
    var kind: CCItemKind
    var title: String
    var detail: String
    var url: URL?
    var text: String?
    var source: String
    var note: String?
    var createdAt: Date
    var isManagedFile: Bool
    var originApp: String?
    var recognizedText: String?
    var handoff: CCHandoff?
    var clipboardImage: ClipboardImage?

    init(
        id: UUID = UUID(),
        kind: CCItemKind,
        title: String,
        detail: String,
        url: URL? = nil,
        text: String? = nil,
        source: String = "human",
        note: String? = nil,
        createdAt: Date = Date(),
        isManagedFile: Bool = false,
        clipboardImage: ClipboardImage? = nil
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.detail = detail
        self.url = url
        self.text = text
        self.source = source
        self.note = note
        self.createdAt = createdAt
        self.isManagedFile = isManagedFile
        self.clipboardImage = clipboardImage
    }

    var shelfRowID: UUID { handoff?.id ?? id }
}

extension ShelfItem {
    init(record: CCRecord, url: URL?) {
        let handoff = record.handoff
        let note = handoff?.label ?? record.note
        self.init(id: record.id, kind: record.kind, title: record.title, detail: note ?? "",
                  url: record.kind == .link ? record.text.flatMap(URL.init(string:)) : url,
                  text: record.text, source: record.source, note: note,
                  createdAt: record.createdAt, isManagedFile: record.relativePath != nil)
        self.handoff = handoff
    }

    init(clipboard: ShelfTransfer.Payload) {
        switch clipboard {
        case .text(let text):
            let title = String(text.prefix(512)).firstMeaningfulLine(limit: 100)
            self.init(kind: .text, title: title.isEmpty ? "Text" : title, detail: "", text: text)
        case .link(let url):
            self.init(kind: .link, title: url.host ?? url.absoluteString, detail: "", url: url)
        case .file(let url):
            let isImage = UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true
            let kind: CCItemKind = url.hasDirectoryPath ? .folder : (isImage ? .image : .file)
            self.init(kind: kind, title: url.lastPathComponent, detail: "", url: url)
        case .picture(let data, let ext):
            let image = ClipboardImage(data: data, fileExtension: ext)
            self.init(kind: .image, title: "\(ext.uppercased()) Image", detail: "",
                      clipboardImage: image)
        }
    }

    var clipboardSize: Int {
        clipboardImage?.data.count ?? text?.utf8.count ?? url?.absoluteString.utf8.count ?? 0
    }

    var clipboardPayload: ShelfTransfer.Payload? {
        if let image = clipboardImage { return .picture(image.data, image.fileExtension) }
        if let url { return url.isFileURL ? .file(url) : .link(url) }
        return text.map(ShelfTransfer.Payload.text)
    }
}
