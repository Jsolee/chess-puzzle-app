import SwiftUI

/// One opening family and how your games in it have gone.
struct OpeningRecord: Identifiable, Equatable {
    var name: String
    var family: OpeningFamily
    var wins = 0, draws = 0, losses = 0

    var id: String { name }
    var games: Int { wins + draws + losses }
    var score: Double { games == 0 ? 0 : (Double(wins) + Double(draws) / 2) / Double(games) }
    /// Enough games to mean something, and most of them lost. Few games prove nothing, however they went.
    var struggles: Bool { games >= Repertoire.struggleGames && score < Repertoire.struggleScore }
}

enum OpeningFamily: String, CaseIterable { case kingPawn, queenPawn, flank }

enum Repertoire {
    static let struggleGames = 3
    static let struggleScore = 0.35

    /// The main openings of each first move, listed even before you've tried them.
    private static let known: [OpeningFamily: [String]] = [
        .kingPawn: ["Sicilian Defense", "French Defense", "Caro-Kann Defense", "Italian Game", "Ruy Lopez", "Scandinavian Defense", "Pirc Defense", "Alekhine Defense", "Scotch Game", "Russian Game", "King's Gambit", "Vienna Game"],
        .queenPawn: ["Queen's Gambit Declined", "Queen's Gambit Accepted", "Slav Defense", "King's Indian Defense", "Nimzo-Indian Defense", "Queen's Indian Defense", "Grünfeld Defense", "Dutch Defense", "London System", "Benoni Defense", "Catalan Opening"],
        .flank: ["English Opening", "Réti Opening", "Bird Opening", "King's Indian Attack", "Nimzo-Larsen Attack"],
    ]

    static func family(_ name: String) -> String {
        let family = String(name.split(separator: ":").first ?? Substring(name)).trimmingCharacters(in: .whitespaces)
        return family.hasPrefix("King's Gambit") ? "King's Gambit" : family
    }

    static func group(firstMove: String?) -> OpeningFamily {
        switch firstMove {
        case "e2e4": .kingPawn
        case "d2d4": .queenPawn
        default: .flank
        }
    }

    /// Every family you've played with this colour, plus the known ones you haven't, in a stable order.
    static func records(games: [ImportedGame], side: Side, openings: Openings = .shared) -> [OpeningRecord] {
        var records: [String: OpeningRecord] = [:]
        for (group, names) in known { for name in names { records[name] = OpeningRecord(name: name, family: group) } }
        for game in games where game.mySide == side {
            let facts = FactsCache.shared.of(game, openings: openings)
            guard facts.standard, let first = facts.first, let opening = facts.opening else { continue }
            let name = family(opening)
            var record = records[name] ?? OpeningRecord(name: name, family: group(firstMove: first))
            switch (game.result, side) {
            case ("1-0", .white), ("0-1", .black): record.wins += 1
            case ("1/2-1/2", _): record.draws += 1
            case ("*", _): break
            default: record.losses += 1
            }
            records[name] = record
        }
        return records.values.sorted { $0.name < $1.name }
    }
}

/// Your openings with each colour: the one that serves you, the one that costs you, and all of them with their results.
struct OpeningsRecordView: View {
    @State private var side: Side = .white
    @State private var records: [OpeningRecord] = []
    @State private var drawn = false
    @State private var loaded = false
    @State private var open: OpeningRef?

