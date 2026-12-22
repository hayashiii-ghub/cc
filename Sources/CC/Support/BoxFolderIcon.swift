import AppKit
import CryptoKit
import UniformTypeIdentifiers

enum BoxFolderIcon {
    // Concurrent setIcon calls can crash the macOS resource manager, even for different folders.
    private static let installationLock = NSLock()
    private static let resourceFork = "com.apple.ResourceFork"

    enum Role: String, CaseIterable {
        case inbox = "cc Inbox", pinned = "Pinned", snippets = "Snippets", ai = "AI"

        var symbol: (name: String, scale: CGFloat) {
            switch self {
            case .inbox: ("tray", 0.389)
            case .pinned: ("pin.fill", 0.377)
            case .snippets: ("quote.opening", 0.370)
            case .ai: ("sparkles", 0.395)
            }
        }
    }

    static func installIfNeeded(at folder: URL, role: Role? = nil, alias: URL? = nil) -> NSImage {
        installationLock.lock()
        defer { installationLock.unlock() }
        let workspace = NSWorkspace.shared
        let iconFile = folder.appendingPathComponent("Icon\r", isDirectory: false)
        var entry = stat()
        guard lstat(folder.path, &entry) == 0, entry.st_mode & S_IFMT == S_IFDIR else {
            return workspace.icon(forFile: folder.path)
        }
        let updateFolder = needsUpdate(iconFile, role: role)
        // Finder doesn't inherit custom icons from an alias's target. Preserve existing alias resources.
        let updateAlias = alias.map { link in
            lstat(link.path, &entry) == 0 && entry.st_mode & S_IFMT == S_IFREG && entry.st_nlink == 1
                && getxattr(link.path, resourceFork, nil, 0, 0, XATTR_NOFOLLOW) == -1 && errno == ENOATTR
        } ?? false
        if updateFolder || updateAlias, let image = artwork(for: role) {
            if updateFolder { workspace.setIcon(image, forFile: folder.path, options: []) }
            if updateAlias, let alias { workspace.setIcon(image, forFile: alias.path, options: []) }
        }
        return workspace.icon(forFile: folder.path)
    }

    static func needsUpdate(_ file: URL, role: Role?) -> Bool {
        var entry = stat()
        if lstat(file.path, &entry) != 0 { return errno == ENOENT }
        guard entry.st_mode & S_IFMT == S_IFREG, entry.st_size == 0, entry.st_nlink == 1 else { return false }

        // 0.8.0 didn't mark ownership. Only replace an exact match for this role's original icon family.
        let original: (size: Int, sha256: String) = switch role {
        case nil: (449496, "8b809c3401ad16ad245e51d2399a173bb1e216298dd0db95db2ac3964305008f")
        case .inbox: (396681, "6bc048572370a45b6cf9c3ea13dede113f0d501a5f740ec0b50e046b89c6f3f7")
        case .pinned: (383952, "8536319712601533ebc5cabe3b2334f15157534cc228245f8fbc45a743c1fe7b")
        case .snippets: (424894, "10411473c84a1f27aaa37dc3cfc3d38d31e9fe6f139857359b77094c76b0ed60")
        case .ai: (425001, "059fa77928056ac70f2d587d10037a9482248a5f221d539432fa22037db257d4")
        }
        guard getxattr(file.path, resourceFork, nil, 0, 0, XATTR_NOFOLLOW) == original.size else { return false }
        var fork = Data(count: original.size)
        let count = fork.withUnsafeMutableBytes {
            getxattr(file.path, resourceFork, $0.baseAddress, $0.count, 0, XATTR_NOFOLLOW)
        }
        guard count == original.size else { return false }
        // These forks have a 256-byte header, 4-byte length and 50-byte map with per-file bookkeeping.
        let icon = fork.dropFirst(260).dropLast(50)
        return SHA256.hash(data: icon).map { String(format: "%02x", $0) }.joined() == original.sha256
    }

    static func artwork(for role: Role?) -> NSImage? {
        var url = Bundle.main.url(forResource: "FinderFolder", withExtension: "svg")
        #if DEBUG
        if url == nil, ProcessInfo.processInfo.environment["CC_TEST_RENDER"] != nil {
            url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Assets/FinderFolder.svg")
        }
        #endif
        guard let url else { return nil }
        return makeImage(for: role, artwork: url)
    }

