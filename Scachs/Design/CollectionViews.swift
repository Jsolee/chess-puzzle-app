import SwiftUI

/// One of the six stones, swaying slowly if asked. With `forged` below one, only that much of it has its colour.
struct GemView: View {
    let gem: Gem
    var moving = false
    var forged: Double = 1
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var onScreen = true
    /// Until every frame is decoded the stone stands still, so the sway never stutters in.
    @State private var ready = false

    private static let frames = 48
    /// Seconds for the sway to go there and back.
    private static let period = 7.0

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !moving || reduceMotion || !onScreen || !ready)) { time in
            let at = moving && ready && !reduceMotion
                ? time.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: Self.period) / Self.period * Double(Self.frames) : 0
            if forged >= 1 {
                stone(at)
            } else {
                ZStack {
                    stone(at).saturation(0).brightness(-0.05).opacity(0.38)
                    if forged > 0 { stone(at).mask { fill } }
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .onScrollVisibilityChange(threshold: 0.2) { onScreen = $0 }
        .task(id: gem) {
            guard moving, !reduceMotion else { return }
            let gem = gem
            await Task.detached(priority: .userInitiated) { for i in 0..<Self.frames { _ = Self.frame(gem, i) } }.value
            ready = true
        }
        .accessibilityElement().accessibilityLabel(Text(verbatim: gem.title))
    }

    /// Two neighbouring renders cross-faded, so 48 of them move smoothly.
    private func stone(_ at: Double) -> some View {
        let i = Int(at) % Self.frames, next = (i + 1) % Self.frames
        return ZStack {
            Image(uiImage: Self.frame(gem, i)).resizable()
            Image(uiImage: Self.frame(gem, next)).resizable().opacity(at - at.rounded(.down))
        }
    }

    /// The colour rises from the foot of the piece to its head, not from the edge of the picture.
    private var fill: some View {
        let height: Double = [1.66, 2.0, 2.22, 1.72, 2.38, 2.74][Int(gem.piece.rawValue)]
        let foot = 0.052, head = (height + 0.16) / 3.04
        let level = foot + (head - foot) * forged
        return LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: level), .init(color: .clear, location: level + 0.008)],
                              startPoint: .bottom, endPoint: .top)
    }

    /// Emptied by the system when memory runs short.
    nonisolated(unsafe) private static let cache = NSCache<NSString, UIImage>()
    nonisolated static func frame(_ gem: Gem, _ i: Int) -> UIImage {
        let name = String(format: "gem-%@-%02d", gem.asset, i) as NSString
        if let image = cache.object(forKey: name) { return image }
        guard let image = Bundle.main.url(forResource: name as String, withExtension: "webp").flatMap({ UIImage(contentsOfFile: $0.path) })?.preparingForDisplay() else { return UIImage() }
        cache.setObject(image, forKey: name)
        return image
    }
}

/// Three pieces of a set standing together.
struct SetPreview: View {
    let set: PieceSet
    var size: CGFloat = 60
    var body: some View {
        HStack(alignment: .bottom, spacing: -size * 0.42) {
            ForEach(["bn", "wk", "wn"], id: \.self) { code in
                Image(uiImage: PieceImage.load(set.image(code))).resizable().interpolation(.high).frame(width: size, height: size)
                    .zIndex(code == "wk" ? 1 : 0)
            }
        }
        .accessibilityHidden(true)
    }
}

