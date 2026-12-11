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
        UserDefaults.standard.removeObject(forKey: Mineral.armyKey)
        UserDefaults.standard.set(set.rawValue, forKey: key)
        NotificationCenter.default.post(name: changed, object: nil)
    }

    static let key = "pieceSet"
    /// The chosen set, as stored. Only ever written with an unlocked one.
    static var current: PieceSet { UserDefaults.standard.string(forKey: key).flatMap(PieceSet.init) ?? .crystal }
}

/// Twelve minerals, each cut into the six pieces. A figure is one of those 72; a mineral you have whole can be played with.
enum Mineral: String, CaseIterable, Identifiable {
    case aquamarine, amethyst, sapphire, emerald, ruby, topaz, rose, citrine, jade, lapis, opal, obsidian
    var id: String { rawValue }

    var name: String {
        switch self {
        case .aquamarine: String(localized: "Aiguamarina")
        case .amethyst: String(localized: "Ametista")
        case .sapphire: String(localized: "Safir")
        case .emerald: String(localized: "Maragda")
        case .ruby: String(localized: "Robí")
        case .topaz: String(localized: "Topazi")
        case .rose: String(localized: "Quars rosa")
        case .citrine: String(localized: "Citrí")
        case .jade: String(localized: "Jade")
        case .lapis: String(localized: "Lapislàtzuli")
        case .opal: String(localized: "Òpal")
        case .obsidian: String(localized: "Obsidiana")
        }
    }

    /// As it follows the name of a piece: "d'òpal".
    var of: String {
        switch self {
        case .aquamarine: String(localized: "d'aiguamarina")
        case .amethyst: String(localized: "d'ametista")
        case .sapphire: String(localized: "de safir")
        case .emerald: String(localized: "de maragda")
        case .ruby: String(localized: "de robí")
        case .topaz: String(localized: "de topazi")
        case .rose: String(localized: "de quars rosa")
        case .citrine: String(localized: "de citrí")
        case .jade: String(localized: "de jade")
        case .lapis: String(localized: "de lapislàtzuli")
        case .opal: String(localized: "d'òpal")
        case .obsidian: String(localized: "d'obsidiana")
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
        case .rose: Color(hex: 0xFF7AB0)
        case .citrine: Color(hex: 0xFFD43B)
        case .jade: Color(hex: 0x4FCB8B)
        case .lapis: Color(hex: 0x4A63F0)
        case .opal: Color(hex: 0xBFD9FF)
        case .obsidian: Color(hex: 0x9C86D8)
        }
    }

    /// The piece that stands for it where one picture has to.
    var emblem: Figure {
        let piece: PieceKind = switch self {
        case .aquamarine: .pawn
        case .amethyst: .bishop
        case .sapphire: .rook
        case .ruby: .queen
        case .topaz: .king
        default: .knight
        }
        return Figure(piece: piece, mineral: self)
    }

    // MARK: Playing with it

    static let armyKey = "army"

    /// On the Mohs scale.
    var hardness: Double {
        switch self {
        case .lapis: 5
        case .obsidian: 5.5
        case .opal: 6
        case .jade: 6.5
        case .citrine, .rose, .amethyst: 7
        case .emerald: 7.5
        case .aquamarine, .topaz: 8
        case .sapphire, .ruby: 9
        }
    }

    var isDark: Bool { [.sapphire, .lapis, .amethyst, .obsidian].contains(self) }

    /// Whether a rival's pieces of this stone can't be taken for yours: yours of the same stone, black onyx against
    /// a dark one, or the clear glass of the default whites against opal.
    func standsApart(from army: Mineral?, bottom: Side) -> Bool {
        if let army { return army != self }
        return bottom == .black ? !isDark : self != .opal
    }
    /// The whole series you are playing with, or nil for the pieces of your board.
    static var army: Mineral? { UserDefaults.standard.string(forKey: armyKey).flatMap(Mineral.init) }

    /// Your side in this mineral, on the crystal board.
    func play() {
        UserDefaults.standard.set(rawValue, forKey: Self.armyKey)
        UserDefaults.standard.set(PieceSet.crystal.rawValue, forKey: PieceSet.key)
        NotificationCenter.default.post(name: PieceSet.changed, object: nil)
    }
}

extension Mineral {
    /// Where its figures come from. Most come out of stones that any training fills; five only from one thing.
    /// The pawn of every mineral is also the prize for beating its guardian.
    enum Route {
        case stones, puzzles, analysis, friends, rush, lessons

        /// How much of it each figure takes, pawn first and king last.
        var steps: [Int] {
            switch self {
            case .stones: []
            case .puzzles: [20, 60, 120, 220, 350, 500]
            case .analysis: [2, 5, 10, 18, 28, 40]
            case .friends: [1, 2, 3, 4, 5, 6]
            case .rush: [8, 12, 16, 20, 25, 30]
            case .lessons: [5, 12, 22, 34, 50, 70]
            }
        }
    }

    var route: Route {
        switch self {
        case .sapphire: .puzzles
        case .emerald: .analysis
        case .rose: .friends
        case .ruby: .rush
        case .lapis: .lessons
        default: .stones
        }
    }

