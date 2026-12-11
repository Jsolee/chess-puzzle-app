import SwiftUI

@MainActor @Observable final class ReviewModel {
    let game: ImportedGame
    let board = BoardModel()
    var review: GameReview?
    var replay: GameReplay?
    var running = false
    var progress = 0.0
    var liveEvals: [Score?] = []
    var failure: String?
    /// Leaving the walk stops its search, which would otherwise keep the engine from anyone else for seconds.
    var walking = false { didSet { if !walking { engineTask?.cancel() } } }
    var ply = 0 { didSet { engineTask?.cancel(); analysisRun += 1; lines = []; countAnalysis() } }
    /// A board earned just now by analysing, waiting to be shown.
    var unlocked: PieceSet?
    @ObservationIgnored private var seen: Set<Int> = []
    @ObservationIgnored private var dwell: Task<Void, Never>?
    var lines: [EngineLine] = []
    var showLines = false
    /// Moves tried on the board from a position of the game, each judged by the engine once it has looked.
    var branch: [Step] = []
    /// How many of the branch's moves are on the board.
    var branchAt = 0
    struct Step { var move: Move; var san: String; var after: Position; var verdict: BranchVerdict? }
    var retrying = false
    var retryState: RetryState = .idle
    var retryIdea: String?
    var showingLine = false
    /// The ply of your move to go back and play from, when asked.
    var replayFrom: Int?
    enum RetryState { case idle, thinking, wrong, right }
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var engineTask: Task<Void, Never>?
    @ObservationIgnored private var lineTask: Task<Void, Never>?
    @ObservationIgnored private var analysisRun = 0
    @ObservationIgnored private var retryHints = 0
    /// Moments already put to you, so walking back and forth doesn't ask twice.
    @ObservationIgnored private var asked: Set<Int> = []
    @ObservationIgnored private var holdsAuto = false
    @ObservationIgnored private var ratings = Ratings()
    @ObservationIgnored private var branchRoot = Position.start
    /// The game ply whose position the branch grows from, when it does.
    @ObservationIgnored private var branchRootPly: Int?
    @ObservationIgnored private var searches: [Position: [EngineLine]] = [:]

    init(game: ImportedGame) {
        self.game = game
        board.orientation = game.mySide ?? .white
        board.interactive = false
    }

    private var pgn: PGNGame? { PGN.parse(game.pgn).first }
    var move: GameReview.ReviewedMove? { ply > 0 ? review?.moves[safe: ply - 1] : nil }
    var graph: [Double?] {
        if let g = review?.graph, !g.isEmpty { return g }
        return liveEvals.enumerated().map { i, s in s.map { Accuracy.winPercent($0) } }
    }

    func start() {
        guard review == nil, task == nil else { return }
        guard let pgn, let r = try? GameReplay(pgn) else { failure = String(localized: "Aquesta partida no es pot llegir."); return }
        replay = r
        ratings = Ratings(game: pgn, fallback: Int(Progress.shared.rating))
        board.set(r.positions[0], animated: false)
        if let saved = GameLibrary.shared.review(for: game.id), saved.isComplete { review = saved.relocalized(replay: r); return }
        runEngine(pgn)
    }

    private func runEngine(_ pgn: PGNGame) {
        running = true; failure = nil
        if !holdsAuto { holdsAuto = true; AutoReview.shared.hold() }
        let ratings = Ratings(game: pgn, fallback: Int(Progress.shared.rating))
        let id = game.id
        task = Task { [weak self] in
            do {
                let result = try await ReviewEngine.review(game: pgn, ratings: ratings, evals: { e in
                    Task { @MainActor in self?.liveEvals = e; self?.followEngine() }
                }, progress: { p in
                    Task { @MainActor in self?.progress = p }
                })
                guard let self else { return }
                try? GameLibrary.shared.save(result, for: id)
                withAnimation(.easeOut(duration: 0.3)) { self.review = result; self.running = false }
                Haptics.place()
            } catch is CancellationError {
                self?.running = false
            } catch {
                self?.running = false
                self?.failure = String(localized: "L'anàlisi s'ha aturat. Torna-ho a provar.")
            }
            self?.task = nil
        }
    }

    /// The board replays the game as the engine reads it, so the wait has something to watch.
    private func followEngine() {
        guard let r = replay, !walking else { return }
        let done = liveEvals.prefix { $0 != nil }.count - 1
        if done > ply, done < r.positions.count, ply < r.moves.count, board.position == r.positions[ply] {
            board.play(r.moves[ply], quiet: true)
            ply += 1
        }
    }

    func stop() {
        task?.cancel(); task = nil; engineTask?.cancel(); lineTask?.cancel(); dwell?.cancel()
        if holdsAuto { holdsAuto = false; AutoReview.shared.release() }
    }
    func retryEngine() { if let pgn { runEngine(pgn) } }

    // MARK: Walking through

    func beginWalk() { walking = true; visit(firstKey() ?? 1) }
    func openMoment(_ target: Int) { walking = true; visit(target) }

