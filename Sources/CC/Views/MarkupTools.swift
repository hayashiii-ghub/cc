import SwiftUI

enum MarkupTool: Equatable {
    case select, crop, draw(InkStroke.Tool)
}

struct MarkupTools: View {
    @Binding var tool: MarkupTool
    @Binding var color: ClipColor
    @Binding var weight: InkStroke.Weight
    let sample: () -> Void
    @State private var palette = false

    var body: some View {
        HStack(spacing: 2) {
            if case .draw(let ink) = tool, ink != .mosaic {
                control("ツール一覧に戻る", "chevron.left") { tool = .select }
                Divider().frame(height: 21)
                Button { palette.toggle() } label: {
                    HStack(spacing: 4) {
                        Circle().fill(color.swatch).frame(width: 20, height: 20)
                            .overlay(Circle().strokeBorder(.white.opacity(0.4)))
                        Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 8).frame(height: 34)
                    .background(Color.primary.opacity(0.12), in: Capsule())
                }
                .accessibilityLabel("色を選択").help("色を選択")
                .popover(isPresented: $palette, arrowEdge: .bottom) {
                    InkPalette(color: $color, dismiss: { palette = false }, sample: sample)
                }
                ForEach(InkStroke.Weight.allCases, id: \.self) { value in
                    let name = value == .thin ? "細い" : value == .medium ? "標準" : "太い"
                    Button { weight = value } label: {
                        Path { path in
                            path.move(to: CGPoint(x: 2, y: 12))
                            path.addCurve(to: CGPoint(x: 16, y: 9), control1: CGPoint(x: 11, y: -7),
                                          control2: CGPoint(x: 6, y: 19))
                        }
                        .stroke(style: StrokeStyle(lineWidth: 2.3 * value.rawValue, lineCap: .round))
                        .frame(width: 18, height: 16)
                        .toolSelection(weight == value)
                    }.help(name).accessibilityLabel(name)
                }
                Divider().frame(height: 21)
                if !ink.freehand {
                    control(ink.rawValue, ink.symbol, active: true) { tool = .select }
                }
            } else {
                control("選択・移動", "cursorarrow", active: tool == .select) { tool = .select }
                control("吹き出し", "text.bubble") { tool = .draw(.callout) }
                Button { tool = .draw(.text) } label: {
                    Text(verbatim: "T").font(.system(size: 18, weight: .medium, design: .serif)).toolSelection(false)
                }.accessibilityLabel("文字").help("文字")
                control("矢印", "arrow.up.right") { tool = .draw(.arrow) }
                control("囲み", "rectangle") { tool = .draw(.rectangle) }
                Menu {
                    ForEach([InkStroke.Tool.rectangle, .ellipse], id: \.self) { value in
                        Button(value.rawValue, systemImage: value.symbol) { tool = .draw(value) }
                    }
                } label: {
                    Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.secondary).frame(width: 16, height: 28).contentShape(Rectangle())
                }.menuStyle(.button).menuIndicator(.hidden).help("図形を選択").accessibilityLabel("図形を選択")
                control("モザイク", "checkerboard.rectangle", active: tool == .draw(.mosaic)) { tool = .draw(.mosaic) }
            }
            nib(.pen, tint: Color(red: 1, green: 0.32, blue: 0.35))
            nib(.marker, tint: .cyan)
            Divider().frame(height: 21)
            control("切り抜き", "crop", active: tool == .crop) { tool = tool == .crop ? .select : .crop }
        }
        .font(.system(size: 16, weight: .medium)).buttonStyle(.plain)
        .padding(.horizontal, 4).frame(height: 40)
        .clipShape(Capsule()).shelfCapsule()
    }

    private func control(_ name: String, _ icon: String, active: Bool = false,
                         action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).toolSelection(active) }
            .accessibilityLabel(name).help(name)
    }

    private func nib(_ value: InkStroke.Tool, tint: Color) -> some View {
        let active = tool == .draw(value)
        let paint = active ? color.swatch : tint
        return Button { tool = .draw(value) } label: {
            VStack(spacing: 0) {
                Path { path in
                    path.move(to: CGPoint(x: 0, y: 10))
                    path.addLine(to: CGPoint(x: value == .pen ? 5 : 1, y: value == .pen ? 0 : 3))
                    if value == .marker { path.addLine(to: CGPoint(x: 9, y: 0)) }
                    path.addLine(to: CGPoint(x: 10, y: 10))
                    path.closeSubpath()
                }.fill(paint).frame(width: 10, height: 10)
                Path { path in
                    path.move(to: CGPoint(x: 6, y: 0))
                    path.addLine(to: CGPoint(x: 16, y: 0))
                    path.addLine(to: CGPoint(x: 22, y: 12))
                    path.addLine(to: CGPoint(x: 22, y: 38))
                    path.addLine(to: CGPoint(x: 0, y: 38))
                    path.addLine(to: CGPoint(x: 0, y: 12))
                    path.closeSubpath()
                }.fill(LinearGradient(colors: [.gray, .white, .white, .gray.opacity(0.85)],
                                       startPoint: .leading, endPoint: .trailing))
                    .frame(width: 22, height: 38)
                    .overlay(alignment: .top) { Rectangle().fill(.black.opacity(0.15)).frame(height: 1).padding(.top, 12) }
            }
            .shadow(color: .black.opacity(0.25), radius: 2)
            .offset(y: active ? 6 : 12)
            .frame(width: 36, height: 34)
            .background(paint.opacity(active ? 0.2 : 0), in: RoundedRectangle(cornerRadius: 9))
            .contentShape(Rectangle())
        }.accessibilityLabel(value.rawValue).help(value.rawValue)
    }
}

