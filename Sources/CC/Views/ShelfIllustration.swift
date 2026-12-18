import SwiftUI

enum ShelfIllustration: View {
    case document, link

    var body: some View {
        Group {
            switch self {
            case .document: documentIcon
            case .link:
                Image(systemName: "link")
                    .resizable().scaledToFit().fontWeight(.light)
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(Color.ccAccent, Color.primary.opacity(0.65))
                    .padding(3)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }

    private var documentIcon: some View {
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
            var page = Path()
            page.move(to: CGPoint(x: 26, y: 10))
            page.addArc(tangent1End: CGPoint(x: 26, y: 29), tangent2End: CGPoint(x: 23, y: 29), radius: 3)
            page.addArc(tangent1End: CGPoint(x: 6, y: 29), tangent2End: CGPoint(x: 6, y: 26), radius: 3)
            page.addArc(tangent1End: CGPoint(x: 6, y: 3), tangent2End: CGPoint(x: 9, y: 3), radius: 3)
            page.addLine(to: CGPoint(x: 19, y: 3))
            page.addLine(to: CGPoint(x: 26, y: 10))
            context.stroke(page, with: .color(ink), style: pen)
            line([(19, 3.5), (19, 10), (25.5, 10)], ink)
            line([(11, 14), (21, 14)], blue)
            line([(11, 18.5), (21, 18.5)], ink)
            line([(11, 23), (17, 23)], ink)
        }
    }
}
