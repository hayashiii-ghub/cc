import SwiftUI

extension Color {
    static let ccBlue = Color(.sRGB, red: 21/255, green: 109/255, blue: 226/255)
    static let ccLightBlue = Color(.sRGB, red: 118/255, green: 180/255, blue: 1)
    static let ccAccent = SettingsStyle.adaptive(light: 0x156DE2, dark: 0x76B4FF)
}

struct CCWordmark: View {
    let width: CGFloat

    var body: some View {
        if let mark = SettingsWordmark(punctuationWidth: 4.25, width: width, light: .ccBlue, dark: .ccLightBlue) {
            mark.accessibilityLabel("cc:")
        } else {
            HStack(spacing: 0) {
                Text("cc").kerning(-0.9)
                Text(":").foregroundStyle(Color.ccAccent)
            }
            .font(.system(size: width * 0.7, weight: .black, design: .rounded))
        }
    }
}

// The macOS link style uses the system link color even when the panel sets a tint.
struct ClipLinkButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(Color.ccAccent)
            .underline(enabled && hovered)
            .opacity(enabled ? (configuration.isPressed ? 0.65 : 1) : 0.45)
            .onHover { hovered = $0 }
    }
}
