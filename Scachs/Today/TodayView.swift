import SwiftUI

/// One moment of your own game at a time: the board asks first, the answer comes after.
@MainActor @Observable final class TodayModel {
    enum Phase { case asking, wrong, found, shown }

    let board = BoardModel()
    private(set) var card: MistakeCard?
    private(set) var phase: Phase = .asking
    private(set) var idea: String?
    @ObservationIgnored private var hintLevel = 0
    @ObservationIgnored private var missed = false
    @ObservationIgnored private var answered = false

    /// Only fills an empty board: things finishing in the background must not pull an answer away while you read it.
    func load() {
        guard card == nil else { return }
        card = Progress.shared.nextMistake().map(GameLibrary.shared.relocalized)
        guard let card, let position = Position(fen: card.fen) else { return }
        phase = .asking; idea = nil; hintLevel = 0; missed = false; answered = false
        board.arrows = []; board.hint = nil; board.marks = []
        board.orientation = card.side
        board.set(position, animated: true)
        board.lastMove = card.lastMove.flatMap(Move.init(uci:))
        board.interactive = true
        board.onMove = { [weak self] m in self?.attempt(m) }
    }

    func next() {
        card = nil
        load()
    }

    private func attempt(_ m: Move) {
        guard let card else { return }
        if m.uci == card.bestUCI || board.position.applying(m).isCheckmate {
            board.hint = nil
            board.play(m)
            board.interactive = false
            board.reflex(from: m.to)
            answer(solved: !missed)
            phase = .found
        } else {
            board.flashWrong(m.to)
            missed = true
            phase = .wrong
        }
    }

    private func answer(solved: Bool) {
        guard let card, !answered else { return }
        answered = true
        Progress.shared.answerMistake(card, solved: solved)
    }

    func hint() {
        guard let card, let best = Move(uci: card.bestUCI) else { return }
        hintLevel += 1
        missed = true
        if hintLevel == 1, let motif = card.motif, ThemeNames.idea(of: [motif]) != nil {
            idea = ThemeNames.name(motif)
        } else {
            board.hint = best.from
            Haptics.tap(0.2, sharpness: 0.3)
        }
    }

    func reveal() {
        guard let card, let best = Move(uci: card.bestUCI) else { return }
        board.interactive = false
        board.hint = nil
        board.arrows = [BoardArrow(from: best.from, to: best.to, role: .best)]
        answer(solved: false)
        phase = .shown
    }
}

/// The home screen: the stone you are forging, your last game and the one thing to do next. It fits on one screen.
struct TodayView: View {
    @State private var model = TodayModel()
    @State private var cover: Cover?
    @Environment(\.scenePhase) private var scenePhase
    /// Takes you to another tab; the next thing to do is often not on this one.
    var openTab: (Int) -> Void = { _ in }
    /// The fill on screen while it is catching up with the days; nil otherwise.
    @State private var shownForge: Double?
    @State private var celebrating: Gem?
    @Namespace private var zoom
    private var library: GameLibrary { .shared }
    private var auto: AutoReview { .shared }

    private static let opened = Date()
    private enum Cover: Int, Identifiable { case daily, moment, vitrine, profile; var id: Int { rawValue } }

