import SwiftUI
import Charts

struct ProfileView: View {
    var closable = false
    @Environment(\.dismiss) private var dismiss
    private var progress: Progress { .shared }
    @AppStorage("showStreak") private var showStreak = true
    @State private var showSettings = false
    @State private var showVitrine = false
    @State private var showGuardians = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    vitrineRow
                    guardiansRow
                    TemperamentBlock()
                    ratingBlock
                    tallies
                    skills.padding(.top, 6)
                }
                .padding(.horizontal, 14).padding(.top, 14).padding(.bottom, 40)
            }
            .fieldBackground()
            .headlineBar("Tu") {
                if closable { BarButton(systemImage: "xmark", label: "Tanca") { dismiss() } }
            } trailing: {
                BarButton(systemImage: "gearshape.fill", label: "Ajustos") { showSettings = true }
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .fullScreenCover(isPresented: $showVitrine) { VitrineView() }
            .fullScreenCover(isPresented: $showGuardians) { NavigationStack { GuardiansView() } }
        }
    }

    /// The way to the stones you've earned and the boards you can play on.
    private var vitrineRow: some View {
        let figures = progress.figures
        return Button { showVitrine = true } label: {
            HStack(spacing: 12) {
                GemView(subject: figures.last.map(Subject.figure) ?? .rough(.aquamarine))
                    .frame(width: 62, height: 62)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Vitrina").font(Theme.title(21)).foregroundStyle(Theme.tin)
                    Group {
                        if progress.wonders.isEmpty { Text("\(figures.count) de 72 figures i els teus taulers") }
                        else { Text("\(figures.count) de 72 figures i \(progress.wonders.count) gemmes úniques") }
                    }
                    .font(Theme.text(14)).foregroundStyle(Theme.muted)
                }
                Spacer(minLength: 0)
                Manicule()
            }
            .panel(padding: 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.card)
    }

    /// Who you have beaten, and your best runs.
    private var guardiansRow: some View {
        let beaten = progress.guardians
        let rush = RushModel.Mode.allCases.map { progress.rushBest($0.rawValue) }.max() ?? 0
        return Button { showGuardians = true } label: {
            HStack(spacing: 12) {
                GemView(subject: .figure(Guardian.all.last { beaten[$0.id] != nil }?.figure ?? Guardian.all[0].figure)).frame(width: 62, height: 62)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Els guardians").font(Theme.title(21)).foregroundStyle(Theme.tin)
                    Text("\(beaten.count) de 12 vençuts").font(Theme.text(14)).foregroundStyle(Theme.muted)
                    if rush > 0 { Text("Contrarellotge: rècord \(rush)").font(Theme.text(14)).foregroundStyle(Theme.muted) }
                }
                Spacer(minLength: 0)
                Manicule()
            }
            .panel(padding: 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.card)
    }

    /// The rating and how it has moved, on one panel.
    private var ratingBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            if progress.isProvisional {
                Text("Encara et conec poc").font(Theme.title(19)).foregroundStyle(Theme.tin)
                Text("La puntuació surt després d'uns quants puzzles.").font(Theme.text(15)).foregroundStyle(Theme.muted)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(verbatim: "\(Int(progress.rating.rounded()))").font(Theme.text(34, .semibold)).foregroundStyle(Theme.tin)
                    Text("Puntuació de puzzles. No és la teva puntuació en partides.").font(Theme.text(13)).foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if ratingHistory.count > 3 { chart }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .panel()
    }

    /// Three counts side by side: puzzles solved, lessons learnt, the daily streak.
    private var tallies: some View {
        let streak = DailyStreak(days: progress.dailyDays, today: PuzzleStore.dayNumber(Date()))
        return HStack(spacing: 8) {
            tally("\(solvedCount)", Text("Puzzles resolts"))
            tally("\(progress.completedLessons.count)", Text("Lliçons"))
            if showStreak && streak.best > 0 { tally("\(streak.current)", Text("Ratxa (la millor: \(streak.best))")) }
            let accuracies = GameLibrary.shared.games.lazy.filter(\.reviewed).compactMap(\.myAccuracy).prefix(10)
            if !accuracies.isEmpty { tally("\(Int((accuracies.reduce(0, +) / Double(accuracies.count)).rounded()))", Text("Precisió recent")) }
        }
    }

    private func tally(_ number: String, _ label: Text) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(verbatim: number).font(Theme.text(20, .semibold)).foregroundStyle(Theme.tin)
            label.font(Theme.text(12.5)).foregroundStyle(Theme.muted).lineLimit(2).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .panel(padding: 10)
        .accessibilityElement(children: .combine)
    }

    private var solvedCount: Int { progress.attempts.filter(\.solved).count }

    private var ratingHistory: [(Int, Double)] {
        progress.attempts.filter { $0.context != .retry && !$0.hinted }.suffix(120).enumerated().map { ($0.offset, $0.element.ratingBefore) }
    }

    private var chart: some View {
        Chart(ratingHistory, id: \.0) { p in
            LineMark(x: .value("Puzzle", p.0), y: .value("Puntuació", p.1))
                .foregroundStyle(Theme.gold).interpolationMethod(.monotone).lineStyle(.init(lineWidth: 1.5))
        }
        .chartXAxis(.hidden)
        .chartYAxis { AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { v in
            AxisGridLine().foregroundStyle(Theme.hairline)
            AxisValueLabel().font(Theme.text(12)).foregroundStyle(Theme.quiet)
        } }
        .chartYScale(domain: .automatic(includesZero: false))
        .frame(height: 96)
        .accessibilityLabel("Evolució de la puntuació")
    }

    /// Per-motif performance from blind attempts: how you do against expectation, without pretending precision.
    private var skillRows: [(String, Double, Int)] {
        var counts: [String: (expected: Double, got: Double, n: Int)] = [:]
        for a in progress.attempts where a.context == .blind && !a.hinted {
            let p = 1 / (1 + exp((Double(a.puzzleRating) - a.ratingBefore) / 173.72))
            for t in a.themes where ThemeNames.isMotif(t) {
                var c = counts[t] ?? (0, 0, 0)
                c.expected += p; c.got += a.solved ? 1 : 0; c.n += 1
                counts[t] = c
            }
        }
        return counts.filter { $0.value.n >= 8 }
            .map { (ThemeNames.name($0.key), ($0.value.got - $0.value.expected) / Double($0.value.n), $0.value.n) }
            .sorted { $0.1 > $1.1 }
    }

    @ViewBuilder private var skills: some View {
        let rows = skillRows
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle("Temes")
            if rows.isEmpty {
                Text("Quan hagis resolt més puzzles, aquí veuràs on et va millor i on se t'escapen.").font(Theme.text(16)).foregroundStyle(Theme.quiet)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(rows.prefix(12).enumerated()), id: \.element.0) { i, r in
                        if i > 0 { Rectangle().fill(Theme.hairline).frame(height: 1) }
                        HStack {
                            Text(verbatim: r.0).font(Theme.text(16, .semibold)).foregroundStyle(Theme.tin)
                            Spacer()
                            Text(r.1 > 0.05 ? "millor del previst" : r.1 < -0.05 ? "se t'escapa" : "al teu nivell")
                                .font(Theme.text(14, .semibold)).foregroundStyle(r.1 > 0.05 ? Theme.good : r.1 < -0.05 ? Theme.warn : Theme.muted)
                        }
                        .padding(.vertical, 10)
                    }
                }
                .padding(.horizontal, 12)
                .background(Rectangle().fill(Theme.panel))
                .overlay(Rectangle().strokeBorder(Theme.hairline, lineWidth: 1))
            }
        }
    }

}

