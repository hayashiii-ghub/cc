import CCCore
import Foundation

struct ShelfItemAppearance {
    let title: String
    let subtitle: String
    let visibleSubtitle: String?
    let help: String

    init(item: ShelfItem) {
        title = item.displayTitle
        let typeDescription: String
        let destination: String

        switch item.kind {
        case .file, .folder, .image:
            let type = Self.fileType(for: item)
            if let image = item.clipboardImage {
                typeDescription = ByteCountFormatter.string(fromByteCount: Int64(image.data.count), countStyle: .file)
            } else if item.isManagedFile {
                typeDescription = type
            } else if let url = item.url, url.isFileURL {
                let parent = url.deletingLastPathComponent().lastPathComponent
                typeDescription = "\(type) · \(parent.isEmpty || parent == "/" ? "/" : parent)"
            } else {
                typeDescription = type
            }
            if let url = item.url, url.isFileURL {
                destination = url.path
            } else {
                destination = item.displayTitle
            }

        case .link:
            if let url = item.url, let components = URLComponents(url: url, resolvingAgainstBaseURL: false) {
                var linkPath = components.path.isEmpty ? "/" : components.path
                if let query = components.percentEncodedQuery {
                    linkPath += "?\(query)"
                }
                if let fragment = components.fragment {
                    linkPath += "#\(fragment)"
                }
                typeDescription = "リンク · \(linkPath)"
            } else {
                typeDescription = item.detail.isEmpty ? "リンク" : item.detail
            }
            destination = item.url?.absoluteString ?? item.detail

        case .text:
            if let text = item.text {
                let count = text.count
                typeDescription = "\(count)字"
            } else {
                typeDescription = "テキスト"
            }
            destination = item.displayTitle
        }
        let source = item.source == "human" ? "自分" : CCSource.displayName(for: item.source)
        let note = item.note.flatMap { raw -> String? in
            if let tag = item.handoff, tag.role == .input { return "元の素材 \(tag.label)" }
            let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if value.isEmpty || (value == "手動" && item.handoff?.role == .request) { return nil }
            return value
        }
        subtitle = "\(source) · \(note ?? typeDescription)"
        let hasFileLabel = item.kind == .folder || item.url?.pathExtension.isEmpty == false
        if item.source != "human" {
            visibleSubtitle = note == nil ? source : subtitle
        } else if let note {
            visibleSubtitle = note
        } else if item.kind == .text || item.handoff != nil || (item.isManagedFile && hasFileLabel) {
            visibleSubtitle = nil
        } else {
            visibleSubtitle = typeDescription
        }
        help = [subtitle, note == nil ? nil : typeDescription, destination].compactMap { $0 }.joined(separator: "\n")
    }

    private static func fileType(for item: ShelfItem) -> String {
        if item.kind == .folder { return "フォルダ" }
        if let pathExtension = item.url?.pathExtension, !pathExtension.isEmpty {
            return pathExtension.uppercased()
        }
        return item.kind == .image ? "画像" : "ファイル"
    }
}
