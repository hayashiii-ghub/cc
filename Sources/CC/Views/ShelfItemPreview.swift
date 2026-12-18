import SwiftUI

@MainActor
struct ShelfItemPreview: View {
    let item: ShelfItem
    var size: CGFloat = 40
    var fitsAvailableSpace = false

    @Environment(\.displayScale) private var displayScale
    @StateObject private var loader = ShelfThumbnailLoader()

    var body: some View {
        Group {
            if let color = item.clipColor {
                RoundedRectangle(cornerRadius: size * 0.23).fill(color.swatch)
                    .overlay(RoundedRectangle(cornerRadius: size * 0.23).strokeBorder(Color.primary.opacity(0.15)))
            } else if item.kind == .text || item.kind == .link {
                let glyph: ShelfIllustration = item.kind == .text ? .document : .link
                glyph.frame(width: size * 0.9, height: size * 0.9)
            } else {
                nativePreview
                    .task(id: identity) {
                        loader.load(item: item, size: size, scale: displayScale)
                    }
                    .onDisappear {
                        loader.cancel()
                    }
            }
        }
        .frame(width: fitsAvailableSpace ? nil : size, height: fitsAvailableSpace ? nil : size)
        .accessibilityHidden(true)
    }

    private var nativePreview: some View {
        Group {
            if let image = loader.image {
                Image(nsImage: image)
                    .renderingMode(.original)
                    .resizable()
                    .scaledToFit()
            } else {
                Image(systemName: item.kind.systemImage)
                    .font(.system(size: fitsAvailableSpace ? 36 : size * 0.7))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var identity: PreviewIdentity {
        PreviewIdentity(
            id: item.id,
            url: item.url,
            systemImage: item.kind.systemImage,
            size: size,
            scale: displayScale
        )
    }
}

private struct PreviewIdentity: Equatable {
    let id: UUID
    let url: URL?
    let systemImage: String
    let size: CGFloat
    let scale: CGFloat
}
