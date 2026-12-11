import SwiftUI

/// A game on the board: against a guardian, or two people passing the phone.
@MainActor @Observable final class PlayModel {
    let rival: Guardian?
    private(set) var game: GuardianGame
    let board = BoardModel()
    private(set) var thinking = false
    /// The engine failed to answer; the player can ask again.
    private(set) var stuck = false
    /// Seconds left to each side, when two play with a clock.
    private(set) var clock: [Double]?
    let increment: Double
    /// Turn the board to whoever moves.
    let flips: Bool
    /// The engine's view of the position, as White's share of the point.
    private(set) var share: Double = 0.5
    var showsShare = false {
        didSet {
            guard showsShare, !oldValue else { return }
            game.helps += 1
            game.keep()
            evaluate()
        }
    }
    /// The stored copy of the finished game, to review.
    private(set) var record: ImportedGame?
    private(set) var firstWin = false
    /// The guardian's pawn, won by beating it.
    private(set) var prize: Figure?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var helper: Task<Void, Never>?
    @ObservationIgnored private var ticking: Task<Void, Never>?
    @ObservationIgnored private var hint: Move?
    @ObservationIgnored private var begun = false

    var outcome: GuardianGame.Outcome? { game.outcome }
    var over: Bool { outcome != nil }
    var turn: Side { board.position.side }

    init(rival: Guardian, side: Side) {
        self.rival = rival
        let kept = GuardianGame.unfinished.flatMap { $0.guardian == rival.id ? $0 : nil }
        game = kept ?? GuardianGame(guardian: rival.id, side: side)
        increment = 0
        flips = false
    }

    /// Two on one phone, with `minutes` each and `increment` seconds a move, or no clock.
    init(minutes: Int?, increment: Int, flips: Bool) {
        rival = nil
        game = GuardianGame(guardian: "", side: .white)
        clock = minutes.map { [Double($0 * 60), Double($0 * 60)] }
        self.increment = Double(increment)
        self.flips = flips
    }

    /// Called when the screen is up: SwiftUI may build models it never shows, which must stay inert.
    func begin() {
        guard !begun else { return }
        begun = true
        board.orientation = game.side
        board.rival = rival.flatMap { $0.mineral.standsApart(from: Mineral.army, bottom: game.side) ? $0.mineral : nil }
        let (positions, moves) = game.replay
        board.set(positions[positions.count - 1], animated: false)
        board.lastMove = moves.last
        board.onMove = { [weak self] in self?.played($0) }
        AutoReview.shared.hold()
        goOn()
    }

    func close() {
        guard begun else { return }
        begun = false
        task?.cancel(); helper?.cancel(); ticking?.cancel()
        ticking = nil
        if rival != nil { game.keep() }
        AutoReview.shared.release()
    }

    /// Whatever the position asks for next.
    private func goOn() {
        guard !over else { finish(); return }
        board.interactive = rival == nil || turn == game.side
        if rival != nil && turn != game.side { answer() }
        tick()
    }

