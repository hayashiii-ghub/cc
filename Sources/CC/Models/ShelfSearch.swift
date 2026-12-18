import CCCore
import Foundation

struct ShelfSearch: Equatable {
    enum Kind: String, CaseIterable {
        case all = "All"
        case text = "Text"
        case links = "Links"
        case images = "Images"
        case files = "Files"
        case colors = "Colors"

        func includes(_ kind: ShelfItemKind) -> Bool {
            switch self {
            case .all: true
            case .text: kind == .text
            case .links: kind == .link
            case .images: kind == .image
            case .colors: kind == .text
            case .files: kind == .file || kind == .folder
            }
        }
    }

    var query = ""
    var kind = Kind.all
    var agentsOnly = false

    func results(in items: [ShelfItem]) -> [ShelfItem] {
        let terms = query.split(whereSeparator: \.isWhitespace).map(String.init)
        return items.reversed().filter { item in
            guard kind.includes(item.kind), !agentsOnly || item.source != "human" else { return false }
            if kind == .colors && item.clipColor == nil { return false }
            if kind == .text && item.clipColor != nil { return false }
            guard !terms.isEmpty else { return true }
            let link = item.kind == .link ? item.url?.absoluteString : nil
            let fields = [
                item.title, item.displayTitle, item.detail, item.note, item.source, CCSource.displayName(for: item.source),
                item.text, item.recognizedText, item.originApp, link, link?.removingPercentEncoding
            ].compactMap { $0 }
            return terms.allSatisfy { term in
                fields.contains { $0.localizedStandardContains(term) }
            }
        }
    }
}
