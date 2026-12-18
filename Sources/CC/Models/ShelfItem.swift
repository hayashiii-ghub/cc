import CCCore
import Foundation
import UniformTypeIdentifiers

struct ClipboardImage: Equatable, Sendable {
    let data: Data
    let fileExtension: String
    var typeIdentifier: String { UTType(filenameExtension: fileExtension)?.identifier ?? UTType.png.identifier }
}

enum ShelfItemKind: Sendable {
    case file
    case folder
    case link
    case text
    case image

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

enum ShelfItemSecondaryAction: Equatable {
    case copy
    case reveal

    var systemImage: String {
        switch self {
        case .copy:
            "doc.on.clipboard"
        case .reveal:
            "magnifyingglass"
        }
    }

    var help: String {
        switch self {
        case .copy:
            "Copy"
        case .reveal:
            "Reveal"
        }
    }
}

struct ShelfItem: Identifiable, Equatable, Sendable {
    var id: UUID
    var kind: ShelfItemKind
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
        kind: ShelfItemKind,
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

    var secondaryAction: ShelfItemSecondaryAction {
        switch kind {
        case .file, .folder, .image:
            .reveal
        case .link, .text:
            .copy
        }
    }
}

extension ShelfItem {
    init(record: CCRecord, url: URL?) {
        let kind: ShelfItemKind = switch record.kind {
        case .text: .text
        case .link: .link
        case .file: .file
        case .image: .image
        case .folder: .folder
        }
        let note = record.handoff?.label ?? record.note
        self.init(id: record.id, kind: kind, title: record.title, detail: note ?? "",
                  url: kind == .link ? record.text.flatMap(URL.init(string:)) : url,
                  text: record.text, source: record.source, note: note,
                  createdAt: record.createdAt, isManagedFile: record.relativePath != nil)
        handoff = record.handoff
    }
}