    private func played(_ m: Move) {
        guard !over else { return }
        clearHint()
        board.play(m)
        game.moves.append(m.uci)
        // The seconds added go to whoever has just moved.
        if var times = clock {
            times[turn == .white ? 1 : 0] += increment
            clock = times
        }
        if rival != nil { game.keep() }
        evaluate()
        if flips && !over {
            Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(450))
                guard let self, !self.over else { return }
                self.board.orientation = self.turn
                self.board.set(self.board.position, animated: false)
            }
        }
        goOn()
    }

    private func answer() {
        guard let rival else { return }
        thinking = true
        stuck = false
        board.interactive = false
        let position = board.position, previous = game.replay.moves.last, asked = ContinuousClock.now
        task?.cancel()
        task = Task { [weak self] in
            let move = await rival.reply(to: position, previous: previous)
            // Never faster than someone could have moved.
            try? await Task.sleep(until: asked + .milliseconds(Int.random(in: 550...1_000)))
            guard let self, !Task.isCancelled, self.board.position.fen == position.fen else { return }
            self.thinking = false
            guard let move else { self.stuck = true; return }
            self.board.play(move)
            self.game.moves.append(move.uci)
            self.game.keep()
            self.evaluate()
            self.goOn()
        }
    }

    func retry() {
        if stuck { answer() }
    }

    private func finish() {
        board.interactive = false
        board.promotion = nil
        thinking = false
        ticking?.cancel()
        game.keep()
        guard record == nil, game.moves.count >= 2 else { return }
        let you = String(localized: "Tu")
        record = game.record(you: rival == nil ? String(localized: "Blanques") : you,
                             rival: rival?.name ?? String(localized: "Negres"), mine: rival == nil ? nil : game.side)
        if let record { GameLibrary.shared.keep(record) }
        firstWin = Progress.shared.recordGame(against: rival?.id, won: rival != nil && game.won, stars: game.stars)
        if let rival, game.won {
            let pawn = Figure(piece: .pawn, mineral: rival.mineral)
            prize = Progress.shared.gifts.contains(pawn) ? pawn : nil
        }
        let celebrate = rival == nil ? outcome?.winner != nil : game.won
        if celebrate, let to = board.lastMove?.to { board.reflex(from: to) }
        WidgetSnapshot.write()
    }

    func resign() {
        guard !over else { return }
        task?.cancel()
        game.resigned = rival == nil ? turn : game.side
        finish()
    }

    func takeBack() {
        guard rival != nil, !game.moves.isEmpty else { return }
        task?.cancel()
        clearHint()
        thinking = false
        stuck = false
        game.takeBack()
        record = nil
        let (positions, moves) = game.replay
        board.set(positions[positions.count - 1], animated: true)
        board.lastMove = moves.last
        game.keep()
        evaluate()
        goOn()
    }

    /// First the piece to move, then where to.
    func askHint() {
        guard !over, !thinking else { return }
        if let hint {
            board.arrows = [BoardArrow(from: hint.from, to: hint.to, role: .best)]
            return
        }
        let position = board.position
        helper?.cancel()
        helper = Task { [weak self] in
            let lines = try? await Engine.shared.analyse(startFEN: position.fen, moves: [], multiPV: 1, nodes: Engine.budget(250_000), movetimeMs: 1_500, searchMoves: nil, onUpdate: nil)
            guard let self, !Task.isCancelled, self.board.position.fen == position.fen, let best = lines?.first?.pv.first else { return }
            self.hint = best
            self.game.helps += 1
            self.game.keep()
            self.board.hint = best.from
            Haptics.tap(0.3, sharpness: 0.4)
        }
    }

    private func clearHint() {
        helper?.cancel()
        hint = nil
        board.hint = nil
        board.arrows = []
    }

    private func evaluate() {
        guard showsShare else { return }
        let position = board.position
        Task { [weak self] in
            let lines = try? await Engine.shared.analyse(startFEN: position.fen, moves: [], multiPV: 1, nodes: Engine.budget(120_000), movetimeMs: 800, searchMoves: nil, onUpdate: nil)
            guard let self, self.board.position.fen == position.fen, let score = lines?.first?.score else { return }
            let mine = ExpectedPoints.of(score, rating: nil)
            withAnimation(Motion.state) { self.share = position.side == .white ? mine : 1 - mine }
        }
    }

    // MARK: The clock

    private func tick() {
        guard clock != nil, ticking == nil || ticking?.isCancelled == true, !game.moves.isEmpty else { return }
        ticking = Task { [weak self] in
            var last = ContinuousClock.now
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard let self, !self.over else { return }
                let now = ContinuousClock.now, passed = (now - last) / .seconds(1)
                last = now
                // A phone put down is not time spent: long gaps come from the app being away.
                guard passed < 1 else { continue }
                guard var times = self.clock else { return }
                let i = self.turn == .white ? 0 : 1
                // Read whole, written whole: reading it while writing it traps.
                times[i] = max(0, times[i] - passed)
                self.clock = times
                if times[i] == 0 {
                    self.game.flagged = self.turn
                    Haptics.wrong()
                    self.finish()
                }
            }
        }
    }
}

struct PlayView: View {
    @State var model: PlayModel
    var again: () -> Void = {}
    @Environment(\.dismiss) private var dismiss
    @State private var reviewing: ImportedGame?
    @State private var resigning = false
    @State private var cutting: Figure?

    var body: some View {
        VStack(spacing: 0) {
            top.padding(.horizontal, 14)
            player(.top).padding(.horizontal, 14).padding(.top, 6)
            Spacer(minLength: 6)
            BoardView(model.board).boardFrame()
            if model.showsShare { shareBar.padding(.horizontal, 14).padding(.top, 8) }
            Spacer(minLength: 6)
            player(.bottom).padding(.horizontal, 14)
            Spacer(minLength: 6)
            if model.over { ending.padding(.horizontal, 20).padding(.bottom, 8).transition(.move(edge: .bottom).combined(with: .opacity)) }
            else { tools }
        }
        .animation(Motion.state, value: model.over)
        .fieldBackground(light: model.rival?.mineral.light ?? Theme.gold)
        .fullScreenCover(item: $reviewing) { ReviewView(game: $0).laidOver() }
        .fullScreenCover(item: $cutting) { figure in CutView(gift: figure) { cutting = nil }.laidOver() }
        .confirmationDialog("Vols abandonar la partida?", isPresented: $resigning, titleVisibility: .visible) {
            Button("Abandona", role: .destructive) { model.resign() }
        }
        .onAppear { model.begin() }
        .onDisappear { if reviewing == nil && cutting == nil { model.close() } }
        .swipeBackFromEdgeOnly()
    }

