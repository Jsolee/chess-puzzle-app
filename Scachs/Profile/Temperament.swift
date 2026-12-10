import SwiftUI

/// What kind of player your games show. It's read from the games, never asked: how you open, how fast you play,
/// how often you go for the king, how long you hold on. Each trait is scaled 0 to 1 against what club games usually show.
struct Temperament: Equatable, Sendable {
    enum Figure: String, CaseIterable, Sendable { case knight, castellan, astrologer, messenger, smith, pilgrim, squire }

    struct Traits: Equatable, Sendable {
        var attack = 0.0, solidity = 0.0, precision = 0.0, speed = 0.0, patience = 0.0, variety = 0.0
    }

    /// The raw counts behind the traits, kept for the lines that prove them.
    struct Counts: Equatable, Sendable {
        var games = 0, gambits = 0, ownMoves = 0, sharpMoves = 0, castledEarly = 0, quickLosses = 0
        var fast = 0, long = 0, longWins = 0, families = 0, reviewed = 0, accuracy = 0.0
    }

    static let gamesNeeded = 8

    let figure: Figure
    let traits: Traits
    let counts: Counts

    init(games: [ImportedGame], openings: Openings = .shared) {
        var c = Counts()
        var speed = 0.0
        var families = Set<String>()
        for game in games {
            guard let side = game.mySide, let pgn = PGN.parse(game.pgn).first, pgn.hasStandardStart, pgn.moves.count >= 10 else { continue }
            c.games += 1
            let mine = pgn.moves.enumerated().filter { ($0.offset % 2 == 0) == (side == .white) }.map(\.element.san)
            let opening = mine.prefix(15)
            c.ownMoves += opening.count
            c.sharpMoves += opening.filter { $0.contains("x") || $0.contains("+") }.count
            if mine.prefix(10).contains(where: { $0.hasPrefix("O-O") }) { c.castledEarly += 1 }
            let won = game.result == (side == .white ? "1-0" : "0-1")
            let lost = game.result == (side == .white ? "0-1" : "1-0")
            if lost && pgn.moves.count < 50 { c.quickLosses += 1 }
            if pgn.moves.count >= 80 { c.long += 1; if won { c.longWins += 1 } }
            switch game.timeClass {
            case .ultraBullet, .bullet: speed += 1; c.fast += 1
            case .blitz: speed += 0.55; c.fast += 1
            case .rapid: speed += 0.15
            default: break
            }
            if let name = openings.name(start: .start, moves: pgn.moves.map(\.move))?.name {
                families.insert(Repertoire.family(name))
                if name.contains("Gambit") && !name.hasPrefix("Queen's Gambit") { c.gambits += 1 }
            }
            if let accuracy = game.myAccuracy { c.reviewed += 1; c.accuracy += accuracy }
        }
        c.families = families.count
        if c.reviewed > 0 { c.accuracy /= Double(c.reviewed) }
        counts = c

        func unit(_ x: Double) -> Double { min(max(x, 0), 1) }
        let n = Double(max(c.games, 1))
        var t = Traits()
        // Anchored so a typical club player lands near 0.2 on each, and only a real leaning goes past 0.5.
        t.attack = 0.6 * unit((Double(c.sharpMoves) / Double(max(c.ownMoves, 1)) - 0.18) / 0.22) + 0.4 * unit(Double(c.gambits) / n / 0.35)
        t.solidity = 0.5 * unit((Double(c.castledEarly) / n - 0.55) / 0.4) + 0.5 * unit((0.2 - Double(c.quickLosses) / n) / 0.2)
        t.precision = c.reviewed >= 3 ? unit((c.accuracy - 75) / 15) : 0
        t.speed = unit((speed / n - 0.5) / 0.5)
        t.patience = 0.6 * unit((Double(c.long) / n - 0.25) / 0.35) + 0.4 * (c.long > 0 ? unit((Double(c.longWins) / Double(c.long) - 0.4) / 0.4) : 0)
        t.variety = unit((Double(c.families) / n.squareRoot() - 1.4) / 1.6)
        traits = t

        // ponytail: one figure per strongest trait; a blend ("knight with a castellan's caution") if people ask for more.
        guard c.games >= Self.gamesNeeded else { figure = .squire; return }
        let ranked: [(Figure, Double)] = [(.knight, t.attack), (.castellan, t.solidity), (.astrologer, t.precision),
                                          (.messenger, t.speed), (.smith, t.patience), (.pilgrim, t.variety)]
        figure = ranked.max { $0.1 < $1.1 }!.0
    }

    /// The figure first, then the next strongest trait, each with what in your games shows it.
    var evidence: [String] {
        guard figure != .squire else { return [] }
        let order: [(Figure, Double)] = [(.knight, traits.attack), (.castellan, traits.solidity), (.astrologer, traits.precision),
                                         (.messenger, traits.speed), (.smith, traits.patience), (.pilgrim, traits.variety)]
        let second = order.filter { $0.0 != figure && $0.1 > 0.2 }.max { $0.1 < $1.1 }?.0
        return ([figure] + (second.map { [$0] } ?? [])).compactMap(line)
    }