/// A corner of a set's board with two of its pieces.
private struct BoardSwatch: View {
    let set: PieceSet
    var body: some View {
        GeometryReader { g in
            let t = g.size.width / 3
            ZStack(alignment: .topLeading) {
                ForEach(0..<9, id: \.self) { i in
                    Rectangle().fill((i % 3 + i / 3) % 2 == 0 ? set.squares.light : set.squares.dark)
                        .frame(width: t, height: t).offset(x: CGFloat(i % 3) * t, y: CGFloat(i / 3) * t)
                }
                if let url = Bundle.main.url(forResource: "board-\(set.rawValue)", withExtension: "jpg"), let board = UIImage(contentsOfFile: url.path) {
                    Image(uiImage: board).resizable().frame(width: t * 8, height: t * 8)
                        .frame(width: g.size.width, height: g.size.width, alignment: .topLeading).clipped()
                }
                piece("wn", t).position(x: t * 0.9, y: t * 1.75)
                piece("bq", t).position(x: t * 2.1, y: t * 1.55)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityHidden(true)
    }

    private func piece(_ code: String, _ t: CGFloat) -> some View {
        Image(uiImage: PieceImage.load(set.image(code))).resizable().interpolation(.high).frame(width: t * 1.75, height: t * 1.75)
            .shadow(color: .black.opacity(0.4), radius: 4, y: 3)
    }
}

/// Where the analysis streak stands and what the next board costs.
struct AnalysisStreakCard: View {
    var body: some View {
        let streak = Progress.shared.analysisStreak()
        let next = PieceSet.allCases.first { !$0.isUnlocked(bestStreak: streak.best) }
        HStack(spacing: 14) {
            SetPreview(set: next ?? .marble, size: 62).saturation(next == nil ? 1 : 0.55)
            VStack(alignment: .leading, spacing: 5) {
                Text("Ratxa d'anàlisi: \(streak.current)").font(Theme.title(19)).foregroundStyle(Theme.tin)
                if let next {
                    let left = max(1, next.streakNeeded - streak.current)
                    (left == 1 ? Text("\(next.name), d'aquí a un dia") : Text("\(next.name), d'aquí a \(left) dies")).font(Theme.text(14)).foregroundStyle(Theme.muted)
                    HStack(spacing: 3) {
                        ForEach(0..<next.streakNeeded, id: \.self) { i in
                            Capsule().fill(i < streak.current ? Theme.good : .white.opacity(0.14)).frame(height: 5)
                                .shadow(color: Theme.good.opacity(i < streak.current ? 0.8 : 0), radius: 3)
                        }
                    }
                } else {
                    Text("Tens tots els taulers").font(Theme.text(14)).foregroundStyle(Theme.muted)
                }
            }
            Spacer(minLength: 0)
        }
        .panel()
        .accessibilityElement(children: .combine)
    }
}

/// The moment a board is yours.
struct UnlockView: View {
    let set: PieceSet
    let done: () -> Void
    @State private var arrived = false

    var body: some View {
        ZStack {
            FieldBackground(light: set == .wood ? Color(hex: 0xE59A4A) : Color(hex: 0x3FE39A)).ignoresSafeArea()
            VStack(spacing: 14) {
                Spacer()
                ZStack {
                    Glints(color: .white, radius: 170)
                    SetPreview(set: set, size: 164)
                        .scaleEffect(arrived ? 1 : 0.82).opacity(arrived ? 1 : 0)
                        .shadow(color: .black.opacity(0.5), radius: 24, y: 18)
                }
                Text(verbatim: set.name).font(Theme.title(52)).foregroundStyle(Theme.tin)
                Text("\(set.streakNeeded) dies de ratxa analitzant. El tauler és teu.").font(Theme.text(17)).foregroundStyle(Theme.quiet)
                    .multilineTextAlignment(.center).padding(.horizontal, 32)
                Spacer()
                Button { PieceSet.choose(set); done() } label: { Text("Fes-lo servir") }.buttonStyle(.plaque)
                Button("Més tard", action: done).font(Theme.text(16, .semibold)).foregroundStyle(Theme.muted).frame(minHeight: 44)
            }
            .padding(.horizontal, 20).padding(.bottom, 8)
        }
        .accessibilityAddTraits(.isModal)
        .onAppear {
            Haptics.place()
            withAnimation(.timingCurve(0.16, 1, 0.3, 1, duration: 0.8)) { arrived = true }
        }
    }
}

/// Everything you have earned: the six stones, and the boards to play on.
struct VitrineView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(PieceSet.key) private var chosen = PieceSet.crystal

    var body: some View {
        let days = Progress.shared.trainedDays
        let best = Progress.shared.analysisStreak().best
        let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 3)
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 10) {
                    SectionTitle("Les gemmes", detail: days == 1 ? Text("1 dia entrenat") : Text("\(days) dies entrenats"))
                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(Gem.allCases) { gem in
                            let mine = Gem.isEarned(gem, days: days)
                            VStack(spacing: 2) {
                                GemView(gem: gem, forged: mine ? 1 : gem == Gem.next(days: days) ? Gem.forge(days: days) : 0)
                                    .padding(.horizontal, -4)
                                Text(verbatim: gem.name).font(Theme.title(15)).foregroundStyle(Theme.tin).lineLimit(1).minimumScaleFactor(0.7)
                                Text(mine ? String(localized: "Guanyada") : String(localized: "Dia \(gem.day)")).font(Theme.text(12)).foregroundStyle(Theme.muted)
                            }
                            .padding(.bottom, 10)
                            .glassCard(tint: mine ? gem.light : .white, radius: 18)
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 10) {
                    SectionTitle("Els taulers")
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 2), spacing: 12) {
                        ForEach(PieceSet.allCases) { set in
                            let open = set.isUnlocked(bestStreak: best)
                            Button { if open { PieceSet.choose(set); Haptics.tap(0.4, sharpness: 0.5) } } label: {
                                VStack(spacing: 8) {
                                    BoardSwatch(set: set)
                                        .saturation(open ? 1 : 0.1).opacity(open ? 1 : 0.45)
                                        .overlay { if !open { Image(systemName: "lock.fill").font(.system(size: 24)).foregroundStyle(Theme.tin) } }
                                    HStack(spacing: 5) {
                                        Text(verbatim: set.name).font(Theme.title(17)).foregroundStyle(Theme.tin)
                                        if chosen == set { Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.good) }
                                    }
                                    Text(!open ? String(localized: "\(set.streakNeeded) dies analitzant") : chosen == set ? String(localized: "En joc") : String(localized: "Toca per jugar-hi"))
                                        .font(Theme.text(12)).foregroundStyle(Theme.muted)
                                }
                                .padding(10)
                                .glassCard(tint: chosen == set ? Theme.good : .white)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityElement(children: .combine)
                            .accessibilityAddTraits(chosen == set ? [.isButton, .isSelected] : .isButton)
                        }
                    }
                }
                AnalysisStreakCard()
            }
            .padding(16)
        }
        .fieldBackground()
        .headlineBar("Vitrina") { BarButton(systemImage: "xmark", label: "Tanca") { dismiss() } } trailing: { EmptyView() }
    }
}