    /// What to do for the next figure you don't have, and how far along: nil for the minerals that come out of stones.
    func goal(done: Int, held: [Figure]) -> String? {
        let missing = zip(PieceKind.allCases, route.steps).filter { !held.contains(Figure(piece: $0.0, mineral: self)) }
        guard let next = missing.map(\.1).first(where: { done < $0 }) else { return nil }
        return switch route {
        case .stones: nil
        case .puzzles: String(localized: "Només amb puzzles: \(done) de \(next) resolts")
        case .analysis: String(localized: "Només analitzant: \(done) de \(next) dies")
        case .friends: String(localized: "Només convidant amics: \(done) de \(next)")
        case .rush: String(localized: "Només al contrarellotge: rècord \(done) de \(next)")
        case .lessons: String(localized: "Només amb lliçons: \(done) de \(next) fetes")
        }
    }
}

extension PieceKind {
    var pieceName: String {
        switch self {
        case .pawn: String(localized: "El peó")
        case .knight: String(localized: "El cavall")
        case .bishop: String(localized: "L'alfil")
        case .rook: String(localized: "La torre")
        case .queen: String(localized: "La dama")
        case .king: String(localized: "El rei")
        }
    }
    var artCode: String { ["p", "n", "b", "r", "q", "k"][Int(rawValue)] }
}

struct Figure: Hashable, Identifiable {
    let piece: PieceKind
    /// Its mineral; for a gem beyond the twelve, the nearest one, which lends it cave and light.
    let mineral: Mineral
    var wonder: Wonder?

    init(piece: PieceKind, mineral: Mineral) { self.piece = piece; self.mineral = mineral }
    init(piece: PieceKind, wonder: Wonder) { self.piece = piece; mineral = wonder.base; self.wonder = wonder }
    /// From the stored code, "n-jade", or "n~-202701" for a gem beyond the twelve.
    init?(code: String) {
        let special = code.split(separator: "~")
        if special.count == 2 {
            guard let piece = PieceKind.allCases.first(where: { $0.artCode == special[0] }), let seed = Int(special[1]), seed != 0 else { return nil }
            self.init(piece: piece, wonder: Wonder(seed: seed))
            return
        }
        let parts = code.split(separator: "-")
        guard parts.count == 2, let piece = PieceKind.allCases.first(where: { $0.artCode == parts[0] }), let mineral = Mineral(rawValue: String(parts[1])) else { return nil }
        self.init(piece: piece, mineral: mineral)
    }
    var code: String { wonder.map { "\(piece.artCode)~\($0.seed)" } ?? "\(piece.artCode)-\(mineral.rawValue)" }
    var id: String { code }
    var light: Color { wonder?.light ?? mineral.light }

    var title: String {
        if let wonder { return "\(piece.pieceName) · \(wonder.name)" }
        return switch piece {
        case .pawn: String(localized: "El peó \(mineral.of)")
        case .knight: String(localized: "El cavall \(mineral.of)")
        case .bishop: String(localized: "L'alfil \(mineral.of)")
        case .rook: String(localized: "La torre \(mineral.of)")
        case .queen: String(localized: "La dama \(mineral.of)")
        case .king: String(localized: "El rei \(mineral.of)")
        }
    }
}

/// The rules of cutting: points fill a rough stone, a full stone is cut into a figure you don't have.
enum Cutting {
    /// Points it takes to have earned `stones`: the first three come quickly, then one every four.
    static func points(for stones: Int) -> Int { stones <= 3 ? stones * (stones + 1) / 2 : 6 + 4 * (stones - 3) }
    static func stones(at points: Int) -> Int {
        var n = 0
        while self.points(for: n + 1) <= points { n += 1 }
        return n
    }

    static func count(_ mineral: Mineral, in owned: [Figure]) -> Int { owned.filter { $0.mineral == mineral && $0.wonder == nil }.count }
    static func isComplete(_ mineral: Mineral, in owned: [Figure]) -> Bool { count(mineral, in: owned) == 6 }

    /// The two stones on offer: the series closest to whole first, then new ones. Only minerals that come in stones.
    static func offer(_ owned: [Figure]) -> [Mineral] {
        let stones = Mineral.allCases.filter { $0.route == .stones }
        let open = stones.enumerated().filter { (1..<6).contains(count($0.element, in: owned)) }
            .sorted { (count($1.element, in: owned), $0.offset) < (count($0.element, in: owned), $1.offset) }.map(\.element)
        return Array((open + stones.filter { count($0, in: owned) == 0 }).prefix(2))
    }

    /// What a stone of `mineral` holds. Settled before it is cut, so leaving and coming back can't reroll it; the king comes last.
    static func inside(_ mineral: Mineral, owned: [Figure], seed: Int) -> Figure? {
        var missing = PieceKind.allCases.filter { !owned.contains(Figure(piece: $0, mineral: mineral)) }
        if missing.count > 1 { missing.removeAll { $0 == .king } }
        guard !missing.isEmpty else { return nil }
        let index = Mineral.allCases.firstIndex(of: mineral) ?? 0
        return Figure(piece: missing[abs(seed &* 31 &+ index &* 7 &+ owned.count) % missing.count], mineral: mineral)
    }

    /// The six figures of before, earned by days trained, so nothing already won is lost.
    static func legacy(trained: Int) -> [Figure] {
        zip([3, 7, 14, 30, 50, 64], [Mineral.aquamarine, .amethyst, .sapphire, .emerald, .ruby, .topaz])
            .filter { trained >= $0.0 }.map { $0.1.emblem }
    }
}