    private var top: some View {
        HStack {
            BarButton(systemImage: "xmark", label: "Tanca") { dismiss() }
            Spacer()
            Text(verbatim: model.rival.map { String(localized: "Nivell \($0.level) de 12") } ?? String(localized: "Dos jugadors"))
                .font(Theme.text(15, .semibold)).foregroundStyle(Theme.muted)
            Spacer()
            if model.rival != nil {
                Button { model.showsShare.toggle() } label: {
                    Image(systemName: "chart.bar.xaxis").font(.system(size: 16, weight: .semibold)).foregroundStyle(model.showsShare ? Theme.good : Theme.tin)
                        .frame(width: 40, height: 40).glassEffect(.regular.interactive(), in: Circle()).frame(width: 44, height: 44)
                }
                .accessibilityLabel("Barra d'avantatge")
                .accessibilityAddTraits(model.showsShare ? .isSelected : [])
            } else {
                Color.clear.frame(width: 44, height: 44)
            }
        }
    }

    private enum Place { case top, bottom }

    /// Who sits there: face, name, what it is doing and what it has taken.
    private func player(_ place: Place) -> some View {
        let bottom = model.board.orientation
        let side = place == .bottom ? bottom : bottom.opposite
        let guardian = place == .top ? model.rival : nil
        let taken = side == .white ? model.game.captured.byWhite : model.game.captured.byBlack
        let lead = points(taken) - points(side == .white ? model.game.captured.byBlack : model.game.captured.byWhite)
        return HStack(spacing: 12) {
            if let guardian {
                GemView(subject: .figure(guardian.figure), moving: true).frame(width: 64, height: 64)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: guardian?.name ?? (model.rival != nil ? String(localized: "Tu") : side == .white ? String(localized: "Blanques") : String(localized: "Negres")))
                    .font(Theme.title(guardian != nil ? 19 : 16)).foregroundStyle(Theme.tin).lineLimit(1).minimumScaleFactor(0.7)
                if let guardian { status(guardian).font(Theme.text(13)).foregroundStyle(Theme.muted).lineLimit(2).fixedSize(horizontal: false, vertical: true) }
                HStack(spacing: -5) {
                    ForEach(Array(taken.enumerated()), id: \.offset) { _, kind in
                        PieceImage(piece: Piece(kind: kind, side: side.opposite)).frame(width: 20, height: 20)
                    }
                    if lead > 0 { Text(verbatim: "+\(lead)").font(Theme.text(12, .semibold)).foregroundStyle(Theme.muted).padding(.leading, 9) }
                }
                .frame(height: 20)
            }
            Spacer(minLength: 8)
            if let clock = model.clock { time(clock[side == .white ? 0 : 1], running: model.turn == side && !model.over) }
        }
        .frame(minHeight: 64)
        .accessibilityElement(children: .combine)
    }

    private func points(_ kinds: [PieceKind]) -> Int { kinds.reduce(0) { $0 + Guardian.value($1) } }

    private func status(_ guardian: Guardian) -> Text {
        if model.over { return Text(verbatim: "") }
        if model.thinking { return Text("Pensa") }
        if model.stuck { return Text("El motor no ha pogut pensar") }
        if model.board.position.inCheck { return Text("Escac") }
        if model.game.moves.count < 2 { return Text(verbatim: guardian.manner) }
        return Text("Et toca")
    }

    private func time(_ seconds: Double, running: Bool) -> some View {
        let s = Int(seconds.rounded(.up))
        return Text(verbatim: seconds < 10 ? String(format: "0:%04.1f", seconds) : String(format: "%d:%02d", s / 60, s % 60))
            .font(Theme.text(28, .semibold)).monospacedDigit()
            .foregroundStyle(seconds < 20 ? Theme.warn : running ? Theme.tin : Theme.muted)
            .padding(.horizontal, 12).frame(height: 48)
            .glassCard(tint: running ? Theme.good : .white, radius: 14)
    }

    private var shareBar: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color(hex: 0x2A2D3A))
                Capsule().fill(Theme.tin).frame(width: max(8, g.size.width * model.share))
            }
        }
        .frame(height: 6)
        .accessibilityElement()
        .accessibilityLabel("Avantatge de les blanques")
        .accessibilityValue(Text(verbatim: model.share.formatted(.percent.precision(.fractionLength(0)))))
    }

    private var tools: some View {
        Dock {
            if model.rival != nil {
                Button { model.takeBack() } label: { Label("Enrere", systemImage: "arrow.uturn.backward") }.buttonStyle(.tool)
                    .disabled(model.game.moves.count < 2)
                Button { model.askHint() } label: { Label("Pista", systemImage: "lightbulb.fill") }.buttonStyle(.tool)
                    .disabled(model.thinking)
            }
            if model.stuck {
                Button { model.retry() } label: { Label("Torna-ho a provar", systemImage: "arrow.clockwise") }.buttonStyle(.tool)
            }
            Spacer()
            Button { resigning = true } label: { Label("Abandona", systemImage: "flag.fill") }.buttonStyle(.tool)
                .disabled(model.game.moves.count < 2)
        }
    }

    private var ending: some View {
        VStack(spacing: 10) {
            Text(verbatim: title).font(Theme.title(30)).foregroundStyle(Theme.tin)
            if model.rival != nil && model.game.won {
                GemRating(stars: model.game.stars, colour: model.rival?.mineral.light ?? Theme.gold)
            }
            Text(verbatim: detail).font(Theme.text(14)).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
            if let prize = model.prize, Progress.shared.gifts.contains(prize) {
                Button { cutting = prize } label: { Text("Talla el peó \(prize.mineral.of)") }.buttonStyle(.plaque).modifier(Shine())
            }
            HStack(spacing: 10) {
                if let record = model.record {
                    Button { reviewing = record } label: { Text("Revisa-la") }.buttonStyle(.plaque(secondary: true))
                }
                Button { again() } label: { Text("Revenja") }.buttonStyle(.plaque)
            }
        }
    }

    private var title: String {
        switch model.outcome {
        case .checkmate(let winner), .resigned(let winner), .timeout(let winner):
            if model.rival == nil { return winner == .white ? String(localized: "Guanyen les blanques") : String(localized: "Guanyen les negres") }
            return winner == model.game.side ? String(localized: "L'has guanyada") : String(localized: "Aquesta vegada no")
        default: return String(localized: "Taules")
        }
    }

    private var detail: String {
        if model.firstWin { return String(localized: "Primera victòria: +2 punts per a la teva pedra") }
        switch model.outcome {
        case .checkmate: return String(localized: "Per escac i mat")
        case .resigned: return String(localized: "Per abandó")
        case .timeout: return String(localized: "S'ha acabat el temps")
        case .stalemate: return String(localized: "Rei ofegat")
        case .repetition: return String(localized: "La mateixa posició tres vegades")
        case .fiftyMoves: return String(localized: "Cinquanta jugades sense capturar ni moure peons")
        case .insufficientMaterial, nil: return String(localized: "No queda material per fer mat")
        }
    }
}

