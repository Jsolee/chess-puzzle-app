import SwiftUI

/// First run. Not a picture of the app: you find a mate, your first stone takes its first colour, and you say how you play.
struct WelcomeView: View {
    var done: () -> Void
    @State private var board = BoardModel(position: Position(fen: "5k1r/2pQ1ppp/6q1/3R4/5b2/7P/PPP2PP1/4K2R w K - 1 21")!, orientation: .white)
    @State private var solved = false
    @State private var staged = false
    @State private var forged = 0.0

    var body: some View {
        ZStack {
            if staged { reward.transition(.opacity) } else { puzzle.transition(.opacity) }
        }
        .background(Theme.field.ignoresSafeArea())
        .onAppear {
            Sound.start()
            board.onMove = { [board] m in
                if board.position.applying(m).isCheckmate {
                    board.play(m)
                    board.interactive = false
                    board.reflex(from: m.to)
                    solved = true
                    // Solving it is your first day: the stone you see filling is the one waiting on Avui.
                    Progress.shared.trainToday()
                    Task {
                        try? await Task.sleep(for: .seconds(1.5))
                        withAnimation(Motion.state) { staged = true }
                        try? await Task.sleep(for: .milliseconds(500))
                        withAnimation(Motion.reward.speed(0.5)) { forged = Gem.forge(days: Progress.shared.trainedDays) }
                        Haptics.reflex()
                    }
                } else {
                    board.flashWrong(m.to)
                }
            }
        }
    }

    private var puzzle: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: "Scachs").font(Theme.label(15)).foregroundStyle(Theme.muted)
                Text(solved ? "Mat" : "Fes mat en una").font(Theme.title(34)).foregroundStyle(Theme.tin).contentTransition(.opacity)
                Text("Juguen les blanques. Mou la peça al tauler.").font(Theme.text(17)).foregroundStyle(Theme.quiet).opacity(solved ? 0 : 1)
            }
            .padding(.horizontal, 20).padding(.top, 24)
            .animation(Motion.state, value: solved)
            Spacer(minLength: 20)
            BoardView(board).boardFrame()
            Spacer(minLength: 20)
        }
        .frame(maxHeight: .infinity)
    }

    private var reward: some View {
        VStack(spacing: 0) {
            CaveStage(gem: .aquamarine, forged: forged)
            VStack(spacing: 6) {
                Text("La teva primera gemma").font(Theme.title(28)).foregroundStyle(Theme.tin)
                Text("Cada dia que entrenes l'omple una mica. Les sis són les sis peces.").font(Theme.text(16)).foregroundStyle(Theme.quiet)
                    .multilineTextAlignment(.center).padding(.horizontal, 32)
            }
            .padding(.top, -30)
            Spacer(minLength: 12)
            Text("Quant jugues?").font(Theme.text(15, .medium)).foregroundStyle(Theme.muted).padding(.bottom, 10)
            HStack(spacing: 8) {
                level("Començo", 1000); level("Jugo sovint", 1400); level("Competeixo", 1800)
            }
            .padding(.horizontal, 14).padding(.bottom, 12)
        }
        .ignoresSafeArea(edges: .top)
    }

    private func level(_ title: LocalizedStringKey, _ rating: Double) -> some View {
        Button {
            Progress.shared.setInitialRating(rating)
            done()
        } label: {
            // One size for the three, so none looks like the recommended one.
            Text(title).font(Theme.text(15, .semibold)).lineLimit(1).frame(maxWidth: .infinity)
        }
        .buttonStyle(.plaque(compact: true))
    }
}
