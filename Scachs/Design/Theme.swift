import SwiftUI

/// A cave at night: neutral black, glass for what you press, and the colour only from the stones.
enum Theme {
    /// The ground every screen sits on. The cave renders fade into exactly this.
    static let field = Color(hex: 0x030306)
    static let fieldDeep = Color(hex: 0x000001)
    /// Cards, then the raised level inside them (selected chips, tracks).
    static let panel = Color(hex: 0x101116)
    static let fieldLift = Color(hex: 0x181A21)
    static let panelHigh = Color(hex: 0x252833)
    static let shadow = Color(hex: 0x000000)
    static let warn = Color(hex: 0xFF7A85)
    static let good = Color(hex: 0x3FE39A)
    static let goodPanel = Color(hex: 0x0C241D)
    static let tileDark = Color(hex: 0x424A74)
    static let tileLight = Color(hex: 0x8F9AC4)
    static let tin = Color(hex: 0xF4F6FA)
    static let ink = Color(hex: 0x08090D)
    /// The accent: ice. The name stays from the gold it replaced.
    static let gold = Color(hex: 0xBBD3F5)
    /// Text on the accent and on the white of a primary button.
    static let onGold = Color(hex: 0x08090D)
    static let goldLip = Color(hex: 0x9DBBE6)
    static let copper = Color(hex: 0x7F93B8)
    static let quiet = Color(hex: 0xF4F6FA).opacity(0.74)
    static let muted = Color(hex: 0x9AA1B1)
    static let hairline = Color.white.opacity(0.10)
    static let rule = Color.white.opacity(0.16)

    /// Names and the big moments: the system face, heavy and tight. Sizes up to 34 follow Dynamic Type.
    static func title(_ size: CGFloat) -> Font {
        size > 34 ? .system(size: size, weight: .bold) : .system(style(size)).weight(.bold)
    }
    /// Small labels. Never under 11 pt.
    static func label(_ size: CGFloat = 12) -> Font { .system(style(max(11, size))).weight(.semibold) }
    /// The system face with tabular digits.
    static func text(_ size: CGFloat, _ weight: TextWeight = .regular) -> Font {
        (size > 34 ? Font.system(size: size) : .system(style(size))).weight(weight.value).monospacedDigit()
    }
    enum TextWeight {
        case regular, medium, semibold
        var value: Font.Weight { switch self { case .regular: .regular; case .medium: .medium; case .semibold: .semibold } }
    }

    /// The system text style nearest a size, so every size still grows with the reader's setting.
    private static func style(_ size: CGFloat) -> Font.TextStyle {
        switch size {
        case ..<11.5: .caption2
        case ..<12.5: .caption
        case ..<14: .footnote
        case ..<15.5: .subheadline
        case ..<16.5: .callout
        case ..<19: .body
        case ..<21: .title3
        case ..<25: .title2
        case ..<31: .title
        default: .largeTitle
        }
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255)
    }
}
