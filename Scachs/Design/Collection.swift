import SwiftUI

/// The boards you can play on. Crystal and ceramic are yours from the start; wood and marble are earned by analysing your games.
enum PieceSet: String, CaseIterable, Identifiable {
    case crystal, ceramic, wood, marble
    var id: String { rawValue }

    /// The analysis streak that unlocks it; like every streak here, one day off doesn't break it. Once reached it stays yours, whatever the streak does next.
    var streakNeeded: Int {
        switch self {
        case .crystal, .ceramic: 0
        case .wood: 3
        case .marble: 10
        }
    }

    var name: String {
        switch self {
        case .crystal: String(localized: "Cristall")
        case .ceramic: String(localized: "Ceràmica")
        case .wood: String(localized: "Fusta")
        case .marble: String(localized: "Marbre")
        }
    }

    func isUnlocked(bestStreak: Int) -> Bool { bestStreak >= streakNeeded }

    /// The shader's number for it.
    var style: Float { switch self { case .crystal: 1; case .wood: 2; case .marble: 3; case .ceramic: 4 } }

    /// The colour of moves and marks on its squares, linear.
    var accent: SIMD3<Float> {
        switch self {
        case .ceramic: SIMD3(0.16, 0.46, 0.95)
        case .crystal: SIMD3(0.05, 0.72, 0.36)
        case .wood: SIMD3(0.95, 0.70, 0.08)
        case .marble: SIMD3(0.95, 0.62, 0.05)
        }
    }

    /// Its light and dark squares, for what is drawn over or beside the board.
    var squares: (light: Color, dark: Color) {
        switch self {
        case .ceramic: (Color(hex: 0xC5CAD5), Color(hex: 0x6A7386))
        case .crystal: (Color(hex: 0x7A83B0), Color(hex: 0x313860))
        case .wood: (Color(hex: 0xA8814F), Color(hex: 0x66432E))
        case .marble: (Color(hex: 0xAAA6A0), Color(hex: 0x2F5F52))
        }
    }

    /// The image of one of its pieces, as named in the bundle. `code` is colour and piece, like "wn".
    func image(_ code: String) -> String { "set-\(rawValue)-\(code)" }

    static let changed = Notification.Name("PieceSet.changed")
    static func choose(_ set: PieceSet) {
        UserDefaults.standard.set(set.rawValue, forKey: key)
        NotificationCenter.default.post(name: changed, object: nil)
    }

    static let key = "pieceSet"
    /// The chosen set, as stored. Only ever written with an unlocked one.
    static var current: PieceSet { UserDefaults.standard.string(forKey: key).flatMap(PieceSet.init) ?? .crystal }
}

/// The six stones, one per piece, earned by days on which you trained. They are never lost.
enum Gem: String, CaseIterable, Identifiable {
    case aquamarine, amethyst, sapphire, emerald, ruby, topaz
    var id: String { rawValue }

    var day: Int {
        switch self {
        case .aquamarine: 3
        case .amethyst: 7
        case .sapphire: 14
        case .emerald: 30
        case .ruby: 50
        case .topaz: 64
        }
    }

    var piece: PieceKind {
        switch self {
        case .aquamarine: .pawn
        case .amethyst: .bishop
        case .sapphire: .rook
        case .emerald: .knight
        case .ruby: .queen
        case .topaz: .king
        }
    }

    /// The name of its render in Resources/Gems.
    var asset: String { ["p", "n", "b", "r", "q", "k"][Int(piece.rawValue)] + "-" + rawValue }

    var name: String {
        switch self {
        case .aquamarine: String(localized: "Aiguamarina")
        case .amethyst: String(localized: "Ametista")
        case .sapphire: String(localized: "Safir")
        case .emerald: String(localized: "Maragda")
        case .ruby: String(localized: "Robí")
        case .topaz: String(localized: "Topazi")
        }
    }

    /// The renders of this stone: `gem-<piece>-<stone>-00…47`.
    /// How far up its render the colour reaches: from the foot of the piece towards its head, not the edge of the picture.
    func level(_ forged: Double) -> Double {
        let height: Double = [1.66, 2.0, 2.22, 1.72, 2.38, 2.74][Int(piece.rawValue)]
        let foot = 0.052, head = (height + 0.16) / 3.04
        return foot + (head - foot) * forged
    }

    var art: String { "gem-\(["p", "n", "b", "r", "q", "k"][Int(piece.rawValue)])-\(rawValue)" }

    var title: String {
        switch self {
        case .aquamarine: String(localized: "El peó d'aiguamarina")
        case .amethyst: String(localized: "L'alfil d'ametista")
        case .sapphire: String(localized: "La torre de safir")
        case .emerald: String(localized: "El cavall de maragda")
        case .ruby: String(localized: "La dama de robí")
        case .topaz: String(localized: "El rei de topazi")
        }
    }

    var light: Color {
        switch self {
        case .aquamarine: Color(hex: 0x35C9EE)
        case .amethyst: Color(hex: 0x9B4DFF)
        case .sapphire: Color(hex: 0x2F6BFF)
        case .emerald: Color(hex: 0x17D97C)
        case .ruby: Color(hex: 0xFF2D55)
        case .topaz: Color(hex: 0xFFAB2E)
        }
    }

    static func isEarned(_ g: Gem, days: Int) -> Bool { days >= g.day }
    /// The one being forged: the first not yet earned. Nil once the six are yours.
    static func next(days: Int) -> Gem? { allCases.first { $0.day > days } }

    /// How far the forging of `next` has got, counted from the stone before it.
    static func forge(days: Int) -> Double {
        guard let g = next(days: days) else { return 1 }
        let from = allCases.last { $0.day <= days }?.day ?? 0
        return Double(days - from) / Double(g.day - from)
    }
}
