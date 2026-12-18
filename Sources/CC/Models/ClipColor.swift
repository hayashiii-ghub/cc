import SwiftUI

struct ClipColor: Equatable {
    enum Format: String, CaseIterable { case hex = "HEX", rgb = "RGB", hsl = "HSL" }
    var red: Double
    var green: Double
    var blue: Double

    init(_ r: Double, _ g: Double, _ b: Double) { red = r; green = g; blue = b }

    init?(hex text: String) {
        guard text.utf8.count <= 32 else { return nil }
        let raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard raw.first == "#", raw.count == 4 || raw.count == 7 else { return nil }
        let digits = raw.count == 4 ? raw.dropFirst().map { "\($0)\($0)" }.joined() : String(raw.dropFirst())
        guard digits.allSatisfy(\.isHexDigit), let number = UInt32(digits, radix: 16) else { return nil }
        self.init(Double(number >> 16), Double(number >> 8 & 255), Double(number & 255))
    }

    var swatch: Color { Color(.sRGB, red: red / 255, green: green / 255, blue: blue / 255) }

    func string(_ format: Format) -> String {
        let (r, g, b) = (Int(red.rounded()), Int(green.rounded()), Int(blue.rounded()))
        switch format {
        case .hex: return String(format: "#%02X%02X%02X", r, g, b)
        case .rgb: return "rgb(\(r), \(g), \(b))"
        case .hsl:
            let high = max(red, green, blue), low = min(red, green, blue)
            let delta = high - low, light = (high + low) / 510
            let saturation = delta == 0 ? 0 : delta / 255 / (1 - abs(2 * light - 1))
            let hue: Double
            if delta == 0 { hue = 0 }
            else if high == red { hue = (green - blue) / delta }
            else if high == green { hue = (blue - red) / delta + 2 }
            else { hue = (red - green) / delta + 4 }
            return "hsl(\((Int((hue * 60).rounded()) + 360) % 360), \(Int((saturation * 100).rounded()))%, \(Int((light * 100).rounded()))%)"
        }
    }
}

extension ShelfItem {
    var clipColor: ClipColor? { kind == .text ? text.flatMap(ClipColor.init(hex:)) : nil }
}