    static func makeImage(for role: Role?, artwork: URL) -> NSImage? {
        guard let blue = NSImage(contentsOf: artwork) else { return nil }
        let mark: NSImage
        if let role {
            guard let symbol = NSImage(systemSymbolName: role.symbol.name, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 640, weight: .medium)) else { return nil }
            mark = symbol
        } else {
            let url = artwork.deletingLastPathComponent().appendingPathComponent("MenuBarTemplate.svg")
            guard let logo = NSImage(contentsOf: url) else { return nil }
            mark = logo
        }
        guard let mask = croppedMask(mark) else { return nil }
        let folder = NSWorkspace.shared.icon(for: .folder)
        let scale = (role?.symbol.scale ?? 0.455) * bounds.width / CGFloat(max(mask.width, mask.height))
        let width = CGFloat(mask.width) * scale
        let height = CGFloat(mask.height) * scale
        let frame = CGRect(x: bounds.midX - width / 2, y: bounds.height * 0.423 - height / 2,
                           width: width, height: height)
        guard let image = rasterize({ context in
            // Keep Finder's shadow and outline even when the Mac's accent makes the folder graphite.
            context.saveGState()
            folder.draw(in: bounds)
            blue.draw(in: bounds, from: .zero, operation: .sourceAtop, fraction: 1)
            context.restoreGState()
            if role == nil { drawPaper(in: context) }
            drawMark(mask, in: frame, context: context, engraved: role != nil)
        }) else { return nil }
        // Let Finder request each Retina representation from the full-size composite.
        return NSImage(size: NSSize(width: 512, height: 512), flipped: false) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.interpolationQuality = .high
            context.draw(image, in: rect)
            return true
        }
    }

    private static let bounds = CGRect(x: 0, y: 0, width: 1024, height: 1024)

    private static func rasterize(_ draw: (CGContext) -> Void) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: Int(bounds.width), height: Int(bounds.height),
                                      bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        context.interpolationQuality = .high
        draw(context)
        return context.makeImage()
    }

    // SF Symbols have different alignment margins. Size and center the visible ink on the front flap.
    private static func croppedMask(_ mark: NSImage) -> CGImage? {
        let scale = (bounds.width - 32) / max(mark.size.width, mark.size.height)
        let width = mark.size.width * scale
        let height = mark.size.height * scale
        guard let mask = rasterize({ _ in
            mark.draw(in: CGRect(x: bounds.midX - width / 2, y: bounds.midY - height / 2, width: width, height: height))
        }), let data = mask.dataProvider?.data, let bytes = CFDataGetBytePtr(data) else { return nil }
        var left = mask.width, right = -1, top = mask.height, bottom = -1
        for y in 0..<mask.height {
            let row = bytes + y * mask.bytesPerRow
            for x in 0..<mask.width where row[x * 4 + 3] > 8 {
                left = min(left, x)
                right = max(right, x)
                top = min(top, y)
                bottom = y
            }
        }
        guard right >= left else { return nil }
        return mask.cropping(to: CGRect(x: left - 1, y: top - 1, width: right - left + 3, height: bottom - top + 3))
    }

    private static func color(_ hex: Int, _ alpha: CGFloat) -> CGColor {
        NSColor(srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat((hex >> 8) & 255) / 255,
                blue: CGFloat(hex & 255) / 255, alpha: alpha).cgColor
    }

    private static func drawPaper(in context: CGContext) {
        context.saveGState()
        defer { context.restoreGState() }
        context.clip(to: CGRect(x: 0, y: 754, width: 1024, height: 68))
        let sheet = CGRect(x: 100, y: 642, width: 824, height: 152)
        context.setShadow(offset: CGSize(width: 0, height: 1), blur: 4, color: color(0x073584, 0.22))
        context.setFillColor(color(0xffffff, 1))
        context.addPath(CGPath(roundedRect: sheet, cornerWidth: 39, cornerHeight: 39, transform: nil))
        context.fillPath()
    }

    private static func drawMark(_ mask: CGImage, in frame: CGRect, context: CGContext, engraved: Bool) {
        func layer(_ y: CGFloat, _ tint: CGColor, inside: Bool = false) {
            context.saveGState()
            if inside { context.clip(to: frame, mask: mask) }
            context.clip(to: frame.offsetBy(dx: 0, dy: y), mask: mask)
            context.setFillColor(tint)
            context.fill(bounds)
            context.restoreGState()
        }
        if !engraved {
            layer(-6, color(0x014aab, 0.42))
            layer(-2, color(0xcee6ff, 0.96))
            layer(0, color(0xffffff, 0.985))
            return
        }
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: -7), blur: 8, color: color(0xc2e4ff, 0.82))
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        layer(0, color(0x0054b0, 0.46))
        context.endTransparencyLayer()
        context.restoreGState()
        layer(-7, color(0xbce4ff, 0.30))
        layer(-4, color(0xe5f5ff, 0.18))
        layer(0, color(0x0048b7, 0.66))
        layer(-4, color(0x105bbe, 0.70), inside: true)
        layer(-8, color(0x337fe0, 0.44), inside: true)
    }
}
