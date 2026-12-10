import SwiftUI

/// One of the six stones, swaying slowly if asked. With `forged` below one, only that much of it has its colour.
struct GemView: View, Animatable {
    let gem: Gem
    var moving = false
    var forged: Double = 1
    /// So the colour can be seen rising.
    var animatableData: Double {
        get { forged }
        set { forged = newValue }
    }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var onScreen = true
    /// Until every frame is decoded the stone stands still, so the sway never stutters in.
    @State private var ready = false

    private nonisolated static let frames = 48
    /// Seconds for the sway to go there and back.
    private static let period = 7.0

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !moving || reduceMotion || !onScreen || !ready)) { time in
            let at = turn(at: time.date)
            if forged >= 1 {
                stone(at)
            } else {
                ZStack {
                    stone(at).saturation(0).brightness(-0.05).opacity(0.38)
                    if forged > 0 {
                        stone(at).mask { fill }
                        meniscus
                    }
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
        .onAppear { if moving { TiltSource.shared.start() } }
        .onDisappear { if moving { TiltSource.shared.stop() } }
        .accessibilityElement().accessibilityLabel(Text(verbatim: gem.title))
    }

    /// The slow sway, plus the way you tilt the phone, so the stone turns in your hand.
    private func turn(at date: Date) -> Double {
        guard moving, ready, !reduceMotion else { return 0 }
        _ = TiltSource.shared.step()
        let n = Double(Self.frames)
        let at = date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: Self.period) / Self.period * n + Double(TiltSource.shared.tilt.x) * 18
        return (at.truncatingRemainder(dividingBy: n) + n).truncatingRemainder(dividingBy: n)
    }

    /// Two neighbouring renders cross-faded, so 48 of them move smoothly.
    private func stone(_ at: Double) -> some View {
        let i = Int(at) % Self.frames, next = (i + 1) % Self.frames
        return ZStack {
            Image(uiImage: Self.frame(gem, i)).resizable()
            Image(uiImage: Self.frame(gem, next)).resizable().opacity(at - at.rounded(.down))
        }
    }

    /// How far up the picture the colour reaches: from the foot of the piece towards its head, not from the edge of the picture.
    private var level: Double {
        let height: Double = [1.66, 2.0, 2.22, 1.72, 2.38, 2.74][Int(gem.piece.rawValue)]
        let foot = 0.052, head = (height + 0.16) / 3.04
        return foot + (head - foot) * forged
    }

    /// The bright skin on top of the colour.
    private var meniscus: some View {
        GeometryReader { g in
            Capsule()
                .fill(LinearGradient(colors: [.clear, .white.opacity(0.9), .clear], startPoint: .leading, endPoint: .trailing))
                .frame(width: g.size.width * 0.34, height: 1.5)
                .shadow(color: gem.light, radius: 5)
                .position(x: g.size.width / 2, y: g.size.height * (1 - level))
        }
        .allowsHitTesting(false)
    }

    private var fill: some View {
        LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: level), .init(color: .clear, location: level + 0.008)],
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

    var body: some View {
        Celebration(cave: set == .wood ? .topaz : .emerald, title: set.name,
                    line: Text("\(set.streakNeeded) dies de ratxa analitzant. El tauler és teu.")) { width in
            SetPreview(set: set, size: width * 0.37)
        } actions: {
            Button { PieceSet.choose(set); done() } label: { Text("Fes-lo servir") }.buttonStyle(.plaque)
            Button("Més tard", action: done).font(Theme.text(16, .semibold)).foregroundStyle(Theme.muted).frame(minHeight: 44)
        }
    }
}

/// The moment a stone is finished.
struct GemUnlockView: View {
    let gem: Gem
    let showVitrine: () -> Void
    let done: () -> Void

    var body: some View {
        Celebration(cave: gem, title: gem.name, line: Text("Dia \(gem.day). \(gem.title) ja és a la teva vitrina.")) { width in
            GemView(gem: gem, moving: true).frame(width: width * 0.70, height: width * 0.70)
        } actions: {
            Button(action: showVitrine) { Text("A la vitrina") }.buttonStyle(.plaque)
            HStack(spacing: 28) {
                ShareLink(item: card, preview: SharePreview(gem.title, image: card)) { Label("Comparteix", systemImage: "square.and.arrow.up") }
                Button("Continua", action: done)
            }
            .font(Theme.text(16, .semibold)).foregroundStyle(Theme.muted).frame(minHeight: 44)
        }
    }

    /// The stone on its crag as one picture, to send.
    private var card: Image {
        let cave = Cave.image(gem), side = cave.size.width * 0.70
        let picture = UIGraphicsImageRenderer(size: cave.size).image { _ in
            cave.draw(at: .zero)
            GemView.frame(gem, 0).draw(in: CGRect(x: (cave.size.width - side) / 2, y: cave.size.height * Cave.foot - side * (1 - 0.052), width: side, height: side))
        }
        return Image(uiImage: picture)
    }
}

