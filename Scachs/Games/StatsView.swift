import SwiftUI
import Charts

/// Everything your games add up to. Read from what each game says of itself, so thousands take no time.
struct GameStats: Equatable, Sendable {
    struct Score: Equatable, Sendable {
        var wins = 0, draws = 0, losses = 0
        var games: Int { wins + draws + losses }
        var rate: Double { games == 0 ? 0 : (Double(wins) + Double(draws) / 2) / Double(games) }
        mutating func add(_ result: Bool?) {
            switch result {
            case true?: wins += 1
            case false?: losses += 1
            default: draws += 1
            }
        }
    }
    struct Point: Equatable, Sendable, Identifiable { var date: Date; var value: Double; var id: Date { date } }
    enum Hour: Int, CaseIterable, Sendable { case morning, afternoon, evening, night }
    enum Strength: Int, CaseIterable, Sendable { case weaker, even, stronger }

    var all = Score(), white = Score(), black = Score()
    var wonBy: [Termination: Int] = [:], lostBy: [Termination: Int] = [:]
    var hours: [Hour: Score] = [:]
    var against: [Strength: Score] = [:]
    /// Your rating after each game of the pace most played, thinned to what a chart can show.
    var rating: [Point] = []
    var best: Int?
    /// Average accuracy by month, from this app's reviews or, failing that, the site's.
    var accuracy: [Point] = []
    var from: Date?

    /// `games` newest first, as the library keeps them.
    init(games: [ImportedGame], pace: TimeClass? = nil, calendar: Calendar = .current) {
        let mine = games.filter { $0.mySide != nil && $0.result != "*" && $0.source != .guardian && (pace == nil || $0.timeClass == pace) }
        // Ratings of different paces or sites are different scales, so the curve is of one only.
        let curve = Dictionary(grouping: mine, by: { "\($0.source.rawValue).\($0.timeClass.rawValue)" }).values.max { $0.count < $1.count } ?? []
        var months: [Date: (sum: Double, n: Int)] = [:]
        for game in mine {
            guard let side = game.mySide else { continue }
            let result: Bool? = game.result == "1/2-1/2" ? nil : (game.result == "1-0") == (side == .white)
            all.add(result)
            if side == .white { white.add(result) } else { black.add(result) }
            if result == true { wonBy[game.termination, default: 0] += 1 }
            if result == false { lostBy[game.termination, default: 0] += 1 }
            let hour = calendar.component(.hour, from: game.date)
            hours[hour < 6 ? .night : hour < 13 ? .morning : hour < 20 ? .afternoon : .evening, default: Score()].add(result)
            let own = side == .white ? game.whiteRating : game.blackRating, other = side == .white ? game.blackRating : game.whiteRating
            if let own, let other {
                against[other > own + 50 ? .stronger : other < own - 50 ? .weaker : .even, default: Score()].add(result)
            }
            if let accuracy = game.myAccuracy ?? (side == .white ? game.whiteAccuracy : game.blackAccuracy),
               let month = calendar.dateInterval(of: .month, for: game.date)?.start {
                months[month, default: (0, 0)].sum += accuracy
                months[month, default: (0, 0)].n += 1
            }
        }
        let rated: [Point] = curve.reversed().compactMap { game in
            (game.mySide == .white ? game.whiteRating : game.blackRating).map { Point(date: game.date, value: Double($0)) }
        }
        best = rated.map { Int($0.value) }.max()
        let step = max(1, rated.count / 160)
        rating = rated.enumerated().filter { $0.offset % step == 0 || $0.offset == rated.count - 1 }.map(\.element)
        accuracy = months.map { Point(date: $0.key, value: $0.value.sum / Double($0.value.n)) }.sorted { $0.date < $1.date }
        from = mine.last?.date
    }
}

struct StatsView: View {
    @Environment(\.dismiss) private var dismiss
    enum Page: Hashable { case summary, openings }
    @State var page = Page.summary
    @State private var pace = TimeClass.unknown
    @State private var stats: GameStats?
    private var library: GameLibrary { .shared }

