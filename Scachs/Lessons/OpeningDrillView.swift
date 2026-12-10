import SwiftUI

/// An opening from memory: you play your side of the line, the app the other. Clean runs come back later and later.
struct OpeningDrillView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var entry: OpeningEntry?
    @State private var board = BoardModel()
    @State private var ply = 0
    @State private var slips = 0
    @State private var missed = false
    @State private var done = false
    @State private var task: Task<Void, Never>?
    @State private var entries: [OpeningEntry] = []

    var body: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: 52)
            Text(verbatim: entry?.meta.title ?? "").font(Theme.title(26)).foregroundStyle(Theme.tin).multilineTextAlignment(.center)
                .lineLimit(2).minimumScaleFactor(0.7).padding(.horizontal, 20)
            Text(entry?.side == .black ? "De memòria, amb negres" : "De memòria, amb blanques").font(Theme.text(14)).foregroundStyle(Theme.muted)
            HStack(spacing: 4) {
                ForEach(0..<(entry?.moves.count ?? 0), id: \.self) { i in
                    Capsule().fill(i < ply ? Theme.good : .white.opacity(0.14)).frame(height: 4)
                }
            }
            .padding(.horizontal, 24).padding(.top, 12)
            .accessibilityElement().accessibilityLabel("Jugada \(ply) de \(entry?.moves.count ?? 0)")
            Spacer(minLength: 10)
            BoardView(board).boardFrame()
            status.font(Theme.title(20)).foregroundStyle(missed ? Theme.warn : Theme.tin).multilineTextAlignment(.center).padding(.top, 14).padding(.horizontal, 20)
            Spacer(minLength: 10)
            if done {
                VStack(spacing: 4) {
                    Button(action: another) { Text("Una altra obertura") }.buttonStyle(.plaque)
                    Button("Repeteix aquesta", action: begin).font(Theme.text(16, .semibold)).foregroundStyle(Theme.muted).frame(minHeight: 44)
                }
                .padding(.horizontal, 20).padding(.bottom, 6)
            }
        }
        .fieldBackground(light: Mineral.topaz.light)
        .overlay(alignment: .topLeading) { BarButton(systemImage: "xmark", label: "Tanca") { dismiss() }.padding(.horizontal, 14) }
        .onAppear {
            guard entry == nil else { return }
            entries = OpeningEntry.all
            let due = Progress.shared.openingToDrill(entries.map(\.id))
            entry = entries.first { $0.id == due }
            begin()
        }
        .onDisappear { task?.cancel() }
    }

    private var status: Text {
        if done { return slips == 0 ? Text("Sencera i sense cap error") : Text("Feta. Demà hi tornem") }
        if missed, let san = expected.map({ board.position.san($0) }) { return Text("La línia segueix amb \(san)") }
        return yours ? Text("La teva jugada") : Text(" ")
    }

    private var yours: Bool { board.position.side == entry?.side }
    private var expected: Move? {
        guard let entry, ply < entry.moves.count else { return nil }
        return board.position.move(uci: entry.moves[ply])
    }

    private func begin() {
        task?.cancel()
        ply = 0; slips = 0; missed = false; done = false
        board.orientation = entry?.side ?? .white
        board.arrows = []; board.lastMove = nil
        board.set(.start, animated: true)
        board.onMove = { moved($0) }
        goOn()
    }

    private func goOn() {
        guard let move = expected else { finish(); return }
        board.interactive = yours
        guard !yours else { return }
        task = Task {
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            board.play(move)
            ply += 1
            goOn()
        }
    }

    private func moved(_ m: Move) {
        guard let move = expected else { return }
        if m == move {
            missed = false
            board.arrows = []
            board.play(m)
            ply += 1
            goOn()
        } else {
            board.flashWrong(m.to)
            // The first slip shows the move, so the line is learnt and not guessed.
            if !missed { slips += 1 }
            missed = true
            board.arrows = [BoardArrow(from: move.from, to: move.to, role: .best)]
        }
    }

    private func finish() {
        guard let entry, !done else { return }
        done = true
        board.interactive = false
        Progress.shared.recordDrill(entry.id, clean: slips == 0)
        if let to = board.lastMove?.to, slips == 0 { board.reflex(from: to) }
    }

    private func another() {
        let rest = entries.map(\.id).filter { $0 != entry?.id }
        entry = entries.first { $0.id == Progress.shared.openingToDrill(rest) }
        begin()
    }
}
