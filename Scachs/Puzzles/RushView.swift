import SwiftUI

/// Against the clock: puzzles that get harder, three mistakes and it is over.
@MainActor @Observable final class RushModel {
    enum Mode: String, CaseIterable, Identifiable {
        case three, five, survival
        var id: String { rawValue }
        var seconds: Double? { switch self { case .three: 180; case .five: 300; case .survival: nil } }
        var name: String {
            switch self {
            case .three: String(localized: "3 minuts")
            case .five: String(localized: "5 minuts")
            case .survival: String(localized: "Sense rellotge")
            }
        }
    }
    struct Done: Identifiable {
        let puzzle: Puzzle
        let solved: Bool
        var id: String { puzzle.id }
    }

    let board = BoardModel()
    private(set) var mode: Mode?
    private(set) var over = false
    private(set) var score = 0
    private(set) var strikes = 0
    private(set) var left: Double = 0
    private(set) var done: [Done] = []
    private(set) var record = false
    private(set) var turn: Side = .white
    @ObservationIgnored private var run: PuzzleRun?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var clock: Task<Void, Never>?

    static let strikesAllowed = 3

    /// The rating to look for after `score` solved: it starts where anyone can and climbs without stopping.
    nonisolated static func target(_ score: Int) -> Int { 600 + score * 55 }

    func start(_ mode: Mode) {
        stop()
        self.mode = mode
        score = 0; strikes = 0; done = []; over = false; record = false
        left = mode.seconds ?? 0
        #if DEBUG
        if ScreenshotScene.is("rush") { score = 14; strikes = 1 }
        #endif
        board.onMove = { [weak self] in self?.moved($0) }
        next()
        guard mode.seconds != nil else { return }
        clock = Task { [weak self] in
            var last = ContinuousClock.now
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard let self, !self.over else { return }
                let now = ContinuousClock.now, passed = (now - last) / .seconds(1)
                last = now
                // Time with the app away doesn't count.
                guard passed < 1 else { continue }
                self.left = max(0, self.left - passed)
                if self.left == 0 { self.finish() }
            }
        }
    }

    func stop() {
        task?.cancel(); clock?.cancel()
    }

    /// Leaving half way keeps what was done: a long untimed run is not thrown away.
    func leave() {
        stop()
        guard !over, let mode, score > 0 || strikes > 0 else { return }
        over = true
        Progress.shared.recordRush(mode.rawValue, score: score)
        WidgetSnapshot.write()
    }

    /// To the choice of time.
    func back() {
        stop()
        mode = nil
        over = false
    }

    private func next() {
        let seen = Set(done.map(\.puzzle.index))
        let target = Self.target(score) + Int.random(in: -40...40)
        let puzzle = PuzzleStore.shared.find(target: target, anyOf: nil) { seen.contains($0) || Progress.shared.played($0) }
            ?? PuzzleStore.shared.find(target: target, anyOf: nil) { seen.contains($0) }
        guard let puzzle else { finish(); return }
        run = PuzzleRun(puzzle)
        turn = puzzle.solverSide
        board.interactive = false
        board.orientation = puzzle.solverSide
        board.hint = nil; board.lastMove = nil
        board.set(puzzle.start, animated: false)
        task = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard let self, !Task.isCancelled else { return }
            self.board.play(puzzle.line[0])
            self.board.interactive = true
        }
    }

    private func moved(_ m: Move) {
        guard !over, var r = run else { return }
        let outcome = r.attempt(m, on: board.position)
        run = r
        switch outcome {
        case .correct(let reply):
            board.play(m)
            board.interactive = false
            task = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(260))
                guard let self, !Task.isCancelled else { return }
                if let reply { self.board.play(reply) }
                self.board.interactive = true
            }
        case .solved:
            board.play(m)
            board.interactive = false
            score += 1
            done.append(Done(puzzle: r.puzzle, solved: true))
            board.reflex(from: m.to, step: score)
            after(420)
        case .wrong:
            board.flashWrong(m.to)
            board.interactive = false
            strikes += 1
            done.append(Done(puzzle: r.puzzle, solved: false))
            // It comes back in your ordinary puzzles until you have it.
            Progress.shared.record(r.puzzle, solved: false, hinted: false, context: .rush)
            after(650)
        }
    }

    private func after(_ milliseconds: Int) {
        task = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(milliseconds))
            guard let self, !Task.isCancelled, !self.over else { return }
            if self.strikes >= Self.strikesAllowed { self.finish() } else { self.next() }
        }
    }

    private func finish() {
        guard !over, let mode else { return }
        stop()
        over = true
        board.interactive = false
        record = Progress.shared.recordRush(mode.rawValue, score: score)
        Haptics.crown()
        WidgetSnapshot.write()
    }
}

