import SwiftUI

struct PuzzleView: View {
    /// Set when opened as a short themed set from Avui, which also brings a way out.
    var focus: Set<String>?
    /// Opened over another screen, so it needs a way out.
    var closable = false
    @State private var session: PuzzleSession
    @Environment(\.dismiss) private var dismiss
    @State private var idea: String?
    @State private var board = BoardModel()
    @State private var run: PuzzleRun?
    @State private var context: AttemptContext = .blind
    @State private var phase: Phase = .loading
    @State private var delta: Double = 0
    /// What the wrong move would have got in reply.
    @State private var why: String?
    /// Apart from the task that plays the opponent's reply: a hint may stop the refutation but never that.
    @State private var refuteTask: Task<Void, Never>?
    @State private var failed = false
    @State private var hinted = false
    @State private var hintLevel = 0
    @State private var over = false
    @State private var recommended: Recommender.Pick?
    @State private var streak = 0
    @State private var replyTask: Task<Void, Never>?
    @State private var openLesson: LessonMeta?
    @State private var showChart = false

    /// The mixed ten survives closing the screen, so leaving between puzzles doesn't start it over.
    private static var unfinished: PuzzleSession?

    init(focus: Set<String>? = nil, closable: Bool = false) {
        self.focus = focus
        self.closable = closable
        let kept = focus == nil ? Self.unfinished.flatMap { $0.results.contains(nil) ? $0 : nil } : nil
        _session = State(initialValue: kept ?? PuzzleSession(progress: .shared, store: .shared, focus: focus))
    }

