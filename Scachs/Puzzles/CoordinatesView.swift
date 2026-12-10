import SwiftUI

/// Learn the board by heart: a square is named, you touch it, thirty seconds.
struct CoordinatesView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var board = BoardModel(position: Position(fen: "4k3/8/8/8/8/8/8/4K3 w - - 0 1") ?? .start)
    @State private var asked: Square = 0
    @State private var score = 0
    @State private var left = 0.0
    @State private var finished = false
    @State private var record = false
    @State private var clock: Task<Void, Never>?
    @AppStorage("coordinatesSide") private var black = false

    private static let seconds = 30.0
    private var running: Bool { left > 0 }

    var body: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: 56)
            Group {
                if running { Text(verbatim: squareName(asked)).font(.system(size: 76, weight: .bold)).fontWidth(.expanded).contentTransition(.opacity) }
                else if finished { Text(verbatim: "\(score)").font(.system(size: 76, weight: .bold)).fontWidth(.expanded) }
                else { Text("Coordenades").font(Theme.title(34)).fontWidth(.expanded) }
            }
            .foregroundStyle(Theme.tin).frame(height: 96)
            Group {
                if running { Text("\(score) encerts · \(Int(left.rounded(.up))) s") }
                else if finished { record ? Text("Nou rècord") : Text("encerts · rècord \(Progress.shared.coordinatesBest)") }
                else { Text("Toca la casella que et dic. Trenta segons.") }
            }
            .font(Theme.text(15)).foregroundStyle(Theme.muted).monospacedDigit()
            Spacer(minLength: 12)
            // No letters on the edge: that is the point.
            BoardView(board, showCoordinates: false).boardFrame()
            Spacer(minLength: 12)
            if !running {
                VStack(spacing: 10) {
                    SectionPicker(items: [("Blanques", false), ("Negres", true)], selection: $black)
                    Button(action: start) { finished ? Text("Una altra") : Text("Comença") }.buttonStyle(.plaque)
                }
                .padding(.horizontal, 20).padding(.bottom, 8)
            }
        }
        .fieldBackground()
        .overlay(alignment: .topLeading) { BarButton(systemImage: "xmark", label: "Tanca") { dismiss() }.padding(.horizontal, 14) }
        .onAppear { board.interactive = false; board.orientation = black ? .black : .white }
        .onChange(of: black) { board.orientation = black ? .black : .white; board.set(board.position, animated: false) }
        .onDisappear { clock?.cancel() }
    }

    private func start() {
        score = 0; finished = false; left = Self.seconds
        board.orientation = black ? .black : .white
        board.onTapSquare = { tap($0) }
        ask()
        clock?.cancel()
        clock = Task {
            while !Task.isCancelled && left > 0 {
                try? await Task.sleep(for: .milliseconds(100))
                guard !Task.isCancelled else { return }
                left = max(0, left - 0.1)
            }
            guard !Task.isCancelled else { return }
            board.onTapSquare = nil
            board.marks = []
            finished = true
            record = Progress.shared.recordCoordinates(score)
            Haptics.crown()
        }
    }

    private func ask() {
        var next = Int.random(in: 0..<64)
        while next == asked { next = Int.random(in: 0..<64) }
        asked = next
        UIAccessibility.post(notification: .announcement, argument: squareName(next))
    }

    private func tap(_ s: Square) {
        guard running else { return }
        if s == asked {
            score += 1
            board.marks = [BoardMark(square: s, role: .good)]
            Haptics.tap(0.6, sharpness: 0.7); Sound.place()
            ask()
        } else {
            board.marks = []
            board.flashWrong(s)
        }
    }
}
