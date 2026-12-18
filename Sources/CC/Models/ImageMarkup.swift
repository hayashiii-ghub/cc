import CoreGraphics
import CoreText
import Foundation

struct InkStroke: Sendable, Equatable {
    enum Tool: String, CaseIterable, Sendable {
        case callout = "吹き出し", text = "文字", arrow = "矢印", rectangle = "囲み", ellipse = "楕円"
        case mosaic = "モザイク", pen = "ペン", marker = "マーカー"

        var symbol: String {
            switch self {
            case .callout: "text.bubble"
            case .text: "textformat"
            case .arrow: "arrow.up.right"
            case .rectangle: "rectangle"
            case .ellipse: "oval"
            case .mosaic: "checkerboard.rectangle"
            case .pen: "pencil.tip"
            case .marker: "highlighter"
            }
        }

        var freehand: Bool { self == .pen || self == .marker }
        var hasText: Bool { self == .text || self == .callout }
    }

    enum Weight: CGFloat, CaseIterable, Sendable {
        case thin = 0.5, medium = 1, thick = 1.8
    }

    let tool: Tool
    var color: ClipColor
    var points: [CGPoint]
    var weight = Weight.medium
    var text = ""

    func bounds(in size: CGSize) -> CGRect {
        guard let first = points.first else { return .zero }
        let start = CGPoint(x: first.x * size.width, y: first.y * size.height)
        if tool.hasText { return label(at: start, in: size).frame }
        return points.dropFirst().reduce(CGRect(origin: start, size: .zero)) { box, point in
            box.union(CGRect(x: point.x * size.width, y: point.y * size.height, width: 0, height: 0))
        }
    }

    private var ink: CGColor {
        CGColor(srgbRed: color.red / 255, green: color.green / 255, blue: color.blue / 255,
                alpha: tool == .marker ? 0.38 : 1)
    }

    private func label(at point: CGPoint, in size: CGSize) -> (frame: CGRect, line: CTLine, baseline: CGPoint) {
        let fontSize = max(size.width, size.height) * (0.025 + 0.02 * weight.rawValue)
        let font = CTFontCreateUIFontForLanguage(.emphasizedSystem, fontSize, nil)
            ?? CTFontCreateWithName("Helvetica" as CFString, fontSize, nil)
        let dark = color.red * 0.299 + color.green * 0.587 + color.blue * 0.114 < 155
        let foreground = tool == .text ? ink : CGColor(gray: dark ? 1 : 0, alpha: 1)
        let string = NSAttributedString(string: text, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): foreground
        ])
        let line = CTLineCreateWithAttributedString(string)
        var ascent: CGFloat = 0, descent: CGFloat = 0
        let width = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, nil))
        let pad = tool == .callout ? fontSize * 0.32 : 0
        let frame = CGRect(x: point.x, y: point.y, width: width + 2 * pad, height: ascent + descent + 2 * pad)
        return (frame, line, CGPoint(x: point.x + pad, y: point.y + pad + ascent))
    }

    func draw(in context: CGContext, size: CGSize, mosaic: CGImage? = nil) {
        let path = points.map { CGPoint(x: $0.x * size.width, y: $0.y * size.height) }
        guard let a = path.first, let b = path.last else { return }
        let width = max(0.5, max(size.width, size.height) / 150 * weight.rawValue)
        context.saveGState()
        defer { context.restoreGState() }
        context.setLineWidth(tool == .marker ? width * 4 : width)
        context.setLineCap(tool == .marker ? .square : .round)
        context.setLineJoin(.round)
        context.setStrokeColor(ink)
        context.setFillColor(ink)
        let rect = CGRect(x: min(a.x,b.x), y: min(a.y,b.y), width: abs(b.x-a.x), height: abs(b.y-a.y))
        switch tool {
        case .pen, .marker:
            context.addLines(between: path)
        case .rectangle: context.addRect(rect)
        case .ellipse: context.addEllipse(in: rect)
        case .arrow:
            let angle = atan2(b.y-a.y, b.x-a.x)
            let length = min(width * 5, hypot(b.x-a.x, b.y-a.y) * 0.4)
            context.move(to: a)
            context.addLine(to: b)
            for side in [-0.58, 0.58] {
                context.move(to: b)
                context.addLine(to: CGPoint(x: b.x - cos(angle+side) * length, y: b.y - sin(angle+side) * length))
            }
        case .mosaic:
            context.clip(to: rect)
            if let mosaic {
                context.interpolationQuality = .none
                context.translateBy(x: 0, y: size.height)
                context.scaleBy(x: 1, y: -1)
                context.draw(mosaic, in: CGRect(origin: .zero, size: size))
            } else {
                context.setFillColor(gray: 0, alpha: 1)
                context.fill(rect)
            }
            return
        case .text, .callout:
            let (frame, line, baseline) = label(at: a, in: size)
            if tool == .callout {
                let r = frame.height * 0.22
                context.addPath(CGPath(roundedRect: frame, cornerWidth: r, cornerHeight: r, transform: nil))
                context.fillPath()
                context.move(to: CGPoint(x: a.x + r, y: frame.maxY - r / 2))
                context.addLine(to: CGPoint(x: a.x + r, y: frame.maxY + r))
                context.addLine(to: CGPoint(x: a.x + 2.5 * r, y: frame.maxY - r / 2))
                context.fillPath()
            }
            context.textMatrix = .identity
            context.translateBy(x: baseline.x, y: baseline.y)
            context.scaleBy(x: 1, y: -1)
            context.textPosition = .zero
            CTLineDraw(line, context)
            return
        }
        context.strokePath()
    }
}

struct ImageMarkup: Equatable, Sendable {
    var strokes: [InkStroke] = []
    // The crop stays in original pixel coordinates so undo never needs a second full-resolution bitmap.
    var crop: CGRect?

    func region(in image: CGImage) -> CGRect {
        crop ?? CGRect(x: 0, y: 0, width: image.width, height: image.height)
    }

    func rendered(_ image: CGImage) throws -> Data {
        try ClipImage.render(image, format: .png, percent: 100, strokes: strokes, crop: crop)
    }

    func moved(_ index: Int, by delta: CGSize) -> Self {
        var copy = self
        copy.strokes[index].points = strokes[index].points.map { CGPoint(x: $0.x + delta.width, y: $0.y + delta.height) }
        return copy
    }
}
