import SwiftUI

/// First run, after the welcome: the real app, one tab at a time, with a note on what each one is for.
struct TourOverlay: View {
    @Binding var tab: Int
    var finish: () -> Void
    @State private var step = 0

    private struct Stop { let tab: Int; let title: LocalizedStringKey; let text: LocalizedStringKey }
    private static let stops: [Stop] = [
        Stop(tab: 0, title: "Avui", text: "La teva gemma i una sola cosa a fer. Cada dia que entrenes s'omple una mica."),
        Stop(tab: 1, title: "Entrena", text: "Puzzles a la teva mida, lliçons curtes, els temes, les teves obertures i el joc a cegues."),
        Stop(tab: 2, title: "Partides", text: "Escriu el teu usuari de chess.com o de Lichess i porta les teves partides. Stockfish les analitza aquí mateix, jugada a jugada."),
    ]
    /// Where each tab sits across the screen, as a share of the width.
    private static let iconX: [CGFloat] = [0.25, 0.42, 0.585]
    /// Room left at the bottom for the tab bar, which stays bright and is what the caret points at.
    private static let bar: CGFloat = 66

    var body: some View {
        let stop = Self.stops[step]
        let last = step == Self.stops.count - 1
        GeometryReader { g in
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 10) {
                    Spacer(minLength: 0)
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .firstTextBaseline) {
                            Text("\(step + 1) de \(Self.stops.count)").font(Theme.text(14)).foregroundStyle(Theme.quiet)
                            Spacer()
                            if !last {
                                Button("Salta") { finish() }.font(Theme.text(15, .semibold)).foregroundStyle(Theme.quiet).frame(minHeight: 44)
                            }
                        }
                        Text(stop.title).font(Theme.title(26)).foregroundStyle(Theme.tin)
                        Text(stop.text).font(Theme.text(17)).foregroundStyle(Theme.tin.opacity(0.9)).fixedSize(horizontal: false, vertical: true)
                        Button { advance() } label: { Text(last ? "Comença" : "Següent") }
                            .buttonStyle(.plaque).padding(.top, 6)
                    }
                    .id(step)
                    .transition(.opacity)
                    .padding(20)
                    .background(Theme.fieldDeep)
                    .overlay(alignment: .top) { Rectangle().fill(Theme.rule).frame(height: 1) }
                    .overlay(alignment: .bottomLeading) {
                        Caret().fill(Theme.gold).frame(width: 16, height: 8)
                            .offset(x: g.size.width * Self.iconX[stop.tab] - 8, y: 20)
                    }
                    .padding(.bottom, 12)
                    .accessibilityElement(children: .contain)
                    .accessibilityAddTraits(.isModal)
                }
                .background(Theme.ink.opacity(0.45).ignoresSafeArea(edges: .top))
                Color.clear.frame(height: Self.bar).contentShape(Rectangle())
            }
            .contentShape(Rectangle())
            .onTapGesture {}
        }
        .animation(.easeOut(duration: 0.22), value: step)
    }

    private func advance() {
        guard step < Self.stops.count - 1 else { finish(); return }
        step += 1
        withAnimation(.easeOut(duration: 0.2)) { tab = Self.stops[step].tab }
        Haptics.step()
    }
}

private struct Caret: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.midX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}