/// Sound, touch, the streak and difficulty: out of the profile, which is about you, and into a sheet of their own.
struct SettingsView: View {
    @AppStorage("sound") private var sound = true
    @AppStorage("haptics") private var haptics = true
    @AppStorage("difficulty") private var difficulty = 0
    @AppStorage("showStreak") private var showStreak = true
    @State private var reminder = Reminder.minutes != nil
    @State private var reminderTime = Calendar.current.date(bySettingHour: (Reminder.minutes ?? 21 * 60) / 60, minute: (Reminder.minutes ?? 0) % 60, second: 0, of: Date()) ?? Date()
    @State private var reminderDenied = false
    @State private var showAbout = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                settings.padding(.horizontal, 20).padding(.top, 8)
            }
            .fieldBackground()
            .navigationTitle("Ajustos").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fet") { dismiss() } } }
            .sheet(isPresented: $showAbout) { AboutView() }
        }
        .toggleStyle(WireToggleStyle())
        .tint(Theme.gold)
        .task {
            if reminder, await Reminder.denied { Reminder.turnOff(); reminder = false; reminderDenied = true }
        }
        .presentationDetents([.medium, .large])
    }

    private func minutes(of time: Date) -> Int {
        let c = Calendar.current.dateComponents([.hour, .minute], from: time)
        return (c.hour ?? 21) * 60 + (c.minute ?? 0)
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 0) {
            Toggle("So", isOn: $sound).font(Theme.text(17)).padding(.vertical, 4)
            Rectangle().fill(Theme.hairline).frame(height: 0.5)
            Toggle("Vibració", isOn: $haptics).font(Theme.text(17)).padding(.vertical, 4)
            Rectangle().fill(Theme.hairline).frame(height: 0.5)
            Toggle("Mostra la ratxa", isOn: $showStreak).font(Theme.text(17)).padding(.vertical, 4)
            Rectangle().fill(Theme.hairline).frame(height: 0.5)
            Toggle("Avisa'm si no he entrenat", isOn: $reminder).font(Theme.text(17)).padding(.vertical, 4)
                .onChange(of: reminder) { _, on in
                    guard on != (Reminder.minutes != nil) else { return }
                    if on {
                        Task {
                            let allowed = await Reminder.turnOn(at: minutes(of: reminderTime))
                            if !allowed { reminder = false; reminderDenied = true }
                        }
                    } else { Reminder.turnOff() }
                }
            if reminder {
                DatePicker("A quina hora", selection: $reminderTime, displayedComponents: .hourAndMinute)
                    .font(Theme.text(17)).padding(.vertical, 4)
                    .onChange(of: reminderTime) { _, time in
                        Task {
                            let allowed = await Reminder.turnOn(at: minutes(of: time))
                            if !allowed { reminder = false; reminderDenied = true }
                        }
                    }
            }
            if reminderDenied {
                Text("Els avisos estan desactivats als ajustos del telèfon.").font(Theme.text(13)).foregroundStyle(Theme.warn).padding(.bottom, 8)
            }
            Rectangle().fill(Theme.hairline).frame(height: 0.5)
            HStack {
                Text("Dificultat dels puzzles").font(Theme.text(17))
                Spacer()
                Picker("Dificultat dels puzzles", selection: $difficulty) {
                    Text("Més fàcil").tag(-1); Text("Normal").tag(0); Text("Més difícil").tag(1)
                }.labelsHidden().tint(Theme.gold)
            }.padding(.vertical, 6)
            Rectangle().fill(Theme.hairline).frame(height: 0.5)
            Button { showAbout = true } label: {
                HStack { Text("Sobre Scachs").font(Theme.text(17)); Spacer(); Image(systemName: "chevron.right").font(.footnote).foregroundStyle(Theme.quiet) }
                    .padding(.vertical, 12).contentShape(Rectangle())
            }.buttonStyle(.plain)
        }
        .foregroundStyle(Theme.tin).tint(Theme.gold)
    }
}

