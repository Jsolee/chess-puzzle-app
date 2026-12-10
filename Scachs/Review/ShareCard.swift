import SwiftUI

/// The summary as a picture to send: the cave, the two accuracies and what the game was.
struct ShareCard: View {
    let game: ImportedGame
    let review: GameReview
    let gem: Mineral

    var body: some View {
        VStack(spacing: 14) {
            Text(verbatim: review.opening.map { OpeningNames.local($0.name) } ?? String(localized: "Revisió"))
                .font(.system(size: 22, weight: .bold)).foregroundStyle(.white).multilineTextAlignment(.center).lineLimit(2)
            Text(verbatim: "\(game.result) · \(game.date.formatted(.dateTime.day().month(.wide).year()))")
                .font(.system(size: 13, weight: .medium)).foregroundStyle(.white.opacity(0.6))
            Spacer(minLength: 0)
            HStack(spacing: 26) {
                figure(game.white, review.white.accuracy, mine: game.mySide == .white)
                figure(game.black, review.black.accuracy, mine: game.mySide == .black)
            }
            Spacer(minLength: 0)
            Text(verbatim: "Scachs").font(.system(size: 20, weight: .heavy)).foregroundStyle(.white)
        }
        .padding(26)
        .frame(width: 360, height: 450)
        .background(alignment: .top) { Cave(gem: gem).frame(width: 360).opacity(0.8) }
        .background(Color(hex: 0x030306))
        .environment(\.colorScheme, .dark)
    }

    private func figure(_ name: String, _ accuracy: Double?, mine: Bool) -> some View {
        let colour = mine ? Color(hex: 0x3FE39A) : Color(hex: 0x9C8CFF)
        return VStack(spacing: 10) {
            ZStack {
                Circle().stroke(.white.opacity(0.12), lineWidth: 9)
                Circle().trim(from: 0, to: (accuracy ?? 0) / 100).stroke(colour, style: StrokeStyle(lineWidth: 9, lineCap: .round)).rotationEffect(.degrees(-90))
                Text(verbatim: accuracy.map { $0.formatted(.number.precision(.fractionLength(1))) } ?? "–")
                    .font(.system(size: 30, weight: .bold)).foregroundStyle(.white)
            }
            .frame(width: 116, height: 116)
            Text(verbatim: name).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }
}
