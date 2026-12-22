import AppKit
import UniformTypeIdentifiers

enum BoxFolderIcon {
    // Concurrent setIcon calls can crash the macOS resource manager, even for different folders.
    private static let installationLock = NSLock()

    enum Role: String, CaseIterable {
        case inbox = "cc Inbox", pinned = "Pinned", snippets = "Snippets", ai = "AI"

        var symbol: String {
            switch self {
            case .inbox: "tray.fill"
            case .pinned: "pin.fill"
            case .snippets: "quote.opening"
            case .ai: "sparkles"
            }
        }
    }

    static func artwork(for role: Role?) -> NSImage? {
        var url = Bundle.main.url(forResource: "Folder", withExtension: "svg")
        #if DEBUG
        if url == nil, ProcessInfo.processInfo.environment["CC_TEST_RENDER"] != nil {
            url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Assets/cc.icon/Assets/Folder.svg")
        }
        #endif
        guard let url, let artwork = NSImage(contentsOf: url) else { return nil }
        guard let role, let symbol = NSImage(systemSymbolName: role.symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 400, weight: .semibold)) else {
            return makeImage(mark: MenuBarIcon.wordmark(), artwork: artwork)
        }
        let mark = NSImage(size: NSSize(width: 512, height: 512), flipped: false) { rect in
            let scale = rect.width / max(symbol.size.width, symbol.size.height)
            let size = NSSize(width: symbol.size.width * scale, height: symbol.size.height * scale)
            symbol.draw(in: NSRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2,
                                   width: size.width, height: size.height))
            return true
        }
        return makeImage(mark: mark, artwork: artwork)
    }

    static func installIfNeeded(at folder: URL, role: Role? = nil) -> NSImage {
        installationLock.lock()
        defer { installationLock.unlock() }
        let workspace = NSWorkspace.shared
        let iconFile = folder.appendingPathComponent("Icon\r", isDirectory: false)
        var entry = stat()
        // Finder stores custom folder icons in this entry. Leave even a dangling link alone.
        if lstat(folder.path, &entry) == 0, entry.st_mode & S_IFMT == S_IFDIR,
           lstat(iconFile.path, &entry) == -1, errno == ENOENT,
           let image = artwork(for: role) {
            workspace.setIcon(image, forFile: folder.path, options: [])
        }
        return workspace.icon(forFile: folder.path)
    }

    static func makeImage(mark: NSImage, artwork: NSImage) -> NSImage? {
        let folder = NSWorkspace.shared.icon(for: .folder)
        let size = NSSize(width: 1024, height: 1024)
        func rasterize(_ image: NSImage) -> CGImage? {
            let canvas = NSImage(size: size, flipped: false) { rect in
                image.draw(in: rect)
                return true
            }
            return canvas.cgImage(forProposedRect: nil, context: nil, hints: nil)
        }
        guard let mask = rasterize(mark), let base = rasterize(folder), let colors = rasterize(artwork) else {
            return nil
        }
        return NSImage(size: size, flipped: false) { bounds in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.interpolationQuality = .high
            // Keep Finder's silhouette and shadow while sharing the app icon's gradient.
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            context.draw(base, in: bounds)
            context.setBlendMode(.sourceAtop)
            context.draw(colors, in: bounds)
            context.endTransparencyLayer()
            let width = bounds.width * 0.54
            let face = CGRect(x: bounds.midX - width / 2, y: bounds.height * 0.42 - width / 2,
                              width: width, height: width)
            context.saveGState()
            context.clip(to: face, mask: mask)
            context.setFillColor(NSColor.white.cgColor)
            context.fill(bounds)
            context.restoreGState()
            return true
        }
    }
}