/// GPLv3 §5(d): appropriate legal notices, how to view the licence, where the source is.
struct AboutView: View {
    static let sourceURL = URL(string: "https://github.com/Jsolee/chess-puzzle-app")!
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text(verbatim: "Scachs").font(Theme.title(44)).foregroundStyle(Theme.tin)
                    Text("Escacs al teu ritme: les teves partides analitzades al telèfon, puzzles a la teva mida i lliçons curtes.")
                        .font(Theme.text(17)).foregroundStyle(Theme.tin)
                    Divider().overlay(Theme.hairline)
                    Text("Programari lliure").font(Theme.text(17, .semibold)).foregroundStyle(Theme.tin)
                    Text("Scachs es distribueix sota la llicència GNU GPL versió 3 o posterior, sense cap garantia. Pots veure'n el text aquí i obtenir el codi font complet d'aquesta versió.").font(Theme.text(16)).foregroundStyle(Theme.quiet)
                    Link("Codi font", destination: Self.sourceURL).font(Theme.text(17, .semibold))
                    NavigationLink("Llegeix la llicència") { LicenceView() }.font(Theme.text(17, .semibold))
                    Divider().overlay(Theme.hairline)
                    Text("Crèdits").font(Theme.text(17, .semibold)).foregroundStyle(Theme.tin)
                    Text("Motor: Stockfish 19 i els seus autors (GPLv3), xarxa nn-1a298aa575a0 (CC0). Puzzles i noms d'obertures: Lichess (CC0). Peces, tauler, logotip i lliçons: Scachs.").font(Theme.text(16)).foregroundStyle(Theme.quiet)
                    Text("Scachs no està afiliada a chess.com ni a Lichess. Les etiquetes de les jugades les calcula aquesta app amb un model propi i poden no coincidir amb les d'altres serveis.").font(Theme.text(16)).foregroundStyle(Theme.quiet)
                }
                .padding(20)
            }
            .fieldBackground()
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fet") { dismiss() } } }
        }
    }
}

struct LicenceView: View {
    var body: some View {
        ScrollView {
            Text(verbatim: (Bundle.main.url(forResource: "LICENSE", withExtension: "txt").flatMap { try? String(contentsOf: $0, encoding: .utf8) }) ?? "GNU GPL v3: https://www.gnu.org/licenses/gpl-3.0.html")
                .font(.system(size: 12, design: .monospaced)).foregroundStyle(Theme.tin).padding(16)
        }
        .fieldBackground()
    }
}