    var body: some View {
        GeometryReader { screen in
            ScrollView {
                forge.frame(minHeight: screen.size.height, alignment: .top)
            }
            // Everything fits; it only scrolls on a small phone or with large type.
            .scrollBounceBehavior(.basedOnSize)
        }
        // The cave runs up under the clock.
        .ignoresSafeArea(edges: .top)
        .background(Theme.field.ignoresSafeArea())
        .overlay(alignment: .top) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: "Scachs").font(Theme.title(22)).foregroundStyle(Theme.tin)
                    Text(verbatim: today).font(Theme.text(13)).foregroundStyle(Theme.muted)
                }
                Spacer()
                Button { cover = .profile } label: {
                    Image(systemName: "person.fill").font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.tin)
                        .frame(width: 40, height: 40).glassEffect(.regular.interactive(), in: Circle()).frame(width: 44, height: 44)
                }
                .accessibilityLabel("Tu")
            }
            .padding(.horizontal, 18).padding(.top, 2)
            .shadow(color: .black.opacity(0.8), radius: 8)
        }
        .fullScreenCover(item: $cover) { cover in
            switch cover {
            case .daily: DailyPuzzleView()
            case .moment: MomentView(model: model)
            case .vitrine: VitrineView().navigationTransition(.zoom(sourceID: "vitrine", in: zoom))
            case .profile: ProfileView(closable: true)
            }
        }
        .fullScreenCover(item: $celebrating) { gem in
            GemUnlockView(gem: gem, showVitrine: { celebrating = nil; Task { try? await Task.sleep(for: .milliseconds(400)); cover = .vitrine } }) { celebrating = nil }
        }
        .onAppear { notice() }
        // The review opens from the root, so Avui never "reappears" when it closes.
        .onChange(of: ShareCenter.shared.game == nil) { _, closed in
            guard closed else { return }
            Task { try? await Task.sleep(for: .milliseconds(450)); notice() }
        }
        .onChange(of: cover) { _, now in
            guard now == nil else { return }
            // A moment already answered doesn't come back just because it was closed instead of passed.
            if model.phase == .found || model.phase == .shown { model.next() }
            notice(); model.load()
        }
        .task { await refresh() }
        #if DEBUG
        .onAppear {
            if ScreenshotScene.is("vitrine") { cover = .vitrine }
            if ScreenshotScene.is("profile") { cover = .profile }
            if ScreenshotScene.is("moment") { cover = .moment }
        }
        #endif
        .onChange(of: scenePhase) { _, phase in if phase == .active { Task { await refresh() } } }
        .onChange(of: auto.finished) { _, _ in model.load() }
    }

    private func refresh() async {
        library.harvestOldReviews()
        model.load()
        await library.refreshIfStale()
        auto.kick()
        WidgetSnapshot.write()
    }

    /// "dimecres, 11 de desembre"
    private var today: String { Date().formatted(.dateTime.weekday(.wide).day().month(.wide)) }

    // MARK: The stone

    /// The one being forged, or the last once the six are yours.
    private var stone: Gem { Gem.next(days: Progress.shared.trainedDays) ?? .topaz }

    /// The cave with the stone you are forging, your last game under it and the one thing to do next.
    private var forge: some View {
        let days = Progress.shared.trainedDays, next = Gem.next(days: days), gem = stone
        return VStack(spacing: 0) {
            Button { cover = .vitrine } label: {
                VStack(spacing: 0) {
                    CaveStage(gem: gem, forged: shownForge ?? Gem.forge(days: days))
                        .matchedTransitionSource(id: "vitrine", in: zoom)
                    VStack(spacing: 8) {
                        Text(verbatim: gem.title).font(Theme.title(24)).foregroundStyle(Theme.tin).multilineTextAlignment(.center)
                        if let next {
                            let from = Gem.allCases.last { $0.day <= days }?.day ?? 0
                            HStack(spacing: 3) {
                                ForEach(0..<(next.day - from), id: \.self) { i in
                                    Capsule().fill(i < days - from ? gem.light : .white.opacity(0.13)).frame(maxWidth: 14).frame(height: 4)
                                        .shadow(color: gem.light.opacity(i < days - from ? 0.9 : 0), radius: 3)
                                }
                            }
                            .padding(.horizontal, 48)
                            (next.day - days == 1 ? Text("Et falta un dia") : Text("Et falten \(next.day - days) dies"))
                                .font(Theme.text(13)).foregroundStyle(Theme.muted)
                        } else {
                            Text("Les sis gemmes són teves").font(Theme.text(13)).foregroundStyle(Theme.muted)
                        }
                    }
                    // The cave's last tenth is already black, so the name sits up into it.
                    .padding(.top, -34)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityHint(Text("Obre la vitrina"))
            Spacer(minLength: 18)
            lastGame.padding(.horizontal, 20)
            // The one thing to do sits low, under the thumb.
            Spacer(minLength: 18)
            nextStep.padding(.horizontal, 20)
        }
        .padding(.bottom, 8)
    }

    /// Your last game: the thing worth coming back for, one tap from its review.
    private var lastGame: some View {
        let analysing = auto.current != nil
        let game = auto.current ?? library.games.first
        let opponent = game.map { $0.mySide == .black ? $0.white : $0.black } ?? ""
        let accuracy: Double? = analysing ? auto.progress * 100 : game.flatMap { $0.reviewed ? $0.myAccuracy : nil }
        return Button {
            if let game, !analysing { ShareCenter.shared.game = game } else { openTab(2) }
        } label: {
            HStack(spacing: 14) {
                ZStack {
                    Circle().stroke(.white.opacity(0.1), lineWidth: 4)
                    if let accuracy {
                        Circle().trim(from: 0, to: accuracy / 100).stroke(Theme.good, style: StrokeStyle(lineWidth: 4, lineCap: .round)).rotationEffect(.degrees(-90))
                        Text(verbatim: "\(Int(accuracy.rounded()))").font(Theme.text(16, .semibold)).foregroundStyle(Theme.tin).monospacedDigit()
                    } else {
                        Image(systemName: game == nil ? "plus" : "play.fill").font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.tin)
                    }
                }
                .frame(width: 48, height: 48)
                VStack(alignment: .leading, spacing: 2) {
                    if let game {
                        Text("Contra \(opponent)").font(Theme.text(17, .semibold)).foregroundStyle(Theme.tin).lineLimit(1).minimumScaleFactor(0.65)
                        if analysing {
                            Text("Analitzant").font(Theme.text(14)).foregroundStyle(Theme.muted)
                        } else {
                            let won = GameRow.won(game)
                            HStack(spacing: 5) {
                                Text(won == true ? "Guanyada" : won == false ? "Perduda" : "Taules").foregroundStyle(won == true ? Theme.good : won == false ? Theme.warn : Theme.muted)
                                Text(verbatim: "· \(game.date.formatted(.dateTime.day().month()))").foregroundStyle(Theme.muted)
                            }
                            .font(Theme.text(14, .semibold)).lineLimit(1).minimumScaleFactor(0.6)
                        }
                    } else {
                        Text("Analitza les teves partides").font(Theme.text(17, .semibold)).foregroundStyle(Theme.tin)
                        Text("De chess.com o Lichess, gratis").font(Theme.text(14)).foregroundStyle(Theme.muted)
                    }
                }
                Spacer(minLength: 0)
                Manicule()
            }
            .panel(padding: 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    /// Always one thing to do: today's puzzle, then a moment of your own games, then more puzzles.
    @ViewBuilder private var nextStep: some View {
        if !Progress.shared.dailyDays.contains(PuzzleStore.dayNumber(Date())) {
            Button { cover = .daily } label: { Text("El puzzle d'avui") }.buttonStyle(.plaque).modifier(Shine())
        } else if model.card != nil {
            Button { cover = .moment } label: { Text("Un moment de la teva partida") }.buttonStyle(.plaque).modifier(Shine())
        } else {
            Button { openTab(1) } label: { Text("Més puzzles") }.buttonStyle(.plaque).modifier(Shine())
        }
    }

    /// What has happened since you last looked: a stone finished gets its moment; a day added fills in front of you.
    private func notice() {
        guard cover == nil, celebrating == nil else { return }
        let days = Progress.shared.trainedDays
        let seen = UserDefaults.standard.integer(forKey: "gemDaysSeen")
        guard days > seen else { return }
        UserDefaults.standard.set(days, forKey: "gemDaysSeen")
        if let earned = Gem.allCases.last(where: { $0.day > seen && $0.day <= days }) {
            // Not over the opening animation, nor while the screen it was earned on is still closing.
            let wait = max(0.6, 1.9 - Date().timeIntervalSince(Self.opened))
            Task {
                try? await Task.sleep(for: .seconds(wait))
                if cover == nil { celebrating = earned }
            }
            return
        }
        let from = Gem.next(days: seen) == Gem.next(days: days) ? Gem.forge(days: seen) : 0
        shownForge = from
        Task {
            try? await Task.sleep(for: .milliseconds(450))
            withAnimation(Motion.reward.speed(0.5)) { shownForge = Gem.forge(days: days) }
            Haptics.reflex()
            try? await Task.sleep(for: .seconds(2))
            shownForge = nil
        }
    }
}

/// One moment of your own game at a time: the board asks first, the answer comes after.
struct MomentView: View {
    let model: TodayModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            if let card = model.card {
                moment(card)
            } else {
                VStack(spacing: 18) {
                    LessonStone(size: 120)
                    Text("Cap moment més per avui").font(Theme.title(24)).foregroundStyle(Theme.tin)
                    Button { dismiss() } label: { Text("Fet") }.buttonStyle(.plaque)
                }
                .padding(.horizontal, 24).padding(.top, 60)
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom, spacing: 0) { if model.card != nil { dock } }
        .fieldBackground()
        .topBar(Text("De la teva partida")) { BarButton(systemImage: "xmark", label: "Tanca") { dismiss() } } trailing: { EmptyView() }
    }

    private func moment(_ card: MistakeCard) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            BoardHeader(title: Text(momentTitle), subtitle: Text(verbatim: momentSubtitle(card)), warn: model.phase == .wrong)
                .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 14)
                .animation(.easeOut(duration: 0.2), value: model.phase)
            BoardView(model.board).boardFrame()
            if let note = card.note, !note.isEmpty, model.phase == .found || model.phase == .shown {
                SANText.prose(note, size: 16).font(Theme.text(16, .medium)).foregroundStyle(Theme.tin)
                    .fixedSize(horizontal: false, vertical: true).accessibilityLabel(note)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .panel(model.phase == .found ? Theme.goodPanel : Theme.panel)
                    .padding(.horizontal, 14).padding(.top, 14)
            }
        }
    }

    /// The same dock as the puzzles, under the thumb.
    private var dock: some View {
        Dock {
            let asking = model.phase == .asking || model.phase == .wrong
            Button { model.hint() } label: { Label("Pista", systemImage: "lightbulb.fill") }.buttonStyle(.tool).disabled(!asking)
            Button { model.reveal() } label: { Label("Solució", systemImage: "eye.fill") }.buttonStyle(.tool).disabled(!asking)
            Spacer()
            Button { model.next() } label: { Text("Següent") }.buttonStyle(.plaque(compact: true)).disabled(asking)
        }
    }

    private var momentTitle: LocalizedStringKey {
        switch model.phase {
        case .asking: "Aquí hi havia més"
        case .wrong: "Aquesta no"
        case .found: "Ben trobat"
        case .shown: "Era aquesta"
        }
    }

    private func momentSubtitle(_ card: MistakeCard) -> String {
        if let idea = model.idea, model.phase == .asking || model.phase == .wrong { return String(localized: "Pensa en això: \(idea).") }
        switch model.phase {
        case .asking: return String(localized: "Contra \(card.opponent) vas jugar \(card.playedSAN). Troba'n una de millor.")
        case .wrong: return String(localized: "Torna-hi, o mira la solució.")
        case .found, .shown: return String(localized: "A la partida vas jugar \(card.playedSAN).")
        }
    }
}