    var body: some View {
        let played = records.filter { $0.games > 0 }.sorted { ($0.games, $1.name) > ($1.games, $0.name) }
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                SectionPicker(items: [("Blanques", Side.white), ("Negres", Side.black)], selection: $side)
                if !played.isEmpty {
                    total(played)
                    highlights(played)
                    ForEach(OpeningFamily.allCases, id: \.self) { family in
                        let rows = played.filter { $0.family == family }
                        if !rows.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                SectionTitle(title(family))
                                VStack(spacing: 0) {
                                    ForEach(rows) { record in
                                        Button { open = OpeningRef(name: record.name, side: side) } label: { row(record).contentShape(Rectangle()) }.buttonStyle(.plain)
                                    }
                                }
                                .padding(.horizontal, 14).glassCard()
                            }
                        }
                    }
                } else if loaded {
                    Text("Quan tinguis partides amb aquest color, sortiran aquí.").font(Theme.text(16)).foregroundStyle(Theme.quiet)
                } else {
                    ProgressView().tint(Theme.tin).frame(maxWidth: .infinity)
                }
                let untried = records.filter { $0.games == 0 }
                if loaded && !untried.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        SectionTitle("Per provar")
                        Text(verbatim: untried.map { OpeningNames.local($0.name) }.joined(separator: " · "))
                            .font(Theme.text(14)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(16)
        }
        .sheet(item: $open) { OpeningPage(opening: $0).presentationDragIndicator(.visible) }
        .task(id: side) {
            let games = GameLibrary.shared.games, side = side
            drawn = false
            let fresh = await Task.detached(priority: .userInitiated) {
                defer { FactsCache.shared.keep() }
                return Repertoire.records(games: games, side: side)
            }.value
            guard !Task.isCancelled else { return }
            records = fresh
            loaded = true
            withAnimation(Motion.reward.delay(0.1)) { drawn = true }
        }
    }

    private func total(_ played: [OpeningRecord]) -> some View {
        let wins = played.reduce(0) { $0 + $1.wins }, draws = played.reduce(0) { $0 + $1.draws }, losses = played.reduce(0) { $0 + $1.losses }
        let games = wins + draws + losses
        return VStack(spacing: 10) {
            HStack(spacing: 0) {
                figure("\(games)", Text("Partides"), Theme.tin)
                figure("\(wins)", Text("Guanyades"), Theme.good)
                figure("\(draws)", Text("Taules"), Theme.muted)
                figure("\(losses)", Text("Perdudes"), Theme.warn)
            }
            results(wins, draws, losses).frame(height: 8)
        }
        .padding(14).glassCard()
    }

    private func figure(_ value: String, _ label: Text, _ colour: Color) -> some View {
        VStack(spacing: 2) {
            Text(verbatim: value).font(Theme.title(28)).foregroundStyle(colour).contentTransition(.numericText())
            label.font(Theme.label(12)).foregroundStyle(Theme.muted).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    /// Won, drawn and lost as one bar.
    private func results(_ wins: Int, _ draws: Int, _ losses: Int) -> some View {
        GeometryReader { g in
            let games = CGFloat(max(wins + draws + losses, 1)), width = g.size.width * (drawn ? 1 : 0.05)
            HStack(spacing: 2) {
                if wins > 0 { Capsule().fill(Theme.good).frame(width: width * CGFloat(wins) / games) }
                if draws > 0 { Capsule().fill(Color.white.opacity(0.28)).frame(width: width * CGFloat(draws) / games) }
                if losses > 0 { Capsule().fill(Theme.warn).frame(width: width * CGFloat(losses) / games) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityHidden(true)
    }

    /// The best and the worst among those played enough to mean something.
    @ViewBuilder private func highlights(_ played: [OpeningRecord]) -> some View {
        let enough = played.filter { $0.games >= Repertoire.struggleGames }
        if let best = enough.max(by: { $0.score < $1.score }), let worst = enough.min(by: { $0.score < $1.score }), best.name != worst.name {
            HStack(alignment: .top, spacing: 10) {
                highlight(best, Text("La que millor et va"), .emerald)
                highlight(worst, Text("La que més et costa"), .ruby)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func highlight(_ record: OpeningRecord, _ label: Text, _ stone: Mineral) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Crystal(stone: stone, state: .mastered).frame(width: 64)
            label.font(Theme.label(12)).foregroundStyle(Theme.muted)
            Text(verbatim: OpeningNames.local(record.name)).font(Theme.title(17)).foregroundStyle(Theme.tin).lineLimit(2).minimumScaleFactor(0.8)
            Text(verbatim: percent(record.score)).font(Theme.title(24)).foregroundStyle(stone.light)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(14).glassCard(tint: stone.light)
        .accessibilityElement(children: .combine)
    }

    private func row(_ record: OpeningRecord) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: OpeningNames.local(record.name)).font(Theme.text(16, .semibold)).foregroundStyle(Theme.tin).lineLimit(1).minimumScaleFactor(0.75)
                Spacer(minLength: 8)
                Text(verbatim: percent(record.score)).font(Theme.title(17))
                    .foregroundStyle(record.struggles ? Theme.warn : record.score >= 0.6 ? Theme.good : Theme.tin)
            }
            results(record.wins, record.draws, record.losses).frame(height: 5)
            Text("\(record.games) partides. Guanyades: \(record.wins). Taules: \(record.draws). Perdudes: \(record.losses).")
                .font(Theme.text(12)).foregroundStyle(Theme.muted)
        }
        .padding(.vertical, 11)
        .accessibilityElement(children: .combine)
    }

    private func percent(_ score: Double) -> String { score.formatted(.percent.precision(.fractionLength(0))) }

    private func title(_ family: OpeningFamily) -> LocalizedStringKey {
        switch family { case .kingPawn: "Peó de rei"; case .queenPawn: "Peó de dama"; case .flank: "Flancs" }
    }
}
