import AppKit

enum MenuBarIcon {
    static func templateImage(mark: NSImage = wordmark()) -> NSImage {
        let image = NSImage(size: NSSize(width: 22, height: 22), flipped: true) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            context.setFillColor(NSColor.black.cgColor)
            context.move(to: CGPoint(x: 1, y: 5))
            context.addQuadCurve(to: CGPoint(x: 3, y: 3), control: CGPoint(x: 1, y: 3))
            context.addLine(to: CGPoint(x: 7, y: 3))
            context.addCurve(to: CGPoint(x: 11, y: 5), control1: CGPoint(x: 9, y: 3), control2: CGPoint(x: 9, y: 5))
            context.addLine(to: CGPoint(x: 19, y: 5))
            context.addQuadCurve(to: CGPoint(x: 21, y: 7), control: CGPoint(x: 21, y: 5))
            context.addLine(to: CGPoint(x: 21, y: 17))
            context.addQuadCurve(to: CGPoint(x: 19, y: 19), control: CGPoint(x: 21, y: 19))
            context.addLine(to: CGPoint(x: 3, y: 19))
            context.addQuadCurve(to: CGPoint(x: 1, y: 17), control: CGPoint(x: 1, y: 19))
            context.closePath()
            context.fillPath()
            mark.draw(in: NSRect(x: 3, y: 4.5, width: 16, height: 16), from: .zero,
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
