import SwiftUI

/// A jeweller's window at night: near-black indigo, glass for what you press, and all the colour from the stones.
enum Theme {
    /// The ground every screen sits on.
    static let field = Color(hex: 0x07070F)
    static let fieldDeep = Color(hex: 0x05050B)
    /// Cards, then the raised level inside them (selected chips, tracks).
    static let panel = Color(hex: 0x131221)
    static let fieldLift = Color(hex: 0x1D1B31)
    static let panelHigh = Color(hex: 0x2B2848)
    static let shadow = Color(hex: 0x02020A)
    static let warn = Color(hex: 0xFF7A85)
    static let good = Color(hex: 0x3FE39A)
    static let goodPanel = Color(hex: 0x0E2822)
    static let tileDark = Color(hex: 0x424A74)
    static let tileLight = Color(hex: 0x8F9AC4)
    static let tin = Color(hex: 0xF2F1FA)
    static let ink = Color(hex: 0x0B0A16)
    /// The accent: the pale violet that crystal throws. The name stays from the gold it replaced.
    static let gold = Color(hex: 0xC9C1FF)
    /// Text on the accent and on the white of a primary button.
    static let onGold = Color(hex: 0x0B0A16)
    static let goldLip = Color(hex: 0xAFA5F2)
    static let copper = Color(hex: 0x8D84C9)
    static let quiet = Color(hex: 0xF2F1FA).opacity(0.74)
    static let muted = Color(hex: 0xA5A3C0)
    static let hairline = Color.white.opacity(0.10)
    static let rule = Color.white.opacity(0.16)

    /// Marcellus: names and the big moments. Never numbers in a table or notation.
    static func title(_ size: CGFloat) -> Font {
        .custom("Marcellus-Regular", size: size, relativeTo: size >= 28 ? .largeTitle : size >= 20 ? .title2 : .headline)
    }
    /// Small labels. Never under 11 pt.
    static func label(_ size: CGFloat = 12) -> Font {
        .custom(TextWeight.semibold.rawValue, size: max(11, size), relativeTo: .caption)
    }
    /// Ysabeau Office, tabular digits by default.
    static func text(_ size: CGFloat, _ weight: TextWeight = .regular) -> Font {
        .custom(weight.rawValue, size: size, relativeTo: size >= 22 ? .title3 : size >= 16 ? .body : .footnote)
    }
    enum TextWeight: String {
        case regular = "YsabeauOffice-Regular", medium = "YsabeauOffice-Medium", semibold = "YsabeauOffice-SemiBold"
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255)
    }
}