struct RushView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var model = RushModel()
    @State private var looking: RushModel.Done?

    var body: some View {
        Group {
            if model.mode == nil { doors }
            else if model.over { results }
            else { playing }
        }
        .animation(Motion.state, value: model.mode == nil)
        .animation(Motion.state, value: model.over)
        .fieldBackground(light: Mineral.topaz.light)
        .overlay(alignment: .topLeading) {
            BarButton(systemImage: "xmark", label: "Tanca") { dismiss() }.padding(.horizontal, 14)
        }
        .onDisappear { model.leave() }
        .swipeBackFromEdgeOnly()
        .sheet(item: $looking) { SolutionView(puzzle: $0.puzzle).laidOver() }
        #if DEBUG
        .onAppear { if ScreenshotScene.is("rush") { model.start(.three) } }
        #endif
    }

    private var doors: some View {
        VStack(spacing: 0) {
            CaveStage(subject: .rough(.topaz)).padding(.bottom, -34)
            Text("Contrarellotge").font(Theme.title(34)).fontWidth(.expanded).foregroundStyle(Theme.tin).accessibilityAddTraits(.isHeader)
            Text("Puzzles cada vegada més durs. Al tercer error s'ha acabat.").font(Theme.text(15)).foregroundStyle(Theme.muted)
                .multilineTextAlignment(.center).padding(.horizontal, 32).padding(.top, 6)
            Spacer(minLength: 12)
            VStack(spacing: 10) {
                ForEach(RushModel.Mode.allCases) { mode in
                    Button { model.start(mode) } label: {
                        HStack {
                            Text(verbatim: mode.name).font(Theme.title(20)).foregroundStyle(Theme.tin)
                            Spacer()
                            let best = Progress.shared.rushBest(mode.rawValue)
                            if best > 0 { Text("Rècord \(best)").font(Theme.text(14)).foregroundStyle(Theme.muted) }
                            Image(systemName: "play.fill").font(.system(size: 14, weight: .semibold)).foregroundStyle(Mineral.topaz.light)
                        }
                        .padding(.horizontal, 18).frame(minHeight: 58)
                        .glassCard(radius: 20)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.card)
                }
            }
            .padding(.horizontal, 16).padding(.bottom, 10)
        }
        .ignoresSafeArea(edges: .top)
    }

    private var playing: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: 48)
            HStack(alignment: .center) {
                Group {
                    if model.mode?.seconds != nil {
                        let s = Int(model.left.rounded(.up))
                        VStack(alignment: .leading, spacing: 0) {
                            Text(verbatim: String(format: "%d:%02d", s / 60, s % 60))
                                .foregroundStyle(model.left < 15 ? Theme.warn : Theme.tin)
                            // Red alone says nothing to everyone: the words say it too.
                            if model.left < 15 {
                                Text("Últims segons").font(Theme.text(12, .semibold)).foregroundStyle(Theme.warn).transition(.opacity)
                            }
                        }
                        .animation(Motion.state, value: model.left < 15)
                    } else {
                        Image(systemName: "infinity").foregroundStyle(Theme.muted)
                    }
                }
                .font(Theme.text(28, .semibold)).monospacedDigit()
                .frame(maxWidth: .infinity, alignment: .leading)
                Text(verbatim: "\(model.score)").font(.system(size: 64, weight: .bold)).fontWidth(.expanded).foregroundStyle(Theme.tin)
                    .contentTransition(.numericText()).animation(Motion.reward, value: model.score)
                    .accessibilityLabel("\(model.score) resolts")
                HStack(spacing: 6) {
                    ForEach(0..<RushModel.strikesAllowed, id: \.self) { i in
                        Image(systemName: i < model.strikes ? "xmark" : "diamond.fill")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(i < model.strikes ? Theme.warn : .white.opacity(0.22))
                            .contentTransition(.symbolEffect(.replace))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
                .accessibilityElement()
                .accessibilityLabel("\(model.strikes) errors de 3")
            }
            .padding(.horizontal, 18)
            Spacer(minLength: 8)
            BoardView(model.board).boardFrame()
            Text(model.turn == .white ? "Juguen les blanques" : "Juguen les negres").font(Theme.title(20)).foregroundStyle(Theme.tin).padding(.top, 14)
            Spacer(minLength: 8)
        }
    }

    private var results: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: 56)
            Text(model.record ? "Nou rècord" : "S'ha acabat").font(Theme.title(24)).foregroundStyle(model.record ? Mineral.topaz.light : Theme.tin)
            Text(verbatim: "\(model.score)").font(.system(size: 120, weight: .bold)).fontWidth(.expanded).foregroundStyle(Theme.tin)
            Text("\(model.mode?.name ?? "") · rècord \(Progress.shared.rushBest(model.mode?.rawValue ?? ""))").font(Theme.text(15)).foregroundStyle(Theme.muted)
            ScrollView {
                // Every puzzle of the run; a missed one opens its solution.
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 6), spacing: 8) {
                    ForEach(model.done) { d in
                        Button { looking = d } label: {
                            Image(systemName: d.solved ? "checkmark" : "xmark").font(.system(size: 16, weight: .bold))
                                .foregroundStyle(d.solved ? Theme.good : Theme.warn)
                                .frame(maxWidth: .infinity, minHeight: 48)
                                .glassCard(tint: d.solved ? Theme.good : Theme.warn, radius: 12)
                        }
                        .buttonStyle(.card)
                        .accessibilityLabel(d.solved ? Text("Resolt, \(d.puzzle.rating)") : Text("Fallat, \(d.puzzle.rating)"))
                    }
                }
                .padding(16)
                StoneRow().padding(.horizontal, 16)
            }
            .scrollBounceBehavior(.basedOnSize)
            VStack(spacing: 4) {
                Button { if let mode = model.mode { model.start(mode) } } label: { Text("Una altra") }.buttonStyle(.plaque)
                Button("Canvia de temps") { model.back() }.font(Theme.text(16, .semibold)).foregroundStyle(Theme.muted).frame(minHeight: 44)
            }
            .padding(.horizontal, 20).padding(.bottom, 6)
        }
    }
}

/// One puzzle played through, to see what was there.
struct SolutionView: View {
    let puzzle: Puzzle
    @State private var board = BoardModel()
    @State private var task: Task<Void, Never>?

    var body: some View {
        VStack(spacing: 14) {
            Text(verbatim: ThemeNames.primary(of: puzzle.themes)).font(Theme.title(22)).foregroundStyle(Theme.tin).padding(.top, 28)
            BoardView(board).boardFrame()
            Button { play() } label: { Label("Torna-la a veure", systemImage: "arrow.counterclockwise") }
                .font(Theme.text(16, .semibold)).foregroundStyle(Theme.tin).frame(minHeight: 44)
            Spacer()
        }
        .fieldBackground()
        .presentationDragIndicator(.visible)
        .onAppear(perform: play)
        .onDisappear { task?.cancel() }
    }

    private func play() {
        task?.cancel()
        board.interactive = false
        board.orientation = puzzle.solverSide
        board.lastMove = nil
        board.set(puzzle.start, animated: false)
        task = Task {
            for m in puzzle.line {
                try? await Task.sleep(for: .milliseconds(850))
                guard !Task.isCancelled else { return }
                board.play(m)
            }
        }
    }
}