    enum Phase { case loading, yourMove, wrong, solved, revealed }
    private var progress: Progress { .shared }

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header.padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 12)
                    BoardView(board).boardFrame()
                    if over { sessionEnd.padding(.horizontal, 14).padding(.top, 18) }
                    Spacer(minLength: 24)
                }
                .frame(minHeight: geo.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { if !over { dock } }
        .fieldBackground()
        .topBar(Text(verbatim: barTitle)) {
            if focus != nil || closable { BarButton(systemImage: "xmark", label: "Tanca") { dismiss() } }
        } trailing: {
            if focus == nil {
                Button { showChart = true } label: {
                    Image(systemName: "diamond.fill").font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.tin).frame(width: 40, height: 40).glassEffect(.regular.interactive(), in: Circle()).frame(width: 44, height: 44)
                }
                .accessibilityLabel("Els temes")
            }
        }
        .sheet(item: $openLesson) { l in LessonRunnerView(meta: l).laidOver() }
        .fullScreenCover(isPresented: $showChart) { ThemesView().laidOver() }
        .task { if run == nil && !over { load() } }
        .onDisappear { replyTask?.cancel(); refuteTask?.cancel() }
    }

    private var title: String {
        switch phase {
        case .loading: return " "
        case .yourMove: return run?.puzzle.solverSide == .white ? String(localized: "Juguen les blanques") : String(localized: "Juguen les negres")
        case .wrong: return String(localized: "No és aquesta")
        case .solved: return failed ? String(localized: "Ara ja la saps") : motif
        case .revealed: return motif
        }
    }

    /// "Puzzles", or the theme when it's a themed set.
    private var barTitle: String {
        focus.flatMap { $0.count == 1 ? $0.first.map(ThemeNames.name) : nil } ?? String(localized: "Puzzles")
    }

    private var motif: String {
        guard let p = run?.puzzle else { return "" }
        return ThemeNames.primary(of: p.themes)
    }

    private var subtitle: String {
        if let idea, phase == .yourMove || phase == .wrong { return String(localized: "Pensa en això: \(idea).") }
        switch phase {
        case .wrong: return why ?? String(localized: "Torna-hi, o mira la solució.")
        case .solved where delta > 0.5: return String(localized: "Resolt. +\(Int(delta.rounded()))")
        case .solved where hinted: return String(localized: "Resolt amb pista. No compta per a la puntuació.")
        case .solved: return String(localized: "Resolt.")
        case .revealed where delta < -0.5: return String(localized: "\(Int(delta.rounded()))")
        case .revealed: return " "
        default: return " "
        }
    }

    /// Whose move or how it went, the rating on the right, and how far through the set.
    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            BoardHeader(title: Text(verbatim: title), subtitle: SANText.prose(subtitle, size: 16), warn: phase == .wrong) {
                if !progress.isProvisional {
                    HStack(spacing: 4) {
                        Image(systemName: "crown.fill").foregroundStyle(Theme.gold)
                        Text(verbatim: Int(progress.rating.rounded()).formatted())
                    }
                    .font(Theme.text(16, .semibold)).foregroundStyle(Theme.tin)
                    .accessibilityElement(children: .ignore).accessibilityLabel(Text("Puntuació de puzzles: \(Int(progress.rating.rounded()))"))
                }
            }
            SessionTrack(results: session.results, current: session.current)
        }
        .animation(.easeOut(duration: 0.2), value: phase)
    }

    /// The tools under the board, and the next puzzle as the one gold action once this one is done.
    private var dock: some View {
        Dock {
            Button { hint() } label: { Label("Pista", systemImage: "lightbulb.fill") }.buttonStyle(.tool)
                .disabled(phase != .yourMove && phase != .wrong)
            Button { reveal() } label: { Label("Solució", systemImage: "eye.fill") }.buttonStyle(.tool)
                .disabled(phase != .yourMove && phase != .wrong)
            Spacer()
            Button { load() } label: { Text("Següent") }.buttonStyle(.plaque(compact: true))
                .disabled(phase != .solved && phase != .revealed)
        }
    }

    private var sessionEnd: some View {
        let solved = session.results.compactMap { $0 }.filter { $0 }.count
        return VStack(alignment: .leading, spacing: 12) {
            Text("\(solved) de \(session.results.count)").font(Theme.text(34, .semibold)).foregroundStyle(Theme.tin)
            StoneRow()
            if let r = recommended {
                Button { openLesson = r.lesson } label: {
                    HStack(spacing: 12) {
                        Medallion(image: Image(systemName: "book.fill"), color: Theme.warn)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(r.weak ? "Aquí se t'escapen" : "Següent al teu camí").font(Theme.text(13, .semibold)).foregroundStyle(Theme.muted)
                            Text(verbatim: r.lesson.title).font(Theme.title(18)).foregroundStyle(Theme.tin).multilineTextAlignment(.leading)
                            Text("\(r.lesson.minutes) minuts").font(Theme.text(14)).foregroundStyle(Theme.muted)
                        }
                        Spacer(minLength: 4)
                        Manicule()
                    }
                    .panel().contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Button {
                session = PuzzleSession(progress: .shared, store: .shared, focus: focus)
                over = false; recommended = nil; load()
            } label: {
                Text(focus == nil ? "Deu més" : "Tres més")
            }
            .buttonStyle(.plaque)
        }
    }

    // MARK: Flow

    private func load() {
        replyTask?.cancel(); refuteTask?.cancel(); board.endRefutation()
        if focus == nil { Self.unfinished = session }
        session.harderBias = UserDefaults.standard.integer(forKey: "difficulty")
        guard let (p, ctx) = session.next() else { endSession(); return }
        run = PuzzleRun(p); context = ctx; failed = false; hinted = false; hintLevel = 0; delta = 0; idea = nil; why = nil
        phase = .loading
        board.interactive = false; board.arrows = []; board.hint = nil; board.lastMove = nil
        board.orientation = p.solverSide
        board.set(p.start, animated: true)
        board.onMove = { m in userMove(m) }
        replyTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(560))
            guard !Task.isCancelled else { return }
            board.play(p.line[0])
            phase = .yourMove
            board.interactive = true
        }
    }

    private func userMove(_ m: Move) {
        guard var r = run else { return }
        let outcome = r.attempt(m, on: board.position)
        run = r
        switch outcome {
        case .correct(let reply):
            board.hint = nil; board.arrows = []; hintLevel = 0
            board.play(m)
            board.interactive = false
            if phase == .wrong { phase = .yourMove }
            replyTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(420))
                guard !Task.isCancelled else { return }
                if let reply { board.play(reply) }
                board.interactive = true
            }
        case .solved:
            board.hint = nil; board.arrows = []
            board.play(m)
            board.interactive = false
            if !failed {
                delta = Progress.shared.record(r.puzzle, solved: true, hinted: hinted, context: context)
                streak += 1
            } else { streak = 0 }
            session.finish(solved: !failed)
            phase = .solved
            board.reflex(from: m.to, step: streak)
            checkOver()
        case .wrong:
            board.flashWrong(m.to)
            if !failed {
                failed = true
                delta = Progress.shared.record(r.puzzle, solved: false, hinted: hinted, context: context)
                streak = 0
            }
            phase = .wrong
            why = nil
            refuteTask?.cancel()
            refuteTask = Task { @MainActor in await board.refute(m) { why = $0 } }
        }
    }

    private func hint() {
        guard let r = run, let e = r.expected else { return }
        refuteTask?.cancel(); board.endRefutation()
        hintLevel += 1
        hinted = true
        if hintLevel == 1, let name = ThemeNames.idea(of: r.puzzle.themes) { idea = name }
        else { board.hint = e.from; Haptics.tap(0.2, sharpness: 0.3) }
    }

    private func reveal() {
        guard let r = run else { return }
        refuteTask?.cancel(); board.endRefutation()
        board.interactive = false; board.hint = nil; board.arrows = []
        if !failed {
            failed = true
            delta = Progress.shared.record(r.puzzle, solved: false, hinted: hinted, context: context)
        }
        streak = 0
        session.finish(solved: false)
        replyTask?.cancel()
        phase = .revealed
        // A correct move's reply may still be pending on the board; the run has already moved past it.
        let pending = board.position.side != r.puzzle.solverSide ? [r.puzzle.line[r.step - 1]] : []
        replyTask = Task { @MainActor in
            for m in pending + r.remaining {
                guard !Task.isCancelled else { return }
                board.play(m)
                try? await Task.sleep(for: .milliseconds(620))
            }
            guard !Task.isCancelled else { return }
            checkOver()
        }
    }

    private func checkOver() {
        if session.results.allSatisfy({ $0 != nil }) { endSession() }
    }

    private func endSession() {
        over = true
        recommended = Recommender.next(progress: .shared, lessons: LessonLibrary.shared.metas, reviewEvidence: GameLibrary.shared.missedTacticEvidence)
    }
}

/// Ten small tiles: the session, drawn as a board edge.
struct SessionTrack: View {
    let results: [Bool?]
    let current: Int
    var body: some View {
        HStack(spacing: 4) {
            ForEach(results.indices, id: \.self) { i in
                Rectangle()
                    .fill(results[i] == true ? Theme.good : results[i] == false ? Theme.warn : (i == current ? Theme.gold : Theme.hairline))
                    .frame(height: 4)
            }
        }
        .accessibilityElement().accessibilityLabel("Puzzle \(current + 1) de \(results.count)")
    }
}
