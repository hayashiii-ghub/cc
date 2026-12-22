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