    private func line(_ figure: Figure) -> String? {
        let c = counts
        switch figure {
        case .knight:
            if c.gambits > 0 { return String(localized: "\(c.gambits) de \(c.games) partides obren amb un gambit.") }
            let every = Int((Double(c.ownMoves) / Double(max(c.sharpMoves, 1))).rounded())
            return String(localized: "A l'obertura, una de cada \(every) jugades teves és una captura o un escac.")
        case .castellan: return String(localized: "Enroques abans de la jugada 10 en \(c.castledEarly) de \(c.games) partides.")
        case .astrologer: return String(localized: "Precisió mitjana de \(Int(c.accuracy.rounded())) a les partides analitzades.")
        case .messenger: return String(localized: "\(c.fast) de \(c.games) partides són de bala o blitz.")
        case .smith: return String(localized: "\(c.long) de \(c.games) partides passen de la jugada 40, i en guanyes \(c.longWins).")
        case .pilgrim: return String(localized: "Has jugat \(c.families) obertures diferents en \(c.games) partides.")
        case .squire: return nil
        }
    }
}

extension Temperament.Figure {
    var name: LocalizedStringKey {
        switch self {
        case .knight: "L'atacant"
        case .castellan: "El mur"
        case .astrologer: "El calculador"
        case .messenger: "El llampec"
        case .smith: "El tenaç"
        case .pilgrim: "L'explorador"
        case .squire: "L'aprenent"
        }
    }

    var portrait: LocalizedStringKey {
        switch self {
        case .knight: "Surts a buscar el rei des de les primeres jugades. Gambits, escacs i captures: prefereixes una posició viva a una de tranquil·la."
        case .castellan: "Primer la seguretat. Enroques aviat, no regales res i esperes que l'altre s'equivoqui."
        case .astrologer: "Calcules abans de moure. Les teves jugades s'acosten a les del motor més del que és habitual."
        case .messenger: "Jugues ràpid i amb instint. Per a tu, el rellotge és part del joc."
        case .smith: "Guanyes a foc lent. Les teves partides s'allarguen, i als finals t'hi trobes bé."
        case .pilgrim: "Ho proves tot. Canvies d'obertura sovint i cap partida s'assembla a l'anterior."
        case .squire: "Encara t'estàs formant. Quan Scachs tingui unes quantes partides teves, sabrà com jugues."
        }
    }

    /// The stone that stands for the style: its piece is the one the style leans on.
    var stone: Mineral {
        switch self {
        case .knight: .emerald
        case .castellan: .sapphire
        case .astrologer: .amethyst
        case .messenger: .ruby
        case .smith: .topaz
        case .pilgrim, .squire: .aquamarine
        }
    }
}

/// The top of the profile: your stone, what kind of player that is, the six traits behind it and the figures that show it.
struct TemperamentBlock: View {
    @State private var temperament: Temperament?
    @State private var drawn = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let t = temperament {
                let stone = t.figure.stone
                HStack(alignment: .center, spacing: 14) {
                    // The piece fills only part of its square, so it is drawn larger, standing on the same line.
                    GemView(subject: .figure(stone.emblem), forged: t.figure == .squire ? 0 : 1).frame(width: 92, height: 92)
                        .scaleEffect(1.35, anchor: .bottom).padding(.top, 14)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("El teu estil").font(Theme.label(13)).foregroundStyle(Theme.muted)
                        Text(t.figure.name).font(Theme.title(28)).foregroundStyle(Theme.tin).lineLimit(1).minimumScaleFactor(0.7)
                    }
                }
                Text(t.figure.portrait).font(Theme.text(15)).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
                if t.figure == .squire {
                    Text("\(t.counts.games) de \(Temperament.gamesNeeded) partides.").font(Theme.text(15)).foregroundStyle(Theme.muted)
                    BeadProgress(count: Temperament.gamesNeeded, current: t.counts.games)
                } else {
                    traits(t.traits, stone.light)
                    ForEach(t.evidence, id: \.self) { line in
                        Label { Text(verbatim: line) } icon: { Image(systemName: "checkmark.circle.fill").foregroundStyle(stone.light) }
                            .font(Theme.text(14)).foregroundStyle(Theme.tin)
                    }
                }
            } else {
                Color.clear.frame(height: 120)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .panel(padding: 16)
        .accessibilityElement(children: .combine)
        .task {
            let games = GameLibrary.shared.games
            let read = await Task.detached(priority: .utility) { Temperament(games: games) }.value
            withAnimation(Motion.state) { temperament = read }
            withAnimation(Motion.reward.delay(0.2)) { drawn = true }
        }
    }

    private func traits(_ t: Temperament.Traits, _ colour: Color) -> some View {
        // Precision means nothing until a few games are analysed, so it stays out rather than read as zero.
        let reviewed = temperament?.counts.reviewed ?? 0
        var rows: [(LocalizedStringKey, Double)] = [("Atac", t.attack), ("Solidesa", t.solidity)]
        if reviewed >= 3 { rows.append(("Precisió", t.precision)) }
        rows += [("Velocitat", t.speed), ("Paciència", t.patience), ("Varietat", t.variety)]
        return VStack(spacing: 9) {
            ForEach(rows.indices, id: \.self) { i in
                HStack(spacing: 10) {
                    Text(rows[i].0).font(Theme.text(13)).foregroundStyle(Theme.muted).frame(width: 78, alignment: .leading)
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(.white.opacity(0.09))
                            Capsule().fill(colour).frame(width: g.size.width * (drawn ? max(0.04, rows[i].1) : 0.04))
                                .shadow(color: colour.opacity(0.8), radius: 4)
                        }
                    }
                    .frame(height: 5)
                }
                .accessibilityElement(children: .combine)
                .accessibilityValue(Text(verbatim: "\(Int(rows[i].1 * 100)) %"))
            }
        }
    }
}
