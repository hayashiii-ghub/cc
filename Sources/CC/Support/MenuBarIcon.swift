import AppKit

enum MenuBarIcon {
    static func templateImage(mark: NSImage = wordmark()) -> NSImage {
        let image = NSImage(size: NSSize(width: 22, height: 22), flipped: true) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            context.setFillColor(NSColor.black.cgColor)
            context.move(to: CGPoint(x: 2, y: 6))
            context.addQuadCurve(to: CGPoint(x: 4, y: 4), control: CGPoint(x: 2, y: 4))
            context.addLine(to: CGPoint(x: 7, y: 4))
            context.addCurve(to: CGPoint(x: 11, y: 6), control1: CGPoint(x: 9, y: 4), control2: CGPoint(x: 9, y: 6))
            context.addLine(to: CGPoint(x: 18, y: 6))
            context.addQuadCurve(to: CGPoint(x: 20, y: 8), control: CGPoint(x: 20, y: 6))
            context.addLine(to: CGPoint(x: 20, y: 16))
            context.addQuadCurve(to: CGPoint(x: 18, y: 18), control: CGPoint(x: 20, y: 18))
            context.addLine(to: CGPoint(x: 4, y: 18))
            context.addQuadCurve(to: CGPoint(x: 2, y: 16), control: CGPoint(x: 2, y: 18))
            context.closePath()
            context.fillPath()
            context.setBlendMode(.clear)
            context.addPath(CGPath(roundedRect: CGRect(x: 3.5, y: 7, width: 15, height: 1),
                                   cornerWidth: 0.5, cornerHeight: 0.5, transform: nil))
            context.fillPath()
            context.setBlendMode(.normal)
            mark.draw(in: NSRect(x: 4, y: 5, width: 14, height: 14), from: .zero,
                      operation: .destinationOut, fraction: 1, respectFlipped: true, hints: nil)
            context.endTransparencyLayer()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "cc:"
        return image
    }

    static func wordmark() -> NSImage {
        let pointSize: CGFloat = 22
        guard
            let url = Bundle.main.url(forResource: "MenuBarTemplate", withExtension: "svg"),
            let image = NSImage(contentsOf: url)
        else {
            let image = NSImage(size: NSSize(width: pointSize, height: pointSize), flipped: true) { rect in
                guard let context = NSGraphicsContext.current?.cgContext else { return false }
                context.addPath(CCMark().path(in: rect).cgPath)
                context.setFillColor(NSColor.black.cgColor)
                context.fillPath()
                return true
            }
            image.isTemplate = true
            image.accessibilityDescription = "cc:"
            return image
        }

        image.isTemplate = true
        image.size = NSSize(width: pointSize, height: pointSize)
        image.accessibilityDescription = "cc:"
        return image
    }
}
