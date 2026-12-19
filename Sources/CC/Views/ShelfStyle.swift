import SwiftUI

enum ShelfType {
    static let title = Font.system(size: 17, weight: .semibold)
    static let section = Font.system(size: 14, weight: .semibold)
    static let body = Font.system(size: 13)
    static let action = Font.system(size: 13, weight: .medium)
    static let toolbar = Font.system(size: 14, weight: .medium)
    static let primaryAction = Font.system(size: 13, weight: .semibold)
    static let metadata = Font.system(size: 11, weight: .medium)
    static let note = Font.system(size: 12)
}

struct ShelfWordmark: View {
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

extension View {
    func shelfCapsule() -> some View {
        modifier(ShelfCapsule())
    }

    func shelfFocusRing(_ focused: Bool) -> some View {
        overlay {
            if focused {
                Capsule().strokeBorder(Color.ccAccent, lineWidth: 1.5).allowsHitTesting(false)
            }
        }
    }

    func shelfIcon(_ name: String, help: String? = nil) -> some View {
        accessibilityLabel(name).help(help ?? name)
    }
}

private struct ShelfCapsule: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        if reduceTransparency {
            content
                .background(Color(nsColor: .controlBackgroundColor), in: Capsule())
                .overlay { Capsule().strokeBorder(.primary.opacity(0.2)).allowsHitTesting(false) }
        } else {
            content.glassEffect(.regular, in: Capsule())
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
            .font(ShelfType.primaryAction)
            .foregroundStyle(enabled ? Color.ccOnAccent : Color.secondary)
            .padding(.horizontal, 12).frame(height: 32).fixedSize()
            .background(enabled ? Color.ccAccent : Color.primary.opacity(0.08), in: actionShape)
            .opacity(enabled ? (configuration.isPressed ? 0.75 : hovered ? 0.9 : 1) : 1)
            .contentShape(actionShape)
            .onHover { hovered = $0 }
    }
}

struct ClipSecondaryButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @State private var hovered = false
    var horizontalPadding: CGFloat = 10

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(ShelfType.note.weight(.medium))
            .padding(.horizontal, horizontalPadding).frame(minWidth: 32, minHeight: 32)
            .background(Color.primary.opacity(configuration.isPressed ? 0.16 : hovered && enabled ? 0.11 : 0.065), in: actionShape)
            .opacity(enabled ? 1 : 0.4)
            .onHover { hovered = $0 }
            .contentShape(actionShape)
    }
}
