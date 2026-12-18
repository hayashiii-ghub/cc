import SwiftUI

extension Color {
    // The colon in Assets/cc.icon has separate artwork for light and dark backgrounds.
    static let ccBlue = ClipColor(0x15, 0x6D, 0xE2).swatch
    static let ccLightBlue = ClipColor(0x76, 0xB4, 0xFF).swatch
    static let ccAccent = Color(nsColor: NSColor(name: nil) { appearance in
        let dark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        return NSColor(dark ? ccLightBlue : ccBlue)
    })
    static let ccOnAccent = Color(nsColor: .textBackgroundColor)
}
