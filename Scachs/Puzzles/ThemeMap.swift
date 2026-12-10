import SwiftUI

/// Every puzzle theme, in five groups. A theme starts as bare rock, grows a first crystal once you've tried it,
/// and the whole cluster once you do better there than your rating expects.
enum ThemeMap {
    struct Group {
        let name: LocalizedStringResource
        /// The colour of its crystals, by the stone's name.
        let stone: Mineral
        /// theme, how advanced it is (0 first to meet, 1 last)
        let themes: [(String, Double)]
    }

    static let groups: [Group] = [
        Group(name: "Mats", stone: .ruby, themes: [("mate", 0.18), ("backRankMate", 0.22), ("cornerMate", 0.34), ("smotheredMate", 0.4), ("arabianMate", 0.46), ("hookMate", 0.54), ("operaMate", 0.6),
                                                   ("doubleBishopMate", 0.66), ("bodenMate", 0.72), ("anastasiaMate", 0.8), ("epauletteMate", 0.86), ("pillsburysMate", 0.94)]),
        Group(name: "Tàctica", stone: .sapphire, themes: [("hangingPiece", 0.04), ("fork", 0.08), ("pin", 0.12), ("skewer", 0.2), ("discoveredAttack", 0.26), ("doubleCheck", 0.3), ("trappedPiece", 0.34),
                                                          ("attraction", 0.42), ("deflection", 0.46), ("capturingDefender", 0.5), ("intermezzo", 0.58), ("xRayAttack", 0.64), ("clearance", 0.7), ("interference", 0.78)]),
        Group(name: "Mig joc", stone: .emerald, themes: [("attackingF2F7", 0.16), ("exposedKing", 0.24), ("kingsideAttack", 0.32), ("sacrifice", 0.4), ("advancedPawn", 0.48), ("queensideAttack", 0.56),
                                                         ("defensiveMove", 0.66), ("quietMove", 0.76)]),
        Group(name: "Obertura", stone: .topaz, themes: [("opening", 0.02), ("master", 0.3), ("masterVsMaster", 0.5)]),
        Group(name: "Finals", stone: .amethyst, themes: [("pawnEndgame", 0.3), ("promotion", 0.26), ("rookEndgame", 0.44), ("queenRookEndgame", 0.62),
                                                         ("bishopEndgame", 0.5), ("knightEndgame", 0.56), ("queenEndgame", 0.68), ("zugzwang", 0.74)]),
    ]

    static var themes: [String] { groups.flatMap { $0.themes.map(\.0) } }
    static func group(of theme: String) -> Group { groups.first { g in g.themes.contains { $0.0 == theme } } ?? groups[0] }

    // MARK: Where you stand

    enum State: Int { case untried, started, mastered }

    /// What is known about one theme, from your attempts on it.
    struct Standing {
        var tried = 0, solved = 0, blind = 0
        var expected = 0.0, got = 0.0
        var edge: Double { blind > 0 ? (got - expected) / Double(blind) : 0 }
        /// Three puzzles start a theme; a dozen blind ones, done better than your rating expects, master it.
        var state: State { blind >= ThemeMap.masteredAfter && edge >= 0.05 ? .mastered : tried >= 3 ? .started : .untried }
        var towardsMastered: Int { state == .mastered ? 10 : min(9, blind * 10 / ThemeMap.masteredAfter) }
    }
    static let masteredAfter = 12

    static func standings(_ attempts: [Attempt]) -> [String: Standing] {
        let wanted = Set(themes)
        var out: [String: Standing] = [:]
        for a in attempts {
            let p = 1 / (1 + exp((Double(a.puzzleRating) - a.ratingBefore) / 173.72))
            for t in a.themes where wanted.contains(t) {
                var s = out[t] ?? Standing()
                s.tried += 1
                if a.solved { s.solved += 1 }
                if a.context == .blind && !a.hinted { s.blind += 1; s.expected += p; s.got += a.solved ? 1 : 0 }
                out[t] = s
            }
        }
        return out
    }

    /// Mastery stays once reached, so a bad week never takes a theme back.
    static func states(_ standings: [String: Standing], mastered: Set<String>) -> [String: State] {
        Dictionary(uniqueKeysWithValues: themes.map { t in (t, mastered.contains(t) ? .mastered : standings[t]?.state ?? .untried) })
    }

    /// Where to go next: the started theme closest to mastery, or else the most basic one still untouched.
    static func target(_ states: [String: State], _ standings: [String: Standing]) -> String? {
        let all = groups.flatMap(\.themes)
        let started = all.filter { states[$0.0] == .started }
        if let near = started.max(by: { (standings[$0.0]?.towardsMastered ?? 0, -$0.1) < (standings[$1.0]?.towardsMastered ?? 0, -$1.1) }) { return near.0 }
        return all.filter { states[$0.0] == .untried }.min { $0.1 < $1.1 }?.0
    }

    /// How many mastered themes each level asks for.
    static let levels = [0, 3, 8, 18, 36]
    static func level(mastered: Int) -> Int { levels.lastIndex { mastered >= $0 } ?? 0 }
}