    /// Stopping on a handful of positions is what makes a day of analysis. A position passed over while scrubbing doesn't count.
    private func countAnalysis() {
        dwell?.cancel()
        guard walking, let r = replay else { return }
        let here = ply, needed = min(6, r.moves.count)
        dwell = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.2))
            guard !Task.isCancelled, let self, self.walking, self.ply == here else { return }
            self.seen.insert(here)
            guard self.seen.count >= needed else { return }
            if let set = Progress.shared.recordAnalysis() { self.unlocked = set }
            if self.review?.moves.contains(where: { $0.side == self.game.mySide && ($0.moveClass == .brilliant || $0.moveClass == .great) }) == true { Progress.shared.recordFind() }
        }
    }

    /// Going to a key moment of your own asks before it tells: seeing the answer on demand costs real learning.
    /// Stepping through by hand stays free, so nothing is ever hidden behind a question.
    private func visit(_ target: Int) {
        guard game.mySide != nil, let m = review?.moves[safe: target - 1], m.side == game.mySide, m.bestMove != nil,
              let c = m.moveClass, [.mistake, .miss, .blunder].contains(c), asked.insert(target).inserted else { go(target); return }
        branch = []; branchAt = 0
        ply = target
        beginRetry()
    }
    private func firstKey() -> Int? { review?.moves.first { $0.isKey }.map { $0.ply + 1 } }

    func go(_ target: Int, sound: Bool = true) {
        guard let r = replay else { return }
        let n = max(0, min(r.positions.count - 1, target))
        lineTask?.cancel(); showingLine = false
        retrying = false; retryState = .idle; branch = []; branchAt = 0; board.hint = nil
        board.interactive = true
        board.onMove = { [weak self] m in self?.exploreMove(m) }
        if n == ply + 1, board.position == r.positions[ply] {
            board.play(r.moves[ply], quiet: !sound)
        } else {
            board.set(r.positions[n], animated: abs(n - ply) < 6)
            board.lastMove = n > 0 ? r.moves[n - 1] : nil
        }
        ply = n
        decorate()
        if showLines { think() }
    }

    func decorate() {
        if !branch.isEmpty {
            guard branchAt > 0, let v = branch[branchAt - 1].verdict else { board.arrows = []; board.marks = []; board.badge = nil; return }
            board.arrows = v.note.arrows; board.marks = v.note.marks; board.badge = (branch[branchAt - 1].move.to, v.moveClass)
            return
        }
        guard let m = move else { board.arrows = []; board.marks = []; board.badge = nil; return }
        board.arrows = m.coach?.arrows ?? []
        board.marks = m.coach?.marks ?? []
        if let c = m.moveClass, let mv = Move(uci: m.uci) { board.badge = (mv.to, c) } else { board.badge = nil }
    }

    func next() { branch.isEmpty ? go(ply + 1) : stepBranch(to: branchAt + 1) }
    func previous() { branch.isEmpty ? go(ply - 1, sound: false) : branchAt == 0 ? backToGame() : stepBranch(to: branchAt - 1) }
    func nextKey() {
        if let k = review?.moves.first(where: { $0.isKey && $0.ply + 1 > ply }) { visit(k.ply + 1) } else { go((replay?.positions.count ?? 1) - 1) }
    }

    func showBest() {
        guard let m = move, let b = m.bestMove else { return }
        lineTask?.cancel(); showingLine = false
        if let r = replay { board.set(r.positions[ply - 1], animated: true); board.lastMove = nil }
        board.badge = nil; board.marks = []
        board.arrows = [BoardArrow(from: b.from, to: b.to, role: .best)]
    }

    /// The Show button: plays the coach's line on the board, then waits.
    func playCoachLine() {
        guard let m = move, let note = m.coach, let r = replay else { return }
        lineTask?.cancel()
        showingLine = true
        let start = note.lineStartsAfterMove ? r.positions[ply] : r.positions[ply - 1]
        board.set(start, animated: true); board.arrows = []; board.badge = nil; board.marks = []
        lineTask = Task { [weak self] in
            for mv in note.line {
                try? await Task.sleep(for: .milliseconds(620))
                guard !Task.isCancelled, let self else { return }
                self.board.play(mv)
            }
        }
    }
    func hideCoachLine() { lineTask?.cancel(); showingLine = false; go(ply, sound: false); }

    // MARK: Retry

    var canRetry: Bool {
        guard let m = move, let c = m.moveClass, m.bestMove != nil else { return false }
        return [.inaccuracy, .mistake, .miss, .blunder].contains(c) && (game.mySide == nil || m.side == game.mySide)
    }

    func beginRetry() {
        guard let r = replay, ply > 0 else { return }
        lineTask?.cancel(); showingLine = false; engineTask?.cancel(); lines = []; showLines = false
        retrying = true; retryState = .idle; retryIdea = nil; retryHints = 0
        board.hint = nil
        board.set(r.positions[ply - 1], animated: true)
        board.arrows = []; board.marks = []; board.badge = nil; board.lastMove = nil
        board.interactive = true
        board.onMove = { [weak self] m in self?.retryMove(m) }
    }

    /// The idea first, then the piece. The move itself only comes from asking for it.
    func retryHint() {
        guard let m = move, let best = m.bestMove, let r = replay else { return }
        retryHints += 1
        if retryHints == 1, let tag = GameLibrary.motifTag(on: r.positions[ply - 1], line: m.bestLine) {
            retryIdea = ThemeNames.name(tag)
        } else {
            board.hint = best.from
            Haptics.tap(0.2, sharpness: 0.3)
        }
    }

    private func retryMove(_ m: Move) {
        board.hint = nil
        engineTask?.cancel()
        guard let r = replay, let rm = move, let best = rm.evalBefore else { return }
        let isBest = rm.bestMove == m
        board.play(m)
        board.interactive = false
        if isBest { accept(m); return }
        retryState = .thinking
        let rating = rm.side == .white ? r.game.tags["WhiteElo"].flatMap(Int.init) : r.game.tags["BlackElo"].flatMap(Int.init)
        let bestForMover = rm.side == .white ? best : best.flipped
        engineTask = Task { [weak self] in
            let ok = (try? await RetryCheck.check(m, startFEN: r.startFEN, moves: Array(r.moves.prefix(rm.ply)), best: bestForMover, rating: rating)) ?? false
            guard let self, !Task.isCancelled else { return }
            if ok { self.accept(m) } else {
                self.retryState = .wrong
                self.board.flashWrong(m.to)
                try? await Task.sleep(for: .milliseconds(520))
                guard !Task.isCancelled else { return }
                self.board.set(r.positions[rm.ply], animated: true); self.board.lastMove = nil
                self.board.interactive = true
            }
        }
    }

    private func accept(_ m: Move) {
        retryState = .right
        board.reflex(from: m.to)
    }

    // MARK: Free analysis

    func toggleLines() {
        guard retryState != .thinking else { return }
        showLines.toggle()
        think()
    }

    /// A move on the board starts a branch, or grows it from the move shown, dropping what came after.
    private func exploreMove(_ m: Move) {
        let before = board.position
        if branch.isEmpty {
            branchRoot = before
            branchRootPly = replay.flatMap { r in [ply, ply - 1].first { r.positions.indices.contains($0) && r.positions[$0] == before } }
        }
        branch.removeSubrange(branchAt...)
        branch.append(Step(move: m, san: before.san(m), after: before.applying(m)))
        branchAt = branch.count
        board.play(m)
        decorate()
        think()
    }

    func stepBranch(to target: Int) {
        let n = max(0, min(branch.count, target))
        guard n != branchAt else { return }
        if n == branchAt + 1 { board.play(branch[branchAt].move) } else {
            board.set(n == 0 ? branchRoot : branch[n - 1].after, animated: abs(n - branchAt) < 6)
            board.lastMove = n > 0 ? branch[n - 1].move : nil
        }
        branchAt = n
        decorate()
        think()
    }

    /// White's score where the board stands in the branch, once the engine has looked.
    var branchEval: Score? {
        if branchAt > 0, let v = branch[branchAt - 1].verdict { return v.evalAfter }
        return searches[board.position]?.first.map { $0.score.whitePOV(sideToMove: board.position.side) }
    }

    /// Taps on a candidate line play its first move as a variation, to look further from there.
    func tryCandidate(_ line: EngineLine) {
        guard !retrying, let m = line.pv.first, board.position.isLegal(m) else { return }
        exploreMove(m)
    }

    func backToGame() { go(ply, sound: false) }

    /// One queue for the engine: the branch's verdicts, oldest first, then the open-ended look for the lines.
    private func think() {
        engineTask?.cancel()
        analysisRun += 1
        let run = analysisRun
        lines = searches[board.position] ?? []
        engineTask = Task { [weak self] in
            while let i = self?.branch.firstIndex(where: { $0.verdict == nil }) {
                guard let v = await self?.judge(i), !Task.isCancelled, self?.analysisRun == run else { return }
                self?.branch[i].verdict = v
                self?.decorate()
                if let me = self, me.lines.isEmpty { me.lines = me.searches[me.board.position] ?? [] }
            }
            // What the board shows, which isn't always the game's position: a best-move preview or a coach line.
            guard self?.showLines == true, let fen = self?.board.position.fen else { return }
            let result = try? await Engine.shared.analyse(startFEN: fen, moves: [], multiPV: 3, nodes: nil, movetimeMs: 15000, searchMoves: nil) { lines in
                Task { @MainActor in if self?.analysisRun == run { self?.lines = lines } }
            }
            if let result, !Task.isCancelled, self?.analysisRun == run { self?.lines = result }
        }
    }

    private func judge(_ i: Int) async -> BranchVerdict? {
        guard let r = replay, branch.indices.contains(i) else { return nil }
        let step = branch[i]
        let before = i == 0 ? branchRoot : branch[i - 1].after
        guard let b = await search(before), let a = await search(step.after),
              branch.indices.contains(i), branch[i].after == step.after else { return nil }
        var trail = [branchRoot], moves: [Move] = []
        if let k = branchRootPly { trail = Array(r.positions[...k]); moves = Array(r.moves[..<k]) }
        trail += branch[..<i].map(\.after); moves += branch[..<i].map(\.move)
        var previous: MoveFacts.Previous?
        if trail.count > 1 {
            let earlier = trail[trail.count - 2], game = review?.moves[safe: trail.count - 2]
            previous = MoveFacts.Previous(
                before: earlier, move: moves[moves.count - 1],
                epLost: (i > 0 ? branch[i - 1].verdict?.epLost : game?.epLost) ?? 0,
                evalBefore: i > 0 ? searches[earlier]?.first?.score.flipped : game?.evalBefore?.whitePOV(sideToMove: before.side))
        }
        return BranchJudge.judge(trail: trail, moves: moves, move: step.move, rating: ratings.rating(for: before.side),
                                 before: b, after: a, previous: previous)
    }

    private func search(_ p: Position) async -> [EngineLine]? {
        if let s = searches[p] { return s }
        guard let lines = try? await Engine.shared.analyse(
            startFEN: p.fen, moves: [], multiPV: 3, nodes: Engine.budget(BranchJudge.nodes),
            movetimeMs: BranchJudge.movetimeMs, searchMoves: nil, onUpdate: nil), !lines.isEmpty, !Task.isCancelled else { return nil }
        searches[p] = lines
        return lines
    }
}

