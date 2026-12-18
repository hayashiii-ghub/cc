import SwiftUI

struct MarkupCanvas: View {
    let image: CGImage
    let mosaic: CGImage?
    let markup: ImageMarkup
    @Binding var tool: MarkupTool
    let color: ClipColor
    let weight: InkStroke.Weight
    let zoom: CGFloat?
    @Binding var selected: Int?
    let commit: (ImageMarkup) -> Void
    let enterText: (CGPoint) -> Void

    @State private var drawing: InkStroke?
    @State private var cropRect: CGRect?
    @State private var translation: CGSize?
    @Environment(\.displayScale) private var displayScale
    private var size: CGSize { CGSize(width: image.width, height: image.height) }
    private var region: CGRect { markup.region(in: image) }

    var body: some View {
        GeometryReader { pane in
            let fit = min(pane.size.width / region.width, pane.size.height / region.height)
            let scale = zoom.map { $0 / displayScale } ?? min(1, fit)
            ScrollView([.horizontal, .vertical]) {
                drawingArea(scale: scale)
                    .frame(width: region.width * scale, height: region.height * scale)
                    .clipped()
                    .overlay(Rectangle().strokeBorder(.primary.opacity(0.2)).allowsHitTesting(false))
                    .gesture(gesture(scale: scale))
                    .frame(minWidth: pane.size.width, minHeight: pane.size.height)
            }
            .defaultScrollAnchor(.center)
        }
        .onChange(of: tool) { reset() }
    }

    private func drawingArea(scale: CGFloat) -> some View {
        Canvas { context, _ in
            let offset = CGPoint(x: -region.minX * scale, y: -region.minY * scale)
            context.draw(Image(decorative: image, scale: 1),
                         in: CGRect(origin: offset, size: CGSize(width: size.width * scale, height: size.height * scale)))
            context.withCGContext { cg in
                cg.translateBy(x: offset.x, y: offset.y)
                cg.scaleBy(x: scale, y: scale)
                let preview: ImageMarkup
                if let selected, let translation, markup.strokes.indices.contains(selected) {
                    preview = markup.moved(selected, by: translation)
                } else { preview = markup }
                for stroke in preview.strokes { stroke.draw(in: cg, size: size, mosaic: mosaic) }
                drawing?.draw(in: cg, size: size, mosaic: mosaic)
                if let cropRect {
                    cg.addRect(region)
                    cg.addRect(cropRect)
                    cg.setFillColor(gray: 0, alpha: 0.5)
                    cg.fillPath(using: .evenOdd)
                    cg.setStrokeColor(gray: 1, alpha: 1)
                    cg.stroke(cropRect, width: 1 / scale)
                } else if let selected, preview.strokes.indices.contains(selected) {
                    let frame = preview.strokes[selected].bounds(in: size).insetBy(dx: -6/scale, dy: -6/scale)
                    cg.setStrokeColor(CGColor(srgbRed: 0.1, green: 0.55, blue: 1, alpha: 1))
                    cg.setLineDash(phase: 0, lengths: [4/scale, 3/scale])
                    cg.stroke(frame, width: 1.5 / scale)
                }
            }
        }
        .contentShape(Rectangle())
        .accessibilityLabel("画像の編集領域")
    }

    private func gesture(scale: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                let start = pixel(value.startLocation, scale)
                let end = pixel(value.location, scale)
                switch tool {
                case .select:
                    if translation == nil {
                        selected = markup.strokes.indices.reversed().first {
                            markup.strokes[$0].bounds(in: size).insetBy(dx: -8/scale, dy: -8/scale).contains(start)
                        }
                    }
                    translation = CGSize(width: (end.x - start.x) / size.width, height: (end.y - start.y) / size.height)
                case .crop:
                    cropRect = CGRect(x: start.x, y: start.y, width: end.x - start.x, height: end.y - start.y)
                        .standardized.integral.intersection(region)
                case .draw(let ink):
                    if ink.hasText { return }
                    if drawing == nil {
                        drawing = InkStroke(tool: ink, color: color, points: [unit(start)], weight: weight)
                    }
                    if ink.freehand { drawing?.points.append(unit(end)) }
                    else { drawing?.points = [unit(start), unit(end)] }
                }
            }
            .onEnded { value in
                defer { reset() }
                switch tool {
                case .select:
                    if let selected, let translation, translation != .zero, markup.strokes.indices.contains(selected) {
                        commit(markup.moved(selected, by: translation))
                    }
                case .crop:
                    guard let cropRect, min(cropRect.width, cropRect.height) >= 2 else { return }
                    var next = markup
                    next.crop = cropRect
                    commit(next)
                    tool = .select
                case .draw(let ink):
                    if ink.hasText { enterText(unit(pixel(value.location, scale))); return }
                    guard var drawing else { return }
                    let end = unit(pixel(value.location, scale))
                    if ink.freehand { drawing.points.append(end) }
                    else if let start = drawing.points.first, start != end { drawing.points = [start, end] }
                    else { return }
                    var next = markup
                    next.strokes.append(drawing)
                    commit(next)
                }
            }
    }

    private func reset() {
        cropRect = nil
        drawing = nil
        translation = nil
    }

    private func pixel(_ point: CGPoint, _ scale: CGFloat) -> CGPoint {
        CGPoint(x: min(region.maxX, max(region.minX, region.minX + point.x / scale)),
                y: min(region.maxY, max(region.minY, region.minY + point.y / scale)))
    }

    private func unit(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x / size.width, y: point.y / size.height) }
}
