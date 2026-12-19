import AppKit
import UniformTypeIdentifiers

@MainActor
enum BoxFolderIcon {
    static func installIfNeeded(at folder: URL) -> NSImage {
        let workspace = NSWorkspace.shared
        let iconFile = folder.appendingPathComponent("Icon\r", isDirectory: false)
        var entry = stat()
        // Finder stores custom folder icons in this entry. Leave even a dangling link alone.
        if lstat(iconFile.path, &entry) == -1, errno == ENOENT,
           let url = Bundle.main.url(forResource: "Folder", withExtension: "svg"),
           let artwork = NSImage(contentsOf: url),
           let image = makeImage(mark: MenuBarIcon.templateImage(), artwork: artwork) {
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