/// Up to three small stones: how cleanly a guardian was beaten.
struct GemRating: View {
    let stars: Int
    let colour: Color
    var size: CGFloat = 18

    var body: some View {
        HStack(spacing: size * 0.35) {
            ForEach(1...3, id: \.self) { i in
                Image(systemName: "diamond.fill").font(.system(size: size))
                    .foregroundStyle(i <= stars ? colour : .white.opacity(0.14))
                    .shadow(color: colour.opacity(i <= stars ? 0.8 : 0), radius: size * 0.25)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("\(stars) de 3 gemmes")
    }
}

/// Setting up a game for two on one phone.
struct FriendsView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("friendClock") private var time = 2
    @AppStorage("friendFlips") private var flips = true
    @State private var playing = false
    @State private var game = UUID()

    /// Minutes each and seconds added per move; none first.
    private static let times: [(Int?, Int)] = [(nil, 0), (3, 2), (10, 0), (15, 10)]

    var body: some View {
        VStack(spacing: 0) {
            CaveStage(subject: .figure(Mineral.sapphire.emblem)).padding(.bottom, -34)
            Text("Dos jugadors").font(Theme.title(32)).fontWidth(.expanded).foregroundStyle(Theme.tin).accessibilityAddTraits(.isHeader)
            Text("Un sol telèfon, un a cada banda.").font(Theme.text(15)).foregroundStyle(Theme.muted).padding(.top, 4)
            Spacer(minLength: 12)
            VStack(spacing: 14) {
                SectionPicker(items: [("Sense rellotge", 0), ("3 | 2", 1), ("10 min", 2), ("15 | 10", 3)], selection: $time)
                Toggle("Gira el tauler a cada jugada", isOn: $flips).font(Theme.text(16)).foregroundStyle(Theme.tin)
                Button { game = UUID(); playing = true } label: { Text("Comença") }.buttonStyle(.plaque)
            }
            .padding(.horizontal, 20).padding(.bottom, 10)
        }
        .ignoresSafeArea(edges: .top)
        .background(Theme.field.ignoresSafeArea())
        .overlay(alignment: .topLeading) { BarButton(systemImage: "xmark", label: "Tanca") { dismiss() }.padding(.horizontal, 14) }
        .navigationDestination(isPresented: $playing) {
            let (minutes, increment) = Self.times[min(max(time, 0), Self.times.count - 1)]
            PlayView(model: PlayModel(minutes: minutes, increment: increment, flips: flips)) { game = UUID() }.id(game).pushed()
        }
    }
}