extension Array { subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil } }

private struct ReplayStart: Identifiable { let ply: Int; var id: Int { ply } }

struct ReviewView: View {
    @State private var model: ReviewModel
    @Environment(\.dismiss) private var dismiss
    init(game: ImportedGame) { _model = State(initialValue: ReviewModel(game: game)) }

    var body: some View {
        Group {
            if model.walking, model.review != nil { WalkthroughView(model: model) }
            else if let r = model.review { ReviewSummary(model: model, review: r) }
            else { ReviewProgress(model: model) }
        }
        .fieldBackground(light: light)
        .safeAreaBar(edge: .top, spacing: 0) {
            if model.walking, model.review != nil {
                WalkHeader(model: model) { dismiss() }
            } else {
                TopBar(title: Text("Revisió")) { BarButton(systemImage: "chevron.left", label: "Enrere") { dismiss() } } trailing: { EmptyView() }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .preference(key: TabBarHidden.self, value: true)
        .overlay {
            if let set = model.unlocked {
                UnlockView(set: set) { withAnimation(.easeOut(duration: 0.3)) { model.unlocked = nil } }.transition(.opacity)
            }
        }
        .fullScreenCover(item: Binding(get: { model.replayFrom.map(ReplayStart.init) }, set: { model.replayFrom = $0?.ply })) { start in
            if let replay = model.replay { ReplayGameView(game: model.game, replay: replay, ply: start.ply) }
        }
        .onAppear {
            model.start()
            #if DEBUG
            if ScreenshotScene.is("unlock") { model.unlocked = .wood }
            if ScreenshotScene.is("walk") {
                let wanted = UserDefaults.standard.integer(forKey: "walkPly")
                model.openMoment(wanted > 0 ? wanted : model.review?.moves.first { $0.isKey }.map { $0.ply + 1 } ?? 1)
            }
            #endif
        }
        .onDisappear { model.stop() }
        // Once you stop on a move, feel what it was worth.
        .onChange(of: model.ply) { _, ply in
            guard model.walking, model.branch.isEmpty else { return }
            Task {
                try? await Task.sleep(for: .milliseconds(160))
                // A retry hides the verdict on purpose, so the hand mustn't give it away.
                if model.ply == ply, !model.retrying, let verdict = model.move?.moveClass { Haptics.verdict(verdict) }
            }
        }
    }

    /// The room takes the colour of what is on screen: the result in the summary, the verdict on each move.
    private var light: Color {
        let violet = Color(hex: 0x6A55E0)
        if model.walking {
            if model.retrying { return model.retryState == .right ? Theme.good : violet }
            if !model.branch.isEmpty { return model.branch[safe: model.branchAt - 1]?.verdict?.moveClass.fill ?? violet }
            return model.move?.moveClass?.fill ?? violet
        }
        // The summary brings its own cave.
        return model.review == nil ? violet : Theme.field
    }
}

/// While the engine works: a ring that closes, the landscape drawing itself, the game replaying underneath.
struct ReviewProgress: View {
    let model: ReviewModel
    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                ZStack {
                    Circle().stroke(.white.opacity(0.10), lineWidth: 7)
                    Circle().trim(from: 0, to: max(0.01, model.progress))
                        .stroke(AngularGradient(colors: [Color(hex: 0x6A55E0), Color(hex: 0xC9C1FF), .white], center: .center), style: StrokeStyle(lineWidth: 7, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .shadow(color: Color(hex: 0x9C8CFF).opacity(0.8), radius: 8)
                        .animation(.easeOut(duration: 0.4), value: model.progress)
                    Text(verbatim: "\(Int(model.progress * 100)) %").font(Theme.title(24)).foregroundStyle(Theme.tin).contentTransition(.numericText())
                }
                .frame(width: 96, height: 96)
                Text("Analitzant").font(Theme.title(30)).foregroundStyle(Theme.tin)
                EvalGraph(values: paddedGraph).frame(height: 84).wireFrame().padding(.horizontal, 16)
                BoardView(model.board, showCoordinates: false).boardFrame()
                if let f = model.failure {
                    Text(verbatim: f).font(Theme.text(16)).foregroundStyle(Theme.warn)
                    Button("Torna-ho a provar") { model.retryEngine() }.buttonStyle(.plaque(compact: true))
                } else {
                    Text("Stockfish corre al teu iPhone. Pots sortir: seguirà on ho ha deixat.").font(Theme.text(15)).foregroundStyle(Theme.muted)
                        .multilineTextAlignment(.center).padding(.horizontal, 28)
                }
            }
            .padding(.vertical, 12)
        }
        .scrollBounceBehavior(.basedOnSize)
    }
    private var paddedGraph: [Double?] {
        let g = model.graph
        let n = model.replay?.positions.count ?? g.count
        return g + Array(repeating: nil, count: max(0, n - g.count))
    }
}

struct ReviewSummary: View {
    @State private var studying: OpeningRef?
    let model: ReviewModel
    let review: GameReview
    private static let order: [MoveClass] = [.brilliant, .great, .best, .excellent, .good, .book, .inaccuracy, .mistake, .miss, .blunder]
    private static let telling: Set<MoveClass> = [.brilliant, .great, .miss, .blunder, .mistake]
    @State private var allClasses = false
    @State private var showDetails = false
    @State private var card: Image?
    /// Rings and graph draw themselves once, on arrival.
    @State private var drawn = false
    /// The tactic that cost you most in this game.
    @State private var missed: String?
    @State private var drilling = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                VStack(spacing: 2) {
                    if let opening = review.opening {
                        // The name is the way to the opening itself.
                        Button { studying = OpeningRef(name: opening.name, side: model.game.mySide) } label: {
                            (Text(verbatim: OpeningNames.local(opening.name) + " ") + Text(Image(systemName: "book.fill")).font(.system(size: 14)).foregroundStyle(Theme.gold))
                                .font(Theme.title(20)).foregroundStyle(Theme.tin)
                                .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.75)
                                .frame(minHeight: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Mira l'obertura")
                    } else {
                        Text("Revisió").font(Theme.title(20)).foregroundStyle(Theme.tin)
                    }
                    Text(verbatim: "\(model.game.result) · \(model.game.date.formatted(.dateTime.day().month(.wide)))")
                        .font(Theme.text(14, .medium)).foregroundStyle(Theme.muted)
                }
                .frame(maxWidth: .infinity)
                duel
                verdict
                EvalGraph(values: review.graph, marks: keyMarks, onTap: { model.openMoment($0) })
                    .frame(height: 86)
                    .mask(alignment: .leading) { Rectangle().scaleEffect(x: drawn ? 1 : 0.001, anchor: .leading) }
                    .wireFrame()
                if !moments.isEmpty { momentStrip }
                if let missed { drill(missed) }
            }
            .padding(16)
            .background(alignment: .top) { Cave(gem: resultStone).opacity(0.75).padding(.top, -110) }
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaBar(edge: .bottom, spacing: 0) {
            HStack(spacing: 10) {
                Button { showDetails = true } label: {
                    Image(systemName: "chart.bar.fill").font(.system(size: 18, weight: .semibold)).foregroundStyle(Theme.tin)
                        .frame(width: 54, height: 54).glassEffect(.regular.interactive(), in: Circle())
                }
                .accessibilityLabel("Detalls de la partida")
                Button { model.beginWalk() } label: { Label("Revisa la partida", systemImage: "play.fill") }.buttonStyle(.plaque)
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
        }
        .sheet(isPresented: $showDetails) { details }
        .sheet(item: $studying) { OpeningPage(opening: $0).presentationDragIndicator(.visible) }
        .fullScreenCover(isPresented: $drilling) { if let missed { PuzzleView(focus: [missed]) } }
        .onAppear {
            missed = model.game.mySide.flatMap { GameLibrary.worst(GameLibrary.evidence(in: review, side: $0), times: 1)?.tag }
            Haptics.count(1.1, after: 0.15)
            withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 1.1).delay(0.15)) { drawn = true }
        }
    }

    /// One line, so the summary stays one screen.
    private func drill(_ tag: String) -> some View {
        Button { drilling = true } label: {
            HStack(spacing: 10) {
                Image(systemName: "scope").font(.system(size: 18, weight: .semibold)).foregroundStyle(Theme.warn)
                Text("\(ThemeNames.name(tag)): 3 puzzles").font(Theme.text(16, .semibold)).foregroundStyle(Theme.tin).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 4)
                Manicule()
            }
            .panel(padding: 10).contentShape(Rectangle())
        }
        .buttonStyle(.card)
    }

    /// Counts, phases and what you can do with the game: a page of its own, so the summary stays one screen.
    private var details: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 8) {
                    SectionTitle("Les jugades")
                    table.padding(.horizontal, 14).padding(.vertical, 6).glassCard()
                }
                if !review.phases.isEmpty { phases }
                AnalysisStreakCard()
                if let card {
                    ShareLink(item: card, preview: SharePreview("\(model.game.white) – \(model.game.black)", image: card)) {
                        Label("Comparteix el resum", systemImage: "photo").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.plaque)
                }
                HStack(spacing: 10) {
                    ShareLink(item: model.game.pgn, preview: SharePreview("\(model.game.white) – \(model.game.black)")) {
                        Label("Comparteix el PGN", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
                    }
                    Button { showDetails = false; model.replayFrom = review.moves.first { $0.isKey && $0.side == model.game.mySide }?.ply ?? 0 } label: {
                        Label("Torna-la a jugar", systemImage: "arrow.clockwise").frame(maxWidth: .infinity)
                    }
                }
                .buttonStyle(.plaque(secondary: true, compact: true))
                Text("Etiquetes i precisió calculades per aquesta app amb \(review.engine.name). Poden no coincidir amb les d'altres serveis.")
                    .font(Theme.text(13)).foregroundStyle(Theme.muted)
            }
            .padding(16).padding(.top, 12)
        }
        .fieldBackground()
        .presentationDragIndicator(.visible)
        .task {
            let renderer = ImageRenderer(content: ShareCard(game: model.game, review: review, gem: resultStone))
            renderer.scale = 3
            card = renderer.uiImage.map(Image.init(uiImage:))
        }
    }

    private var keyMarks: [(ply: Int, cls: MoveClass)] {
        review.moves.compactMap { m in
            guard let c = m.moveClass, Self.telling.contains(c) else { return nil }
            return (m.ply + 1, c)
        }
    }

    // MARK: The two accuracies, face to face

    private var duel: some View {
        HStack(alignment: .top, spacing: 12) {
            ring(model.game.white, review.white, white: true)
            ring(model.game.black, review.black, white: false)
        }
    }

    private func ring(_ name: String, _ p: GameReview.PlayerReview, white: Bool) -> some View {
        let won = model.game.result == (white ? "1-0" : "0-1")
        let mine = model.game.mySide == (white ? .white : .black)
        let colors: [Color] = mine ? [Color(hex: 0x0F8F6A), Color(hex: 0x3FE39A), Color(hex: 0xD8FFEC)] : [Color(hex: 0x4A3FA8), Color(hex: 0x9C8CFF), Color(hex: 0xEDEAFF)]
        return VStack(spacing: 8) {
            ZStack {
                Circle().stroke(.white.opacity(0.09), lineWidth: 10)
                Circle().trim(from: 0, to: drawn ? CGFloat((p.accuracy ?? 0) / 100) : 0.001)
                    .stroke(AngularGradient(colors: colors, center: .center, startAngle: .zero, endAngle: .degrees(360 * (p.accuracy ?? 100) / 100)),
                            style: StrokeStyle(lineWidth: 10, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .shadow(color: colors[1].opacity(0.75), radius: 9)
                VStack(spacing: 0) {
                    // From zero, so the figure rolls up with its ring.
                    Text(verbatim: p.accuracy.map { (drawn ? $0 : 0).formatted(.number.precision(.fractionLength(1))) } ?? "–").font(Theme.title(34)).foregroundStyle(Theme.tin)
                        .contentTransition(.numericText())
                    Text("Precisió").font(Theme.text(12)).foregroundStyle(Theme.muted)
                }
            }
            .frame(width: 112, height: 112)
            HStack(spacing: 6) {
                Circle().fill(white ? Color.white : Color(hex: 0x15132A)).frame(width: 11, height: 11)
                    .overlay(Circle().strokeBorder(.white.opacity(0.5), lineWidth: 1))
                Text(verbatim: name).font(Theme.text(15, .semibold)).foregroundStyle(Theme.tin).lineLimit(1)
                if won { Image(systemName: "crown.fill").font(.system(size: 12)).foregroundStyle(Color(hex: 0xFFD27A)).accessibilityLabel("Guanyador") }
            }
            if let r = p.gameRating {
                Text("Nivell d'aquesta partida: \(r)").font(Theme.text(12.5)).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private var resultStone: Mineral {
        switch (model.game.result, model.game.mySide) {
        case ("1-0", .white?), ("0-1", .black?): .emerald
        case ("1-0", .black?), ("0-1", .white?): .ruby
        case ("1/2-1/2", _): .sapphire
        default: .amethyst
        }
    }

    /// The figures in a sentence: who played better, and the move that cost you most.
    @ViewBuilder private var verdict: some View {
        if let side = model.game.mySide,
           let mine = (side == .white ? review.white : review.black).accuracy,
           let theirs = (side == .white ? review.black : review.white).accuracy {
            let worst = review.moves.filter { $0.side == side && ($0.moveClass.map(Self.telling.contains) ?? false) && $0.moveClass != .brilliant && $0.moveClass != .great }
                .max { $0.epLost < $1.epLost }
            VStack(spacing: 4) {
                Text(abs(mine - theirs) < 0.05 ? "Heu jugat amb la mateixa precisió." : mine > theirs ? "Has jugat amb més precisió que el rival." : "El rival ha jugat amb més precisió.")
                if let worst {
                    Button { model.openMoment(worst.ply + 1) } label: {
                        Text("El que més et va costar: la jugada \(worst.ply / 2 + 1).").foregroundStyle(Theme.gold)
                    }
                    .buttonStyle(.plain)
                    .frame(minHeight: 32)
                }
            }
            .font(Theme.text(16, .medium)).foregroundStyle(Theme.tin).multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: The moments that mattered

    private var moments: [GameReview.ReviewedMove] { review.moves.filter { m in m.moveClass.map(Self.telling.contains) ?? false } }

    private var momentStrip: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle("Els moments", detail: Text(verbatim: "\(moments.count)"))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(moments) { m in
                        let c = m.moveClass ?? .good
                        Button { model.openMoment(m.ply + 1) } label: {
                            VStack(spacing: 6) {
                                MoveClassBadge(cls: c, size: 36)
                                SANText(san: m.san, size: 19).foregroundStyle(Theme.tin)
                                Text(verbatim: "\(m.ply / 2 + 1)\(m.side == .white ? "." : "…") · \(m.side == model.game.mySide ? String(localized: "tu") : String(localized: "rival"))")
                                    .font(Theme.text(12)).foregroundStyle(Theme.muted).lineLimit(1).minimumScaleFactor(0.7)
                            }
                            .frame(width: 96).padding(.vertical, 9)
                            .glassCard(tint: c.fill)
                        }
                        .buttonStyle(.card)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Text(verbatim: "\(c.displayName), \(m.san)"))
                        .accessibilityAddTraits(.isButton)
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 4)
            }
            .padding(.horizontal, -16)
        }
    }

    // MARK: Counts

    /// Each class as two bars facing each other, one per player, on the same scale. Empty classes stay out until asked for.
    private var table: some View {
        let counts = Self.order.map { (c: $0, w: review.white.counts[$0] ?? 0, b: review.black.counts[$0] ?? 0) }
        let top = CGFloat(max(counts.map { max($0.w, $0.b) }.max() ?? 1, 1))
        let shown = allClasses ? counts : counts.filter { $0.w + $0.b > 0 }
        return VStack(spacing: 0) {
            ForEach(shown, id: \.c) { r in
                HStack(spacing: 8) {
                    count(r.w, r.c, .leading)
                    bar(r.w, of: top, r.c.fill).frame(maxWidth: .infinity, alignment: .trailing)
                    VStack(spacing: 2) {
                        MoveClassBadge(cls: r.c, size: 30)
                        Text(verbatim: r.c.displayName).font(Theme.text(12)).foregroundStyle(Theme.muted).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .frame(width: 92)
                    bar(r.b, of: top, r.c.fill).frame(maxWidth: .infinity, alignment: .leading)
                    count(r.b, r.c, .trailing)
                }
                .padding(.vertical, 7)
                .accessibilityElement(children: .combine)
            }
            if counts.contains(where: { $0.w + $0.b == 0 }) {
                Button { withAnimation(.easeOut(duration: 0.2)) { allClasses.toggle() } } label: {
                    Text(allClasses ? "Amaga les classes buides" : "Mostra les deu classes").font(Theme.text(14, .semibold)).foregroundStyle(Theme.gold).frame(minHeight: 44)
                }
            }
        }
    }

    private func count(_ n: Int, _ c: MoveClass, _ edge: Alignment) -> some View {
        Text(verbatim: "\(n)").font(Theme.title(20)).foregroundStyle(n > 0 ? c.fill : Theme.muted.opacity(0.6)).fixedSize().frame(minWidth: 24, alignment: edge)
    }

    private func bar(_ n: Int, of top: CGFloat, _ color: Color) -> some View {
        Capsule().fill(color).frame(width: n > 0 ? max(8, 74 * CGFloat(n) / top) * (drawn ? 1 : 0.05) : 0, height: 5)
            .shadow(color: color.opacity(0.8), radius: 4)
    }

    private var phases: some View {
        HStack(spacing: 10) {
            ForEach(review.phases) { ph in
                VStack(spacing: 8) {
                    Text(verbatim: ph.phase.displayName).font(Theme.text(13, .semibold)).foregroundStyle(Theme.tin).lineLimit(1).minimumScaleFactor(0.7)
                    HStack(spacing: 10) {
                        phaseBadge(ph.white, white: true)
                        phaseBadge(ph.black, white: false)
                    }
                }
                .frame(maxWidth: .infinity).padding(.vertical, 12).padding(.horizontal, 4)
                .glassCard(radius: 18)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func phaseBadge(_ g: GameReview.PhaseReview.Grade, white: Bool) -> some View {
        VStack(spacing: 5) {
            if let c = g.grade { MoveClassBadge(cls: c, size: 28) } else { Text(verbatim: "–").foregroundStyle(Theme.muted).frame(width: 28, height: 28) }
            Circle().fill(white ? Color.white : Color(hex: 0x15132A)).frame(width: 7, height: 7).overlay(Circle().strokeBorder(.white.opacity(0.5), lineWidth: 0.8))
        }
    }
}

/// The walkthrough's bar is the game itself: its landscape between the way back and the way to the summary.
private struct WalkHeader: View {
    let model: ReviewModel
    let back: () -> Void
    var body: some View {
        HStack(spacing: 4) {
            BarButton(systemImage: "chevron.left", label: "Enrere", action: back)
            EvalGraph(values: model.review?.graph ?? [], marks: marks, current: model.ply, onScrub: { i in
                // A firmer knock as you drag across a moment that mattered.
                if i != model.ply { model.go(i, sound: false); marks.contains { $0.ply == i } ? Haptics.place() : Haptics.step() }
            })
            .frame(height: 44).wireFrame()
            BarButton(systemImage: "list.bullet", label: "Resum") { model.walking = false }
        }
        .padding(.horizontal, 6).padding(.vertical, 4)
    }
    private var marks: [(ply: Int, cls: MoveClass)] {
        (model.review?.moves ?? []).compactMap { m in
            guard let c = m.moveClass, [.brilliant, .great, .miss, .blunder, .mistake].contains(c) else { return nil }
            return (m.ply + 1, c)
        }
    }
}

struct WalkthroughView: View {
    @Bindable var model: ReviewModel
    @AppStorage("branchTried") private var branchTried = false
    @State private var studying: OpeningRef?

    var body: some View {
        GeometryReader { screen in
        // What is above the board keeps one height whatever it says, so the board never moves as the moves go by.
        // Never so short that the explanation has no room: a small phone scrolls instead.
        let coachHeight = min(210, max(172, screen.size.height - screen.size.width - 76))
        ScrollView {
        VStack(spacing: 0) {
            coach.frame(maxWidth: .infinity, alignment: .topLeading).frame(height: coachHeight, alignment: .topLeading).clipped()
                .manuscript(verdictTint).padding(.horizontal, 10).padding(.top, 2).padding(.bottom, 10)
                .animation(.easeOut(duration: 0.25), value: model.ply)
            HStack(spacing: 6) {
                EvalBar(winPercent: currentWin, label: evalLabel, flipped: model.board.orientation == .black).frame(width: 9).padding(.vertical, 6)
                BoardView(model.board)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .shadow(color: .black.opacity(0.55), radius: 16, y: 10)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 6)
            if model.showLines { engineLines }
            Group { if model.branch.isEmpty { moveStrip } else { branchStrip } }.padding(.top, 10)
            if !branchTried, model.branch.isEmpty, !model.retrying {
                Text("Mou qualsevol peça per explorar una altra jugada.").font(Theme.text(14)).foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.top, 6)
            }
        }
        .padding(.bottom, 12)
        }
        .scrollBounceBehavior(.basedOnSize)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { controls }
        .onChange(of: model.branch.isEmpty) { _, empty in if !empty { branchTried = true } }
        .sheet(item: $studying) { OpeningPage(opening: $0).presentationDragIndicator(.visible) }
    }

    private var verdictTint: Color {
        if model.retrying { return model.retryState == .right ? Theme.good : .white }
        if !model.branch.isEmpty { return model.branch[safe: model.branchAt - 1]?.verdict?.moveClass.fill ?? .white }
        return model.move?.moveClass?.fill ?? .white
    }

    private func verdictHeader(_ cls: MoveClass?, san: String, id: Int, eval: String?) -> some View {
        HStack(spacing: 12) {
            if let cls {
                MoveClassBadge(cls: cls, size: 46).id(id).transition(.scale(scale: 0.5).combined(with: .opacity))
            }
            VStack(alignment: .leading, spacing: 0) {
                SANText(san: san, size: 28).foregroundStyle(Theme.tin)
                if let cls { Text(verbatim: cls.displayName).font(Theme.title(16)).foregroundStyle(cls.fill).lineLimit(1).minimumScaleFactor(0.7) }
            }
            Spacer(minLength: 4)
            if let eval { evalChip(eval) }
        }
    }

    private func link(_ title: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon).font(Theme.text(14, .semibold)).foregroundStyle(Theme.tin)
                .lineLimit(1).minimumScaleFactor(0.75)
                .padding(.horizontal, 12).frame(minHeight: 36)
                .background(Capsule().fill(.white.opacity(0.11)))
                .overlay(Capsule().strokeBorder(Theme.rule, lineWidth: 1))
                .frame(minHeight: 44)
        }
        .buttonStyle(.plain)
    }

    private var currentWin: Double {
        if !model.branch.isEmpty, let e = model.branchEval { return Accuracy.winPercent(e) }
        // While it's your turn to try, the bar must not give away how the played move turned out.
        let shown = model.retrying ? max(model.ply - 1, 0) : model.ply
        guard let g = model.review?.graph, shown < g.count, let v = g[shown] else { return 50 }
        return v
    }

    private var evalLabel: String {
        if !model.branch.isEmpty { return model.branchEval?.whiteLabel(sideToMove: .white) ?? "" }
        guard let e = model.retrying ? model.move?.evalBefore : model.move?.evalAfter else { return "" }
        return e.whiteLabel(sideToMove: .white)
    }

    @ViewBuilder private var coach: some View {
        if model.retrying {
            VStack(alignment: .leading, spacing: 8) {
                Text(retryTitle).font(Theme.title(24)).foregroundStyle(Theme.tin)
                if let idea = model.retryIdea, model.retryState != .right {
                    Text("Pensa en això: \(idea).").font(Theme.text(15, .medium)).foregroundStyle(Theme.quiet)
                }
                HStack(spacing: 8) {
                    if model.retryState == .idle || model.retryState == .wrong {
                        link(String(localized: "Una pista"), "lightbulb.fill") { model.retryHint() }
                    }
                    if model.retryState == .wrong {
                        link(String(localized: "Mostra la millor"), "star.fill") { model.go(model.ply, sound: false); model.showBest() }
                    }
                    link(model.retryState == .right ? String(localized: "Mira què va passar") : String(localized: "Passa"), "arrow.right") { model.backToGame() }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else if !model.branch.isEmpty {
            branchCoach
        } else if let m = model.move {
            VStack(alignment: .leading, spacing: 6) {
                verdictHeader(m.moveClass, san: m.san, id: m.ply, eval: m.evalAfter?.whiteLabel(sideToMove: .white))
                if let t = m.coach?.text, !t.isEmpty {
                    ScrollView { SANText.prose(t, size: 15.5).font(Theme.text(15.5, .medium)).foregroundStyle(Theme.quiet).accessibilityLabel(t).frame(maxWidth: .infinity, alignment: .leading) }
                        .scrollBounceBehavior(.basedOnSize)
                }
                // The buttons stay at the foot, where the thumb left them.
                Spacer(minLength: 0)
                HStack(spacing: 8) {
                    if let s = m.coach?.show, !(m.coach?.line.isEmpty ?? true) {
                        link(model.showingLine ? String(localized: "Amaga") : s.title, model.showingLine ? "eye.slash.fill" : "eye.fill") {
                            model.showingLine ? model.hideCoachLine() : model.playCoachLine()
                        }
                    }
                    if model.canRetry { link(String(localized: "Torna-la a jugar"), "play.fill") { model.replayFrom = m.ply } }
                    if m.moveClass == .book, let opening = model.review?.opening {
                        link(String(localized: "Mira l'obertura"), "book.fill") { studying = OpeningRef(name: opening.name, side: model.game.mySide) }
                    }
                }
            }
        } else {
            Text("Posició inicial").font(Theme.title(24)).foregroundStyle(Theme.tin).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// The analysis board: the move tried, how the engine rates it, and why, in the review's own words.
    private var branchCoach: some View {
        let step = model.branch[safe: model.branchAt - 1]
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label("Variant", systemImage: "arrow.triangle.branch").font(Theme.title(16)).foregroundStyle(Theme.gold)
                Spacer()
                link(String(localized: "Torna a la partida"), "arrow.uturn.backward") { model.backToGame() }
            }
            if let step {
                verdictHeader(step.verdict?.moveClass, san: step.san, id: 1000 + model.branchAt, eval: model.branchEval?.whiteLabel(sideToMove: .white))
            } else if let e = model.branchEval {
                evalChip(e.whiteLabel(sideToMove: .white))
            }
            if let t = step?.verdict?.note.text {
                ScrollView { SANText.prose(t, size: 15.5).font(Theme.text(15.5, .medium)).foregroundStyle(Theme.quiet).accessibilityLabel(t).frame(maxWidth: .infinity, alignment: .leading) }
                    .scrollBounceBehavior(.basedOnSize)
            } else {
                Text(step == nil ? "Mou qualsevol peça per explorar una altra jugada." : "El motor pensa").font(Theme.text(15.5)).foregroundStyle(Theme.muted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func evalChip(_ label: String) -> some View {
        Text(verbatim: label).font(Theme.title(18)).foregroundStyle(Theme.tin).contentTransition(.numericText())
            .padding(.horizontal, 11).padding(.vertical, 5).background(Capsule().fill(.black.opacity(0.35))).overlay(Capsule().strokeBorder(Theme.rule, lineWidth: 1))
    }

    private var retryTitle: LocalizedStringKey {
        switch model.retryState {
        case .idle: "Troba una jugada millor"
        case .thinking: "Mirant-ho"
        case .wrong: "Aquesta no"
        case .right: "Ben trobat"
        }
    }

    private var engineLines: some View {
        VStack(alignment: .leading, spacing: 3) {
            ForEach(model.lines, id: \.multipv) { l in
                Button { model.tryCandidate(l) } label: {
                    HStack(spacing: 8) {
                        Text(verbatim: scoreLabel(l)).font(Theme.text(14, .semibold)).foregroundStyle(Theme.gold).frame(width: 46, alignment: .leading)
                        Text(verbatim: sanLine(l)).font(Theme.text(14)).foregroundStyle(Theme.tin).lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: 30).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            if model.lines.isEmpty { Text("El motor pensa").font(Theme.text(14)).foregroundStyle(Theme.quiet) }
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 14).padding(.vertical, 8).glassCard(radius: 16).padding(.horizontal, 10).padding(.top, 10)
    }

    private func scoreLabel(_ l: EngineLine) -> String { l.score.whiteLabel(sideToMove: model.board.position.side) }
    private func sanLine(_ l: EngineLine) -> String {
        var p = model.board.position; var out: [String] = []
        for m in l.pv.prefix(7) { guard p.isLegal(m) else { break }; out.append(p.san(m)); p = p.applying(m) }
        return out.joined(separator: " ")
    }

    private var moveStrip: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 2) {
                    ForEach(model.review?.moves ?? []) { m in
                        Button { model.go(m.ply + 1) } label: {
                            chip(m.side == .white ? "\(m.ply / 2 + 1)." : nil, m.san, m.moveClass, current: m.ply + 1 == model.ply)
                        }
                        .buttonStyle(.plain).id(m.ply + 1)
                    }
                }
                .padding(.horizontal, 12)
            }
            .onChange(of: model.ply) { _, p in withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(max(p, 1), anchor: .center) } }
        }
        .frame(height: 40)
    }

    /// The branch's moves in place of the game's, numbered from where it left the game.
    private var branchStrip: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 2) {
                    ForEach(Array(model.branch.enumerated()), id: \.offset) { i, s in
                        // Full moves count up after Black's, so a White move's number is the one after it.
                        let white = s.after.side == .black
                        Button { model.stepBranch(to: i + 1) } label: {
                            chip(white ? "\(s.after.fullmoveNumber)." : i == 0 ? "\(s.after.fullmoveNumber - 1)…" : nil,
                                 s.san, s.verdict?.moveClass, current: i + 1 == model.branchAt)
                        }
                        .buttonStyle(.plain).id(i + 1)
                    }
                }
                .padding(.horizontal, 12)
            }
            .onChange(of: model.branchAt) { _, p in withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(max(p, 1), anchor: .center) } }
        }
        .frame(height: 40)
    }

    private func chip(_ number: String?, _ san: String, _ cls: MoveClass?, current: Bool) -> some View {
        HStack(spacing: 3) {
            if let number { Text(verbatim: number).font(Theme.text(13)).foregroundStyle(Theme.muted) }
            SANText(san: san, size: 15).foregroundStyle(Theme.tin)
            if let c = cls, ![.best, .excellent, .good, .book, .forced].contains(c) { MoveClassBadge(cls: c, size: 17) }
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(Capsule().fill(.white.opacity(current ? 0.17 : 0)))
        .overlay(Capsule().strokeBorder(current ? Theme.rule : .clear, lineWidth: 1))
    }

    /// The tools under the board: the engine, the best move, a retry, step back and forward, and the next key moment in gold.
    private var controls: some View {
        let m = model.move
        let cls = m?.moveClass
        let canBest = m?.bestMove != nil && cls != .best && cls != .book && cls != .forced && model.branch.isEmpty && !model.retrying
        return Dock {
            Button { model.toggleLines() } label: { Label("Motor", systemImage: "cpu") }.buttonStyle(.tool(on: model.showLines, iconOnly: true))
            Button { model.showBest() } label: { Label("La millor", systemImage: "star.fill") }.buttonStyle(.tool(iconOnly: true)).disabled(!canBest)
            Button { model.beginRetry() } label: { Label("Reintenta", systemImage: "arrow.clockwise") }.buttonStyle(.tool(iconOnly: true)).disabled(!model.canRetry)
            Spacer(minLength: 0)
            Button { model.previous() } label: { Image(systemName: "chevron.left").font(.system(size: 18, weight: .semibold)).frame(width: 32, height: 46) }
                .foregroundStyle(Theme.tin).accessibilityLabel("Jugada anterior")
            Button { model.next() } label: { Image(systemName: "chevron.right").font(.system(size: 18, weight: .semibold)).frame(width: 32, height: 46) }
                .foregroundStyle(Theme.tin).accessibilityLabel("Jugada següent")
            Button { model.nextKey() } label: { Text("Següent clau") }.buttonStyle(.plaque(compact: true))
        }
    }
}

/// SAN with figurines, so notation needs no translation. The string stays plain SAN for VoiceOver.
struct SANText: View {
    let san: String
    var size: CGFloat = 16
    var body: some View {
        Self.text(san, size: size).font(Theme.text(size, .medium)).accessibilityLabel(san)
    }
    static func text(_ san: String, size: CGFloat) -> Text {
        guard let first = san.first, "KQRBN".contains(first) else { return Text(verbatim: san) }
        let letter = ["K": "k", "Q": "q", "R": "r", "B": "b", "N": "n"][String(first)]!
        let image = figurine(letter, size: size)
        return Text("\(Image(uiImage: image).renderingMode(.template))\(Text(verbatim: String(san.dropFirst())))")
    }
    /// Running text with SAN inside it: every piece letter becomes its figurine, so a sentence needs no translated notation.
    static func prose(_ text: String, size: CGFloat) -> Text {
        let pattern = /\b[KQRBN][a-h1-8]?x?[a-h][1-8](?:=[QRBN])?[+#]?/
        var out = Text(verbatim: "")
        var rest = Substring(text)
        while let m = rest.firstMatch(of: pattern) {
            out = Text("\(out)\(Text(verbatim: String(rest[..<m.range.lowerBound])))\(Self.text(String(m.output), size: size))")
            rest = rest[m.range.upperBound...]
        }
        return Text("\(out)\(Text(verbatim: String(rest)))")
    }

    private static var cache: [String: UIImage] = [:]
    private static func figurine(_ letter: String, size: CGFloat) -> UIImage {
        let key = "\(letter)\(size)"
        if let c = cache[key] { return c }
        let base = PieceImage.load("fig" + letter)
        let h = size * 1.02, w = h * base.size.width / max(base.size.height, 1)
        let img = UIGraphicsImageRenderer(size: CGSize(width: w, height: h)).image { _ in base.draw(in: CGRect(x: 0, y: 0, width: w, height: h)) }
            .withRenderingMode(.alwaysTemplate).withBaselineOffset(fromBottom: size * 0.1)
        cache[key] = img
        return img
    }
}
