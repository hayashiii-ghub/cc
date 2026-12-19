import SwiftUI

extension Color {
    static let ccBlue = Color(.sRGB, red: 21/255, green: 109/255, blue: 226/255)
    static let ccLightBlue = Color(.sRGB, red: 118/255, green: 180/255, blue: 1)
    static let ccAccent = SettingsStyle.adaptive(light: 0x156DE2, dark: 0x76B4FF)
    static let ccOnAccent = Color(nsColor: .textBackgroundColor)
}

struct CCWordmark: View {
    private static let image = Bundle.main.url(forResource: "SettingsWordmark", withExtension: "svg")
        .flatMap { NSImage(contentsOf: $0) }
    @Environment(\.colorScheme) private var scheme
    var width: CGFloat? = nil

    var body: some View {
        if let image = Self.image {
            let size = width ?? image.size.width
            // Split the two inks in the gap before the colon, at the SVG's final resolution.
            HStack(spacing: 0) {
                Color.primary
                (scheme == .dark ? Color.ccLightBlue : Color.ccBlue).frame(width: size * 4.25 / image.size.width)
            }
            .frame(width: size, height: size * image.size.height / image.size.width)
            .mask(Image(nsImage: image).resizable())
            .padding(.leading, width == nil ? 1.5 : 0)
            .accessibilityLabel("cc:")
        } else {
            HStack(spacing: 0) {
                Text("cc").kerning(-0.9)
                Text(":").foregroundStyle(Color.ccAccent)
            }
            .font(.system(size: width.map { $0 * 0.7 } ?? 18, weight: .black, design: .rounded))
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

private let actionShape = RoundedRectangle(cornerRadius: 10, style: .continuous)

struct ClipPrimaryButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(enabled ? Color.ccOnAccent : Color.secondary)
            .padding(.horizontal, 12).frame(height: 32).fixedSize()
            .background(enabled ? Color.ccAccent : Color.primary.opacity(0.08), in: actionShape)
            .opacity(enabled ? (configuration.isPressed ? 0.75 : hovered ? 0.9 : 1) : 1)
            .contentShape(actionShape)
            .onHover { hovered = $0 }
    }
}
