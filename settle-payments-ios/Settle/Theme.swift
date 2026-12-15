import SwiftUI

extension Color {
    /// Settle's brand colours.
    static let settleInk = Color(rgb: 0x14213D)
    static let settleAccent = Color(rgb: 0x2E6BE6)
    static let settleMint = Color(rgb: 0x1E9E6A)
    static let settleAmber = Color(rgb: 0xD9822B)

    init(rgb: Int) {
        self.init(
            red: Double((rgb >> 16) & 0xFF) / 255,
            green: Double((rgb >> 8) & 0xFF) / 255,
            blue: Double(rgb & 0xFF) / 255
        )
    }
}

/// A rounded card on the grouped background, used across the app.
struct CardBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

extension View {
    func settleCard() -> some View { modifier(CardBackground()) }
}