private extension View {
    func toolSelection(_ selected: Bool) -> some View {
        frame(width: 34, height: 34)
            .foregroundStyle(selected ? Color.ccOnAccent : Color.primary)
            .background(selected ? Color.ccAccent : .clear, in: Circle())
            .contentShape(Circle())
            .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct InkPalette: View {
    @Binding var color: ClipColor
    let dismiss: () -> Void
    let sample: () -> Void
    @State private var custom = false
    @State private var hex = ""
    static let colors = [
        ClipColor(255, 75, 88), ClipColor(255, 137, 48), ClipColor(255, 195, 6),
        ClipColor(33, 202, 104), ClipColor(0, 167, 244), ClipColor(42, 126, 247),
        ClipColor(151, 80, 251), ClipColor(254, 121, 185), ClipColor(31, 31, 32),
        ClipColor(122, 135, 140), ClipColor(192, 202, 206), ClipColor(255, 255, 255)
    ]
    var body: some View {
        VStack(spacing: 12) {
            Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                ForEach(0..<2) { row in
                    GridRow {
                        ForEach(0..<6) { column in
                            let value = Self.colors[row * 6 + column]
                            Button { color = value; dismiss() } label: {
                                Circle().fill(value.swatch).frame(width: 24, height: 24)
                                    .overlay(Circle().strokeBorder(.primary.opacity(0.18)))
                                    .overlay(Circle().stroke(Color.primary, lineWidth: 1.5).padding(-3)
                                        .opacity(color == value ? 1 : 0))
                            }.accessibilityLabel(value.string(.hex)).help(value.string(.hex))
                        }
                    }
                }
            }
            Divider()
            HStack {
                Button {
                    if custom, let chosen = ClipColor(hex: hex) { color = chosen; dismiss() }
                    else { hex = color.string(.hex); custom.toggle() }
                } label: {
                    Image(systemName: custom ? "checkmark" : "plus").frame(width: 26, height: 26)
                        .background(Color.primary.opacity(0.12), in: Circle())
                }.help(custom ? "色を適用" : "色を指定").disabled(custom && ClipColor(hex: hex) == nil)
                if custom {
                    TextField("#RRGGBB", text: $hex).textFieldStyle(.roundedBorder).font(.system(.body, design: .monospaced))
                        .onSubmit { if let chosen = ClipColor(hex: hex) { color = chosen; dismiss() } }
                }
                Spacer(minLength: 0)
                Button { dismiss(); sample() } label: {
                    Image(systemName: "eyedropper").frame(width: 26, height: 26)
                        .background(Color.primary.opacity(0.12), in: Circle())
                }.help("画面から色を選択")
            }
        }.buttonStyle(.plain).frame(width: 194).padding(14)
    }
}
