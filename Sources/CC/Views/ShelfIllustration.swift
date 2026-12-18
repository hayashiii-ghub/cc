import SwiftUI

enum ShelfIllustration: View {
    case shelf, history, paste, source, startup, text, editor, color, send, document, link, folder

    var body: some View {
        Group {
            switch self {
            case .history: symbol("clock.arrow.circlepath")
            case .paste: symbol("return")
            case .startup: symbol("power")
            case .send: symbol("arrow.up.right.and.arrow.down.left")
            case .link: symbol("link")
            case .folder: symbol("folder")
            case .color:
                VStack(spacing: 2) {
                    Image(systemName: "eyedropper")
                        .resizable().scaledToFit().foregroundStyle(.primary.opacity(0.77))
                    HStack(spacing: 2.5) {
                        ForEach([Color.ccAccent, .mint, .orange, .pink], id: \.self) { tint in
                            Circle().fill(tint).frame(width: 4, height: 4)
                        }
                    }
                }.padding(2)
            case .shelf, .source, .text, .editor, .document:
                illustration
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }

    private func symbol(_ name: String) -> some View {
        Image(systemName: name)
            .resizable().scaledToFit().fontWeight(.light)
            .symbolRenderingMode(.palette)
            .foregroundStyle(Color.ccAccent, Color.primary.opacity(0.65))
            .padding(3)
    }

    private var illustration: some View {
        Canvas { context, size in
            let scale = min(size.width, size.height) / 32
            context.scaleBy(x: scale, y: scale)
            let ink = Color.primary.opacity(0.67)
            let blue = Color.ccAccent
            let pen = StrokeStyle(lineWidth: size.width <= 20 ? 2 : 1.55, lineCap: .round, lineJoin: .round)
            func line(_ points: [(CGFloat, CGFloat)], _ color: Color) {
                var path = Path()
                path.addLines(points.map { CGPoint(x: $0.0, y: $0.1) })
                context.stroke(path, with: .color(color), style: pen)
            }
            func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> Path {
                Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: r, style: .continuous)
            }
            switch self {
            case .shelf:
                let body = box(2, 5, 28, 22, 5)
                context.stroke(body, with: .color(ink), style: pen)
                line([(2, 11), (30, 11)], ink)
                context.fill(box(5, 14, 22, 5, 2), with: .color(blue.opacity(0.19)))
                line([(8, 16.5), (19, 16.5)], blue)
                line([(8, 22), (15, 22)], ink)
            case .source:
                var back = Path()
                back.move(to: CGPoint(x: 8, y: 20))
                back.addArc(tangent1End: CGPoint(x: 4, y: 20), tangent2End: CGPoint(x: 4, y: 16), radius: 3)
                back.addArc(tangent1End: CGPoint(x: 4, y: 5), tangent2End: CGPoint(x: 8, y: 5), radius: 3)
                back.addArc(tangent1End: CGPoint(x: 20, y: 5), tangent2End: CGPoint(x: 20, y: 9), radius: 3)
                back.addLine(to: CGPoint(x: 20, y: 9))
                context.stroke(back, with: .color(ink), style: pen)
                context.stroke(box(11, 12, 16, 15, 4), with: .color(blue), style: pen)
                context.fill(box(15, 16, 8, 7, 2), with: .color(blue.opacity(0.28)))
            case .text:
                for x in [CGFloat(3), 29] {
                    for y in [CGFloat(5), 27] {
                        let dx: CGFloat = x < 16 ? 1 : -1
                        let dy: CGFloat = y < 16 ? 1 : -1
                        var corner = Path()
                        corner.move(to: CGPoint(x: x + 6 * dx, y: y))
                        corner.addArc(tangent1End: CGPoint(x: x, y: y),
                                      tangent2End: CGPoint(x: x, y: y + 6 * dy), radius: 3)
                        corner.addLine(to: CGPoint(x: x, y: y + 6 * dy))
                        context.stroke(corner, with: .color(blue), style: pen)
                    }
                }
                line([(9, 12), (23, 12)], ink)
                line([(9, 16), (23, 16)], ink)
                line([(9, 20), (17, 20)], ink)
            case .document, .editor:
                var page = Path()
                page.move(to: CGPoint(x: 26, y: 10))
                if self == .editor {
                    page.addLine(to: CGPoint(x: 26, y: 12))
                    page.move(to: CGPoint(x: 13, y: 29))
                } else {
                    page.addArc(tangent1End: CGPoint(x: 26, y: 29), tangent2End: CGPoint(x: 23, y: 29), radius: 3)
                }
                page.addArc(tangent1End: CGPoint(x: 6, y: 29), tangent2End: CGPoint(x: 6, y: 26), radius: 3)
                page.addArc(tangent1End: CGPoint(x: 6, y: 3), tangent2End: CGPoint(x: 9, y: 3), radius: 3)
                page.addLine(to: CGPoint(x: 19, y: 3))
                page.addLine(to: CGPoint(x: 26, y: 10))
                context.stroke(page, with: .color(ink), style: pen)
                line([(19, 3.5), (19, 10), (25.5, 10)], ink)
                if self == .editor {
                    line([(11, 14), (20, 14)], ink)
                    line([(11, 19), (15, 19)], ink)
                    line([(17, 29), (18, 25), (27, 16), (30, 19), (21, 28), (17, 29)], blue)
                    line([(25, 18), (28, 21)], blue)
                } else {
                    line([(11, 14), (21, 14)], blue)
                    line([(11, 18.5), (21, 18.5)], ink)
                    line([(11, 23), (17, 23)], ink)
                }
            default:
                break
            }
        }
    }
}
