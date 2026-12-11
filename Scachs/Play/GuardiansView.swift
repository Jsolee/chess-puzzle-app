import SwiftUI

/// The caves and who keeps each one: pick a stone, a colour, and sit down.
struct GuardiansView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var chosen = GuardianGame.unfinished.flatMap { Guardian.with($0.guardian) } ?? Progress.shared.nextGuardian
    @AppStorage("playColour") private var colour = Colour.white
    @State private var playing: Seat?

    enum Colour: String, CaseIterable { case white, either, black }
    private struct Seat: Identifiable, Hashable {
        let id = UUID()
        let guardian: Guardian
        let side: Side
        static func == (a: Seat, b: Seat) -> Bool { a.id == b.id }
        func hash(into hasher: inout Hasher) { hasher.combine(id) }
    }

    var body: some View {
        let beaten = Progress.shared.guardians
        let kept = GuardianGame.unfinished.flatMap { $0.guardian == chosen.id ? $0 : nil }
        VStack(spacing: 0) {
            // The cave gives up height first, so the controls never leave the screen.
            GeometryReader { g in
                let width = min(g.size.width, g.size.height / Cave.ratio * 1.12)
                CaveStage(subject: .figure(chosen.figure), turnable: true)
                    .frame(width: width)
                    .frame(width: g.size.width, height: g.size.height, alignment: .bottom)
                    .id(chosen.id)
                    .transition(.opacity)
            }
            .ignoresSafeArea(edges: .top)
            VStack(spacing: 6) {
                Text(verbatim: chosen.name).font(Theme.title(28)).foregroundStyle(Theme.tin).multilineTextAlignment(.center).lineLimit(1).minimumScaleFactor(0.6)
                Text("Nivell \(chosen.level) de 12 · duresa \(chosen.mineral.hardness.formatted())").font(Theme.text(13, .semibold)).foregroundStyle(chosen.mineral.light)
                Text(verbatim: chosen.manner).font(Theme.text(15)).foregroundStyle(Theme.muted).multilineTextAlignment(.center).lineLimit(2, reservesSpace: true)
                if Progress.shared.held.contains(Figure(piece: .pawn, mineral: chosen.mineral)) {
                    GemRating(stars: beaten[chosen.id] ?? 0, colour: chosen.mineral.light, size: 14)
                } else {
                    Label("Guanya'l i el seu peó serà teu", systemImage: "gift.fill").font(Theme.text(13, .semibold)).foregroundStyle(chosen.mineral.light)
                }
            }
            .padding(.horizontal, 24).padding(.top, -26)
            ladder(beaten).padding(.top, 12)
            VStack(spacing: 10) {
                if kept == nil {
                    SectionPicker(items: [("Blanques", .white), ("A sorts", .either), ("Negres", .black)], selection: $colour)
                    Button { sit(side) } label: { Text("Desafia'l") }.buttonStyle(.plaque)
                } else {
                    Button { sit(kept!.side) } label: { Text("Continua la partida") }.buttonStyle(.plaque)
                    Button("Comença'n una de nova") { GuardianGame(guardian: chosen.id, side: side).keep(); sit(side) }
                        .font(Theme.text(15, .semibold)).foregroundStyle(Theme.muted).frame(minHeight: 44)
                }
            }
            .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 8)
        }
        .background(Theme.field.ignoresSafeArea())
        .overlay(alignment: .topLeading) {
            HStack(spacing: 6) {
                BarButton(systemImage: "xmark", label: "Tanca") { dismiss() }
                Text("Els guardians").font(Theme.title(24)).foregroundStyle(Theme.tin).shadow(color: .black, radius: 8)
                    .accessibilityAddTraits(.isHeader)
            }
            .padding(.leading, 12)
        }
        .navigationDestination(item: $playing) { seat in
            PlayView(model: PlayModel(rival: seat.guardian, side: seat.side)) {
                // A rematch swaps colours.
                playing = Seat(guardian: seat.guardian, side: seat.side.opposite)
            }
            .id(seat.id)
            .pushed()
        }
        .sensoryFeedback(.selection, trigger: chosen.id)
        #if DEBUG
        .onAppear {
            if ScreenshotScene.is("guardian") { chosen = Guardian.all[8] }
            if ScreenshotScene.is("duel") {
                // A quiet middlegame with the move yours, so the picture holds still.
                chosen = Guardian.all[11]
                GuardianGame(guardian: chosen.id, side: .white, moves: "e2e4 e7e5 g1f3 b8c6 f1c4 g8f6 d2d3 f8c5 e1g1 d7d6 c2c3 e8g8 f1e1 a7a6 c4b3 c5a7".split(separator: " ").map(String.init)).keep()
                sit(.white)
            }
        }
        #endif
    }

    private var side: Side {
        switch colour {
        case .white: .white
        case .black: .black
        case .either: Bool.random() ? .white : .black
        }
    }

    private func sit(_ side: Side) { playing = Seat(guardian: chosen, side: side) }

    /// The twelve, softest to hardest. Nothing is locked.
    private func ladder(_ beaten: [String: Int]) -> some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 2) {
                    ForEach(Guardian.all) { g in
                        Button { withAnimation(Motion.state) { chosen = g } } label: {
                            VStack(spacing: 3) {
                                Image(uiImage: GemView.image(.figure(g.figure))).resizable().frame(width: 56, height: 56)
                                GemRating(stars: beaten[g.id] ?? 0, colour: g.mineral.light, size: 6)
                            }
                            .padding(.vertical, 6).padding(.horizontal, 3)
                            .background {
                                if g == chosen { RoundedRectangle(cornerRadius: 14, style: .continuous).fill(g.mineral.light.opacity(0.16)).stroke(g.mineral.light.opacity(0.7), lineWidth: 1) }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.card)
                        .accessibilityLabel(Text(verbatim: g.name))
                        .accessibilityValue(Text("Nivell \(g.level) de 12"))
                        .accessibilityAddTraits(g == chosen ? .isSelected : [])
                        .id(g.id)
                    }
                }
                .padding(.horizontal, 14)
            }
            .scrollIndicators(.never)
            .onAppear { proxy.scrollTo(chosen.id, anchor: .center) }
        }
    }
}
