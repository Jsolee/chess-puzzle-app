import SwiftUI
import simd

/// What a stone is made of, as the shader takes it: absorption colour and density, glow and its strength, refraction,
/// kind of stone, and the second colour of the two-coloured kinds.
struct GemMatter: Sendable {
    var absorb: SIMD4<Float>
    var glow: SIMD4<Float>
    var ior: Float
    var kind: Float
    var second: SIMD4<Float> = .zero
}

/// A gem beyond the twelve minerals: the month's own, or a find. Everything about it comes from its number, so nothing
/// is stored or downloaded, and there is no last one.
struct Wonder: Hashable, Sendable {
    /// Below zero, a month's gem, as -(year × 100 + month). Above, a find, by the order it turned up.
    let seed: Int

    static func month(of date: Date = Date(), calendar: Calendar = Calendar(identifier: .gregorian)) -> Wonder {
        let c = calendar.dateComponents([.year, .month], from: date)
        return Wonder(seed: -((c.year ?? 2026) * 100 + (c.month ?? 1)))
    }

    var isMonthly: Bool { seed < 0 }
    private var yearMonth: (year: Int, month: Int) { (-seed / 100, max(1, min(12, -seed % 100))) }

    /// How its two colours are laid out.
    enum Pattern: Int, CaseIterable, Sendable {
        case split = 5, shifting = 6, starry = 7, banded = 8, aurora = 9

        var rarity: LocalizedStringResource {
            switch self {
            case .split: "Comuna"
            case .shifting, .banded: "Rara"
            case .starry: "Èpica"
            case .aurora: "Llegendària"
            }
        }
        var word: String {
            switch self {
            case .split: String(localized: "Bicolor")
            case .shifting: String(localized: "Canviant")
            case .starry: String(localized: "Estrellada")
            case .banded: String(localized: "Veteada")
            case .aurora: String(localized: "Aurora")
            }
        }
    }

    /// The colours gems are mixed from, with the classic mineral nearest each, which lends it its cave.
    enum Tint: Int, CaseIterable, Sendable {
        case coral, scarlet, rose, magenta, violet, indigo, cobalt, sky, teal, mint, leaf, lime, gold, honey, ember, silver, ice, night

        var rgb: SIMD3<Float> {
            switch self {
            case .coral: [1.00, 0.42, 0.32]
            case .scarlet: [0.95, 0.06, 0.14]
            case .rose: [1.00, 0.48, 0.68]
            case .magenta: [0.92, 0.10, 0.62]
            case .violet: [0.52, 0.18, 0.95]
            case .indigo: [0.22, 0.16, 0.85]
            case .cobalt: [0.05, 0.30, 0.95]
            case .sky: [0.25, 0.70, 1.00]
            case .teal: [0.02, 0.72, 0.70]
            case .mint: [0.35, 0.95, 0.66]
            case .leaf: [0.04, 0.62, 0.20]
            case .lime: [0.62, 0.95, 0.12]
            case .gold: [1.00, 0.80, 0.14]
            case .honey: [1.00, 0.56, 0.06]
            case .ember: [0.78, 0.22, 0.02]
            case .silver: [0.78, 0.82, 0.92]
            case .ice: [0.82, 0.95, 1.00]
            case .night: [0.09, 0.08, 0.20]
            }
        }
        var mineral: Mineral {
            switch self {
            case .coral, .scarlet, .ember: .ruby
            case .rose, .magenta: .rose
            case .violet, .indigo: .amethyst
            case .cobalt: .sapphire
            case .sky, .teal, .ice: .aquamarine
            case .mint, .leaf: .emerald
            case .lime, .gold: .citrine
            case .honey: .topaz
            case .silver: .opal
            case .night: .obsidian
            }
        }
        var name: String {
            switch self {
            case .coral: String(localized: "corall")
            case .scarlet: String(localized: "escarlata")
            case .rose: String(localized: "rosa")
            case .magenta: String(localized: "magenta")
            case .violet: String(localized: "violeta")
            case .indigo: String(localized: "anyil")
            case .cobalt: String(localized: "cobalt")
            case .sky: String(localized: "cel")
            case .teal: String(localized: "turquesa")
            case .mint: String(localized: "menta")
            case .leaf: String(localized: "fulla")
            case .lime: String(localized: "llima")
            case .gold: String(localized: "or")
            case .honey: String(localized: "mel")
            case .ember: String(localized: "brasa")
            case .silver: String(localized: "argent")
            case .ice: String(localized: "gel")
            case .night: String(localized: "nit")
            }
        }
    }