    var body: some View {
        VStack(spacing: 0) {
            SectionPicker(items: [("Resum", Page.summary), ("Obertures", .openings)], selection: $page).padding(.horizontal, 16)
            switch page {
            case .summary: summary
            case .openings: OpeningsRecordView()
            }
        }
        .fieldBackground()
        .topBar(Text("Les teves estadístiques")) { BarButton(systemImage: "xmark", label: "Tanca") { dismiss() } } trailing: { EmptyView() }
        .task(id: "\(pace.rawValue).\(library.games.count)") {
            let games = library.games, pace = pace == .unknown ? nil : pace
            let fresh = await Task.detached(priority: .userInitiated) { GameStats(games: games, pace: pace) }.value
            guard !Task.isCancelled else { return }
            withAnimation(Motion.state) { stats = fresh }
        }
    }

    private var summary: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                SectionPicker(items: [("Totes", TimeClass.unknown), ("Bullet", .bullet), ("Blitz", .blitz), ("Ràpides", .rapid), ("Per dies", .daily)], selection: $pace)
                if let stats, stats.all.games > 0 {
                    total(stats)
                    if stats.rating.count > 2 { chart(Text("Puntuació"), stats.rating, Theme.gold, note: stats.best.map { Text("La millor: \(String($0))") }) }
                    if stats.accuracy.count > 1 { chart(Text("Precisió per mes"), stats.accuracy, Theme.good, note: nil) }
                    block("Amb cada color") {
                        bar(Text("Blanques"), stats.white)
                        bar(Text("Negres"), stats.black)
                    }
                    block("Segons el rival") {
                        ForEach(GameStats.Strength.allCases, id: \.self) { s in
                            if let score = stats.against[s] { bar(s == .weaker ? Text("Més fluix") : s == .even ? Text("Igualat") : Text("Més fort"), score) }
                        }
                    }
                    block("Segons l'hora") {
                        ForEach(GameStats.Hour.allCases, id: \.self) { h in
                            if let score = stats.hours[h] { bar(hourName(h), score) }
                        }
                    }
                    ways("Com guanyes", stats.wonBy, Theme.good)
                    ways("Com perds", stats.lostBy, Theme.warn)
                } else if stats != nil {
                    Text("Quan tinguis partides teves, aquí sortiran els números.").font(Theme.text(16)).foregroundStyle(Theme.quiet)
                } else {
                    ProgressView().tint(Theme.tin).frame(maxWidth: .infinity)
                }
            }
            .padding(16)
        }
    }

    private func total(_ stats: GameStats) -> some View {
        VStack(spacing: 10) {
            HStack(spacing: 0) {
                figure(stats.all.games, Text("Partides"), Theme.tin)
                figure(stats.all.wins, Text("Guanyades"), Theme.good)
                figure(stats.all.draws, Text("Taules"), Theme.muted)
                figure(stats.all.losses, Text("Perdudes"), Theme.warn)
            }
            split(stats.all).frame(height: 8)
            if let from = stats.from {
                Text("Primera partida: \(from.formatted(.dateTime.month(.wide).year()))").font(Theme.text(12)).foregroundStyle(Theme.muted)
            }
        }
        .padding(14).glassCard()
    }

    private func figure(_ value: Int, _ label: Text, _ colour: Color) -> some View {
        VStack(spacing: 2) {
            Text(verbatim: value.formatted()).font(Theme.title(24)).foregroundStyle(colour).lineLimit(1).minimumScaleFactor(0.6).contentTransition(.numericText())
            label.font(Theme.label(12)).foregroundStyle(Theme.muted).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func split(_ score: GameStats.Score) -> some View {
        GeometryReader { g in
            let games = CGFloat(max(score.games, 1))
            HStack(spacing: 2) {
                if score.wins > 0 { Capsule().fill(Theme.good).frame(width: g.size.width * CGFloat(score.wins) / games) }
                if score.draws > 0 { Capsule().fill(Color.white.opacity(0.28)).frame(width: g.size.width * CGFloat(score.draws) / games) }
                if score.losses > 0 { Capsule().fill(Theme.warn).frame(width: g.size.width * CGFloat(score.losses) / games) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityHidden(true)
    }

    private func block<C: View>(_ title: LocalizedStringKey, @ViewBuilder rows: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(title)
            VStack(spacing: 14) { rows() }.padding(14).glassCard()
        }
    }

    private func bar(_ label: Text, _ score: GameStats.Score) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                label.font(Theme.text(16, .semibold)).foregroundStyle(Theme.tin)
                Text(verbatim: score.games.formatted()).font(Theme.text(13)).foregroundStyle(Theme.muted)
                Spacer()
                Text(verbatim: score.rate.formatted(.percent.precision(.fractionLength(0)))).font(Theme.title(17)).foregroundStyle(Theme.tin)
            }
            split(score).frame(height: 5)
        }
        .accessibilityElement(children: .combine)
    }

    private func chart(_ title: Text, _ points: [GameStats.Point], _ colour: Color, note: Text?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                title.font(Theme.text(16, .semibold)).foregroundStyle(Theme.tin)
                Spacer()
                note?.font(Theme.text(13)).foregroundStyle(Theme.muted)
                if note == nil, let last = points.last { Text(verbatim: "\(Int(last.value.rounded()))").font(Theme.title(17)).foregroundStyle(Theme.tin) }
            }
            Chart(points) { p in
                LineMark(x: .value("Data", p.date), y: .value("Valor", p.value))
                    .foregroundStyle(colour).lineStyle(.init(lineWidth: 2, lineJoin: .round))
            }
            .chartYScale(domain: .automatic(includesZero: false))
            .chartYAxis { AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { _ in
                AxisGridLine().foregroundStyle(Theme.hairline)
                AxisValueLabel(format: FloatingPointFormatStyle<Double>.number.grouping(.never)).font(Theme.text(11)).foregroundStyle(Theme.quiet)
            } }
            .chartXAxis { AxisMarks(values: .automatic(desiredCount: 3)) { _ in AxisValueLabel().font(Theme.text(11)).foregroundStyle(Theme.quiet) } }
            .frame(height: 130)
        }
        .padding(14).glassCard()
    }

    @ViewBuilder private func ways(_ title: LocalizedStringKey, _ counts: [Termination: Int], _ colour: Color) -> some View {
        let total = counts.values.reduce(0, +)
        let rows = counts.filter { $0.key != .other }.sorted { ($0.value, $1.key.rawValue) > ($1.value, $0.key.rawValue) }.prefix(4)
        if !rows.isEmpty {
            block(title) {
                ForEach(rows, id: \.key) { way, n in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            wayName(way).font(Theme.text(16, .semibold)).foregroundStyle(Theme.tin)
                            Spacer()
                            Text(verbatim: (Double(n) / Double(max(total, 1))).formatted(.percent.precision(.fractionLength(0)))).font(Theme.title(17)).foregroundStyle(Theme.tin)
                        }
                        GeometryReader { g in Capsule().fill(colour).frame(width: g.size.width * CGFloat(n) / CGFloat(max(total, 1))) }
                            .frame(height: 5).accessibilityHidden(true)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func hourName(_ hour: GameStats.Hour) -> Text {
        switch hour {
        case .morning: Text("Al matí")
        case .afternoon: Text("A la tarda")
        case .evening: Text("Al vespre")
        case .night: Text("De matinada")
        }
    }

    private func wayName(_ way: Termination) -> Text {
        switch way {
        case .checkmate: Text("Escac i mat")
        case .resignation: Text("Abandonament")
        case .timeout: Text("Per temps")
        case .abandoned: Text("Partida deixada")
        default: Text("D'una altra manera")
        }
    }
}
