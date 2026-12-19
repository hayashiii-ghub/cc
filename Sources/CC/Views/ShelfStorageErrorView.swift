import SwiftUI

struct ShelfStorageErrorView: View {
    let message: String
    let onRetry: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            Text("Could Not Read Shelf")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color.primary)
            Text(message)
                .font(.system(size: 11))
                .foregroundStyle(Color.secondary)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
            Button("Retry", action: onRetry)
                .buttonStyle(ClipSecondaryButton())
                .accessibilityLabel("Retry Reading Shelf")
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 22)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