/// A cave filling the screen, something arriving on its crag, its name and what to do now.
private struct Celebration<Prize: View, Actions: View>: View {
    let cave: Gem
    let title: String
    let line: Text
    @ViewBuilder var prize: (CGFloat) -> Prize
    @ViewBuilder var actions: Actions
    /// Still in its rock: it has to be held to be cut out.
    @State private var sealed = true
    @State private var arrived = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { g in
            let height = g.size.width * Cave.ratio, side = g.size.width * 0.70
            VStack(spacing: 0) {
                Cave(gem: cave)
                    .overlay {
                        ZStack {
                            if sealed {
                                // The uncut stone, with its colour already leaking out.
                                Crystal(stone: cave, state: .untried).frame(width: side * 0.92)
                                    .shadow(color: cave.light.opacity(0.85), radius: 26)
                                    .frame(width: side, height: side, alignment: .bottom)
                                    // The render leaves a tenth of air under the rock.
                                    .offset(y: side * 0.09)
                                    .transition(.scale(scale: 1.5).combined(with: .opacity))
                            }
                            if arrived { Glints(color: cave.light, radius: g.size.width * 0.46) }
                            prize(g.size.width)
                                // Whatever the prize, it stands on the foot of this square.
                                .frame(width: g.size.width, height: side, alignment: .bottom)
                                .scaleEffect(arrived || reduceMotion ? 1 : 0.8).blur(radius: arrived || reduceMotion ? 0 : 12).opacity(arrived ? 1 : 0)
                                .offset(y: arrived || reduceMotion ? 0 : -24)
                        }
                        .position(x: g.size.width / 2, y: height * Cave.foot - side * (0.5 - 0.052))
                    }
                VStack(spacing: 8) {
                    Text(verbatim: title).font(Theme.title(40)).fontWidth(.expanded).foregroundStyle(Theme.tin).lineLimit(1).minimumScaleFactor(0.6)
                    line.font(Theme.text(17)).foregroundStyle(Theme.quiet).multilineTextAlignment(.center).padding(.horizontal, 32)
                }
                .padding(.top, -30)
                .opacity(arrived ? 1 : 0)
                Spacer(minLength: 12)
                ZStack(alignment: .bottom) {
                    if sealed {
                        HoldButton(title: "Mantén per tallar-la", colour: cave.light, done: reveal)
                            .padding(.bottom, 48).transition(.opacity)
                    }
                    VStack(spacing: 4) { actions }.opacity(arrived ? 1 : 0).allowsHitTesting(arrived).accessibilityHidden(!arrived)
                }
                .padding(.horizontal, 20).padding(.bottom, 8)
            }
        }
        .background(Theme.field.ignoresSafeArea())
        .accessibilityAddTraits(.isModal)
    }

    private func reveal() {
        withAnimation(Motion.state) { sealed = false }
        withAnimation(Motion.reward.delay(0.1)) { arrived = true }
        Haptics.reflex()
        Sound.reflex()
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
        let current = Gem.next(days: days) ?? .topaz
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                CaveStage(gem: current, forged: Gem.forge(days: days))
                    .padding(.horizontal, -16).padding(.bottom, -44)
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
            .padding([.horizontal, .bottom], 16)
        }
        // Like Avui, the cave runs up under the clock, with the name and the way out over it.
        .ignoresSafeArea(edges: .top)
        .background(Theme.field.ignoresSafeArea())
        .overlay(alignment: .top) {
            HStack {
                Text("Vitrina").font(Theme.title(28)).foregroundStyle(Theme.tin).accessibilityAddTraits(.isHeader)
                Spacer()
                BarButton(systemImage: "xmark", label: "Tanca") { dismiss() }
            }
            .padding(.leading, 18).padding(.trailing, 14).padding(.top, 2)
            .shadow(color: .black.opacity(0.8), radius: 8)
        }
    }
}

/// The cave a stone lives in: rendered crag, mist and shaft of light, lit in the stone's colour.
struct Cave: View {
    let gem: Gem
    /// Height over width of the render, and how far down it the top of the crag is.
    static let ratio: CGFloat = 1.16
    static let foot: CGFloat = 0.7683

    var body: some View {
        Image(uiImage: Self.image(gem)).resizable().aspectRatio(1 / Self.ratio, contentMode: .fit)
            .accessibilityHidden(true)
    }

    private static let cache = NSCache<NSString, UIImage>()
    static func image(_ gem: Gem) -> UIImage {
        let name = "cave-\(gem.rawValue)" as NSString
        if let image = cache.object(forKey: name) { return image }
        guard let image = Bundle.main.url(forResource: name as String, withExtension: "jpg").flatMap({ UIImage(contentsOfFile: $0.path) }) else { return UIImage() }
        cache.setObject(image, forKey: name)
        return image
    }
}

/// A stone standing on its crag.
struct CaveStage: View {
    let gem: Gem
    var forged: Double = 1
    var moving = true

    var body: some View {
        Cave(gem: gem)
            .overlay {
                GeometryReader { g in
                    let side = g.size.width * 0.70
                    // The foot of a render's piece is 5.2% above the bottom of its square.
                    GemView(gem: gem, moving: moving, forged: forged).frame(width: side, height: side)
                        .position(x: g.size.width / 2, y: g.size.height * Cave.foot - side * (0.5 - 0.052))
                }
            }
    }
}
