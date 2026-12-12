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
    @State private var cutting = false
    @State private var missions = false
    @State private var visible = false
    @AppStorage("toured") private var toured = false
    @State private var miss: String?
    /// The tactic being drilled, kept apart: `miss` can change under the set while you do it.
    @State private var drilling: Drill?
    @Namespace private var zoom
    private var library: GameLibrary { .shared }
    private var auto: AutoReview { .shared }

    private static let opened = Date()
    /// The vitrine grows out of the stone; the rest are pushed, so a swipe goes back.
    private enum Cover: Int, Identifiable, Hashable { case daily, moment, vitrine, guardians; var id: Int { rawValue } }
    private var page: Binding<Cover?> { Binding(get: { cover == .vitrine ? nil : cover }, set: { cover = $0 }) }
    private var vitrine: Binding<Bool> { Binding(get: { cover == .vitrine }, set: { if !$0 { cover = nil } }) }
    private struct Drill: Identifiable { let tag: String; var id: String { tag } }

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
            }
            .padding(.horizontal, 18).padding(.top, 2)
            .shadow(color: .black.opacity(0.8), radius: 8)
        }
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(item: page) { cover in
            Group {
                switch cover {
                case .daily: DailyPuzzleView()
                case .moment: MomentView(model: model)
                default: GuardiansView()
                }
            }
            .pushed()
        }
        .fullScreenCover(isPresented: vitrine) { VitrineView().navigationTransition(.zoom(sourceID: "vitrine", in: zoom)) }
        .fullScreenCover(isPresented: $cutting, onDismiss: { WidgetSnapshot.write() }) { CutView { cutting = false } }
        .sheet(isPresented: $missions, onDismiss: { notice() }) { MissionsView() }
        .onAppear { visible = true; notice() }
        .onDisappear { visible = false }
        .onChange(of: toured) { _, _ in notice() }
        // However it was opened, this stone has been offered: it doesn't come up by itself again.
        .onChange(of: cutting) { _, open in if open { UserDefaults.standard.set(Self.next(.shared), forKey: "stoneOffered") } }
        // The profile too: what was won from it is offered once it closes.
        .onChange(of: ShareCenter.shared.profile) { _, open in
            guard !open else { return }
            Task { try? await Task.sleep(for: .milliseconds(450)); model.load(); notice() }
        }
        // The review opens from the root, so Avui never "reappears" when it closes.
        .onChange(of: ShareCenter.shared.game == nil) { _, closed in
            guard closed else { return }
            miss = library.recurringMiss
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
            if ScreenshotScene.is("moment") { cover = .moment }
            if ScreenshotScene.is("collection") { cover = .vitrine }
            if ScreenshotScene.is("whole") { cutting = true }
            if ScreenshotScene.is("missions") { missions = true }
            if ScreenshotScene.is("toast") { Task { try? await Task.sleep(for: .seconds(2)); Progress.shared.debugAnnounce() } }
        }
        #endif
        .onChange(of: scenePhase) { _, phase in if phase == .active { Task { await refresh() } } }
        .onChange(of: auto.finished) { _, _ in model.load(); miss = library.recurringMiss }
        .fullScreenCover(item: $drilling, onDismiss: { notice() }) { PuzzleView(focus: [$0.tag]) }
    }

    private func refresh() async {
        library.harvestOldReviews()
        model.load()
        miss = library.recurringMiss
        await library.refreshIfStale()
        Task { await library.importHistory() }
        auto.kick()
        WidgetSnapshot.write()
    }

    /// "dimecres, 11 de desembre"
    private var today: String { Date().formatted(.dateTime.weekday(.wide).day().month(.wide)) }

    // MARK: The stone

    /// The cave with the stone you are filling, your last game under it and the one thing to do next.
    private var forge: some View {
        VStack(spacing: 0) {
            StoneStage(shown: shownForge) { if Progress.shared.waiting > 0 { cutting = true } else { cover = .vitrine } }
                .matchedTransitionSource(id: "vitrine", in: zoom)
            Spacer(minLength: 12)
            MissionsCard { missions = true }.padding(.horizontal, 20).padding(.bottom, 8)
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
                            // A triangle centred by its box looks left of centre.
                            .offset(x: game == nil ? 0 : 1.5)
                    }
                }
                .frame(width: 48, height: 48)
                VStack(alignment: .leading, spacing: 2) {
                    if let game {
                        Text("Contra \(game.source == .guardian ? opponent.midSentence : opponent)").font(Theme.text(17, .semibold)).foregroundStyle(Theme.tin).lineLimit(1).minimumScaleFactor(0.65)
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
        .buttonStyle(.card)
        .accessibilityElement(children: .combine)
    }

    /// Always one thing to do: today's puzzle, then a moment of your own games, then more puzzles.
    @ViewBuilder private var nextStep: some View {
        if Progress.shared.waiting > 0 {
            Button { cutting = true } label: { Text("Talla la pedra") }.buttonStyle(.plaque).modifier(Shine())
        } else if !Progress.shared.dailyDays.contains(PuzzleStore.dayNumber(Date())) {
            Button { cover = .daily } label: { Text("El puzzle d'avui") }.buttonStyle(.plaque).modifier(Shine())
        } else if let kept = GuardianGame.unfinished, let guardian = Guardian.with(kept.guardian) {
            Button { cover = .guardians } label: { Text("Continua contra \(guardian.name.midSentence)").lineLimit(1).minimumScaleFactor(0.7) }.buttonStyle(.plaque).modifier(Shine())
        } else if model.card != nil {
            Button { cover = .moment } label: { Text("Un moment de la teva partida") }.buttonStyle(.plaque).modifier(Shine())
        } else if let miss, !Progress.shared.drilled(miss) {
            VStack(spacing: 8) {
                Text("Se t'escapa a les últimes partides").font(Theme.text(13)).foregroundStyle(Theme.muted)
                Button { drilling = Drill(tag: miss) } label: { Text("\(ThemeNames.name(miss)): 3 puzzles") }.buttonStyle(.plaque).modifier(Shine())
            }
        } else {
            Button { openTab(1) } label: { Text("Més puzzles") }.buttonStyle(.plaque).modifier(Shine())
        }
    }

    /// What has happened since you last looked: a stone filled is offered for cutting; points added fill in front of you.
    /// Nothing else is on the screen, so something may come up by itself.
    private var free: Bool { visible && toured && cover == nil && !cutting && !missions && drilling == nil && ShareCenter.shared.game == nil && !ShareCenter.shared.profile }

    /// Which stone is next under the chisel, to offer each only once.
    private static func next(_ progress: Progress) -> String { progress.gifts.first?.code ?? "stone-\(progress.stonesCut)" }

    private func notice() {
        guard free else { return }
        let progress = Progress.shared, points = progress.points
        let seen = UserDefaults.standard.integer(forKey: "pointsSeen")
        UserDefaults.standard.set(points, forKey: "pointsSeen")
        if progress.waiting > 0 {
            // It comes up by itself once per stone; after that it waits on the button.
            guard UserDefaults.standard.string(forKey: "stoneOffered") != Self.next(progress) else { return }
            // Not over the opening animation, nor while the screen it was filled on is still closing.
            let wait = max(0.6, 1.9 - Date().timeIntervalSince(Self.opened))
            Task {
                try? await Task.sleep(for: .seconds(wait))
                if free { cutting = true }
            }
            return
        }
        guard points > seen else { return }
        let (got, of) = progress.stoneProgress
        shownForge = Double(max(0, got - (points - seen))) / Double(of)
        Task {
            try? await Task.sleep(for: .milliseconds(450))
            withAnimation(Motion.reward.speed(0.5)) { shownForge = Double(got) / Double(of) }
            Haptics.fill(1.1)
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
        case .asking: return String(localized: "Contra \(card.opponent.midSentence) vas jugar \(card.playedSAN). Troba'n una de millor.")
        case .wrong: return String(localized: "Torna-hi, o mira la solució.")
        case .found, .shown: return String(localized: "A la partida vas jugar \(card.playedSAN).")
        }
    }
}