    /// The twelve gems of a year, one a month.
    private static let calendarOfGems: [(Pattern, Tint, Tint)] = [
        (.shifting, .teal, .magenta), (.split, .violet, .gold), (.split, .leaf, .rose), (.aurora, .ice, .cobalt),
        (.banded, .leaf, .mint), (.starry, .honey, .gold), (.aurora, .teal, .violet), (.banded, .honey, .ember),
        (.split, .cobalt, .teal), (.aurora, .honey, .magenta), (.starry, .night, .silver), (.starry, .indigo, .sky),
    ]

    var look: (pattern: Pattern, first: Tint, second: Tint) {
        if isMonthly {
            let (year, month) = yearMonth
            let base = Self.calendarOfGems[month - 1]
            // Each later year turns the colours round, so no month repeats itself.
            let turn = max(0, year - 2026) * 5, n = Tint.allCases.count
            return (base.0, Tint.allCases[(base.1.rawValue + turn) % n], Tint.allCases[(base.2.rawValue + turn) % n])
        }
        var h = UInt64(bitPattern: Int64(seed)) &* 0x9E37_79B9_7F4A_7C15
        func roll(_ n: Int) -> Int {
            h ^= h >> 29; h = h &* 0xBF58_476D_1CE4_E5B9; h ^= h >> 32
            return Int(h % UInt64(n))
        }
        // Plain ones are the common ones.
        let patterns: [Pattern] = [.split, .split, .split, .split, .split, .shifting, .shifting, .banded, .banded, .starry, .starry, .aurora]
        let pattern = patterns[roll(patterns.count)]
        let n = Tint.allCases.count
        let first = roll(n)
        // Far enough round the wheel that the two are told apart.
        return (pattern, Tint.allCases[first], Tint.allCases[(first + 5 + roll(n - 9)) % n])
    }

    var name: String {
        if isMonthly {
            let (year, month) = yearMonth
            let names = [String(localized: "Alexandrita"), String(localized: "Ametrina"), String(localized: "Turmalina síndria"), String(localized: "Pedra de lluna"),
                         String(localized: "Malaquita"), String(localized: "Pedra de sol"), String(localized: "Cristall d'aurora"), String(localized: "Ambre"),
                         String(localized: "Cianita"), String(localized: "Òpal de foc"), String(localized: "Ònix estrellat"), String(localized: "Gel de nit")]
            return year > 2026 ? "\(names[month - 1]) \(year)" : names[month - 1]
        }
        let look = look
        return "\(look.pattern.word) \(look.first.name) · \(look.second.name)"
    }

    var base: Mineral { look.first.mineral }
    var light: Color {
        let c = look.first == .night ? look.second.rgb : look.first.rgb
        return Color(red: Double(min(1, c.x * 0.8 + 0.2)), green: Double(min(1, c.y * 0.8 + 0.2)), blue: Double(min(1, c.z * 0.8 + 0.2)))
    }

    var matter: GemMatter {
        let look = look, a = look.first.rgb, b = look.second.rgb
        let dark = look.first == .night
        return GemMatter(absorb: SIMD4(a, dark ? 1.9 : 1.05), glow: SIMD4(a, dark ? 0.08 : 0.17), ior: 1.68, kind: Float(look.pattern.rawValue),
                         second: SIMD4(b, 1))
    }
}
