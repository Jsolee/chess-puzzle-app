import SwiftUI

/// What a render shows: a figure of the collection, or a stone not yet cut.
enum Subject: Hashable {
    /// `raw` is the stone of a gem beyond the twelve minerals.
    case figure(Figure), rough(Mineral), raw(Wonder)

    var mineral: Mineral {
        switch self {
        case .figure(let f): f.mineral
        case .rough(let m): m
        case .raw(let w): w.base
        }
    }
    /// The still in the bundle, rendered beforehand.
    var art: String {
        switch self {
        case .figure(let f): "gem-\(f.code)-00"
        case .rough(let m): "rough-\(m.rawValue)-00"
        case .raw(let w): "raw-\(w.seed)"
        }
    }
    var title: String {
        switch self {
        case .figure(let f): f.title
        case .rough(let m): String(localized: "La sèrie \(m.of)")
        case .raw(let w): w.name
        }
    }
    /// How far up its render the colour reaches: from its foot towards its head, not the edge of the picture.
    func level(_ forged: Double) -> Double {
        let (foot, head): (Double, Double) = switch self {
        case .figure(let f): (0.052, ([1.66, 2.0, 2.22, 1.72, 2.38, 2.74][Int(f.piece.rawValue)] + 0.16) / 3.04)
        case .rough, .raw: (0.036, 0.68)
        }
        return foot + (head - foot) * forged
    }
}

/// A stone or a figure. `moving`, it is drawn live and turns without end; still, it is its rendered picture.
/// With `forged` below one, only that much of it has its colour.
struct GemView: View, Animatable {
    let subject: Subject
    var moving = false
    var forged: Double = 1
    /// A finger can spin it.
    var turnable = false
    /// So the colour can be seen rising.
    var animatableData: Double {
        get { forged }
        set { forged = newValue }
    }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var onScreen = true
    @State private var spin = Spin()
    @GestureState private var touching = false
    /// Set where something covers the stone without taking it off screen.
    @Environment(\.gemsRest) private var rest

    var body: some View {
        Group {
            if moving { live } else { still }
        }
        .aspectRatio(1, contentMode: .fit)
        .onScrollVisibilityChange(threshold: 0.05) { onScreen = $0 }
        .accessibilityElement().accessibilityLabel(Text(verbatim: subject.title))
    }

    private var live: some View {
        // With Reduce Motion it only moves under a finger, so it still has to draw for one.
        GemCanvas(running: onScreen && !rest && (!reduceMotion || turnable)) { time in
            // One turn in a quarter of a minute, plus the way you hold the phone and whatever your finger gave it.
            let slow = reduceMotion ? 0 : time.truncatingRemainder(dividingBy: 15) / 15 * 2 * .pi
            let tilt = TiltSource.shared.tilt
            let turn = Float(slow + spin.step(time)) + tilt.x * 1.4
            return GemScene(items: [GemItem(mesh: subject.mesh, mineral: subject.mineral, turn: turn, tip: tilt.y * 0.35, fill: Float(forged), matter: subject.matter)])
        }
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 8).updating($touching) { _, down, _ in down = true }
                    .onChanged { spin.drag($0.translation.width) }.onEnded { spin.release($0.velocity.width) },
                 including: turnable ? .all : .subviews)
        .onChange(of: touching) { _, down in if !down { spin.cancel() } }
    }

    @ViewBuilder private var still: some View {
        let picture = Image(uiImage: Self.image(subject)).resizable()
        if forged >= 1 {
            picture
        } else {
            let level = subject.level(forged)
            ZStack {
                picture.saturation(0).brightness(-0.05).opacity(0.38)
                if forged > 0 {
                    picture.mask {
                        LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: level), .init(color: .clear, location: level + 0.008)],
                                       startPoint: .bottom, endPoint: .top)
                    }
                }
            }
        }
    }

    /// Emptied by the system when memory runs short.
    nonisolated(unsafe) private static let cache = NSCache<NSString, UIImage>()
    nonisolated static func image(_ subject: Subject) -> UIImage {
        let name = subject.art as NSString
        if let image = cache.object(forKey: name) { return image }
        let found: UIImage?
        if subject.matter != nil {
            // No picture in the bundle for these: drawn once, here.
            guard Thread.isMainThread else { return UIImage() }
            found = MainActor.assumeIsolated {
                GemPainter.picture(GemScene(items: [GemItem(mesh: subject.mesh, mineral: subject.mineral, turn: 0.35, matter: subject.matter)]))
            }
        } else {
            found = Bundle.main.url(forResource: name as String, withExtension: "webp").flatMap({ UIImage(contentsOfFile: $0.path) })?.preparingForDisplay()
        }
        guard let image = found else { return UIImage() }
        cache.setObject(image, forKey: name)
        return image
    }
}

extension EnvironmentValues {
    @Entry var gemsRest = false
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

/// A cave filling the screen, something arriving on its crag, its name and what to do now.
private struct Celebration<Prize: View, Actions: View>: View {
    let cave: Mineral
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
        Haptics.shatter()
        Sound.reflex()
    }
}

/// Everything you have earned: the twelve series, and the boards to play on.
struct VitrineView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(PieceSet.key) private var chosen = PieceSet.crystal
    @AppStorage(Mineral.armyKey) private var army = ""
    @State private var cutting = false
    @State private var missions = false
    @State private var looking: Figure?
    /// Past the cave, the cards would run into the name and the way out.
    @State private var scrolled = false

    var body: some View {
        let progress = Progress.shared
        let owned = progress.figures, offer = Cutting.offer(owned), best = progress.analysisStreak().best
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if !Self.collectionOnly {
                    StoneStage(shown: nil) { if Progress.shared.waiting > 0 { cutting = true } }
                        .environment(\.gemsRest, looking != nil)
                        .padding(.horizontal, -16).padding(.bottom, -22)
                } else {
                    Color.clear.frame(height: 78)
                }
                MissionsCard { missions = true }
                if !progress.wonders.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        SectionTitle("Gemmes úniques", detail: Text(verbatim: "\(progress.wonders.count)"))
                        FindsGrid(figures: progress.wonders) { looking = $0 }
                        Text("Les de cada mes i les troballes. Aquestes no s'acaben mai.").font(Theme.text(13)).foregroundStyle(Theme.muted)
                    }
                }
                VStack(alignment: .leading, spacing: 10) {
                    SectionTitle("La col·lecció", detail: Text("\(owned.count) de 72"))
                    LazyVStack(spacing: 10) {
                        // Whole ones first, then the ones under way, then what is still to find.
                        ForEach(Mineral.allCases.sorted { Cutting.count($0, in: owned) > Cutting.count($1, in: owned) }) { mineral in
                            SeriesCard(mineral: mineral, owned: owned, open: offer.contains(mineral), playing: army == mineral.rawValue) { looking = $0 }
                        }
                    }
                    Text("Amb una sèrie sencera hi pots jugar.").font(Theme.text(13)).foregroundStyle(Theme.muted)
                }
                VStack(alignment: .leading, spacing: 10) {
                    SectionTitle("Els taulers")
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 2), spacing: 12) {
                        ForEach(PieceSet.allCases) { set in
                            board(set, open: set.isUnlocked(bestStreak: best), playing: army.isEmpty && chosen == set)
                        }
                    }
                }
                AnalysisStreakCard()
                howItFills
            }
            .padding([.horizontal, .bottom], 16)
        }
        .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top > 240 } action: { _, past in
            withAnimation(Motion.state) { scrolled = past }
        }
        // Like Avui, the cave runs up under the clock, with the name and the way out over it.
        .ignoresSafeArea(edges: .top)
        .scrollIndicators(.never)
        .background(Theme.field.ignoresSafeArea())
        .overlay(alignment: .top) {
            HStack {
                Text("Vitrina").font(Theme.title(28)).foregroundStyle(Theme.tin).accessibilityAddTraits(.isHeader)
                Spacer()
                BarButton(systemImage: "xmark", label: "Tanca") { dismiss() }
            }
            .padding(.leading, 18).padding(.trailing, 14).padding(.top, 2).padding(.bottom, 10)
            .shadow(color: .black.opacity(0.8), radius: 8)
            .background {
                LinearGradient(stops: [.init(color: Theme.field, location: 0.7), .init(color: Theme.field.opacity(0), location: 1)], startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea().opacity(scrolled ? 1 : 0)
            }
        }
        .fullScreenCover(isPresented: $cutting) { CutView { cutting = false } }
        .sheet(item: $looking) { FigureView(figure: $0) }
        .sheet(isPresented: $missions) { MissionsView() }
        #if DEBUG
        .onAppear { if ScreenshotScene.is("cut") { cutting = true } }
        #endif
    }

    /// The store capture of the collection starts at the series, not at the stone.
    private static var collectionOnly: Bool {
        #if DEBUG
        ScreenshotScene.is("collection")
        #else
        false
        #endif
    }

    private func board(_ set: PieceSet, open: Bool, playing: Bool) -> some View {
        Button { if open { PieceSet.choose(set); Haptics.tap(0.4, sharpness: 0.5) } } label: {
            VStack(spacing: 8) {
                BoardSwatch(set: set)
                    .saturation(open ? 1 : 0.1).opacity(open ? 1 : 0.45)
                    .overlay { if !open { Image(systemName: "lock.fill").font(.system(size: 24)).foregroundStyle(Theme.tin) } }
                HStack(spacing: 5) {
                    Text(verbatim: set.name).font(Theme.title(17)).foregroundStyle(Theme.tin)
                    if playing { Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.good) }
                }
                Text(!open ? String(localized: "\(set.streakNeeded) dies analitzant") : playing ? String(localized: "En joc") : String(localized: "Toca per jugar-hi"))
                    .font(Theme.text(12)).foregroundStyle(Theme.muted)
            }
            .padding(10)
            .glassCard(tint: playing ? Theme.good : .white, radius: 24)
            .contentShape(Rectangle())
        }
        .buttonStyle(.card)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(playing ? [.isButton, .isSelected] : .isButton)
    }

    private var howItFills: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle("Com s'omple una pedra")
            VStack(spacing: 12) {
                source("Un dia entrenat", 1)
                source("Repassar una partida teva", 1)
                source("Trobar-hi una jugada genial", 1)
                source("Dominar un tema", 2)
                source("Guanyar un guardià", 2)
                source("La partida de diumenge", 1)
                Text("Safir, maragda, quars rosa, robí i lapislàtzuli no surten d'aquestes pedres: cada sèrie diu com es guanya.")
                    .font(Theme.text(13)).foregroundStyle(Theme.muted).frame(maxWidth: .infinity, alignment: .leading)
            }
            .panel()
        }
    }

    private func source(_ name: LocalizedStringKey, _ points: Int) -> some View {
        HStack {
            Text(name).font(Theme.text(15)).foregroundStyle(Theme.tin)
            Spacer()
            Text(verbatim: "+\(points)").font(Theme.text(15, .semibold)).foregroundStyle(Theme.good).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }
}

/// The stone now filling on its crag, with what is left, as Avui and the vitrine show it.
struct StoneStage: View {
    /// A fill to show instead of the real one, while it catches up.
    var shown: Double?
    let tap: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let progress = Progress.shared, ready = progress.waiting > 0, gift = progress.gifts.first
        let (got, of) = progress.stoneProgress
        let mineral = gift?.mineral ?? Cutting.offer(progress.held).first
        // With every mineral done, what fills is the next find.
        let subject: Subject = gift?.wonder.map { .raw($0) } ?? mineral.map { .rough($0) } ?? .raw(progress.nextFind)
        let light = subject.matter == nil ? subject.mineral.light : gift?.light ?? progress.nextFind.light
        Button(action: tap) {
            VStack(spacing: 0) {
                CaveStage(subject: subject, forged: shown ?? (ready ? 1 : Double(got) / Double(of)))
                    .overlay {
                        if ready && !reduceMotion {
                            // A full stone breathes.
                            GeometryReader { g in
                                Circle().fill(RadialGradient(colors: [light.opacity(0.28), .clear], center: .center, startRadius: 0, endRadius: g.size.width * 0.36))
                                    .blendMode(.plusLighter)
                                    .frame(width: g.size.width * 0.72, height: g.size.width * 0.72)
                                    .position(x: g.size.width / 2, y: g.size.height * Cave.foot - g.size.width * 0.24)
                                    .phaseAnimator([0.25, 1.0]) { glow, level in glow.opacity(level) } animation: { _ in .easeInOut(duration: 1.4) }
                            }
                            .allowsHitTesting(false)
                        }
                    }
                VStack(spacing: 8) {
                    Text(verbatim: gift.map { g in
                             guard let wonder = g.wonder else { return String(localized: "Una pedra \(g.mineral.of) per tallar") }
                             return wonder.isMonthly ? wonder.name : String(localized: "Una troballa per tallar")
                         }
                         ?? (mineral == nil ? String(localized: "Una troballa en camí") : ready ? String(localized: "Una pedra per tallar") : subject.title))
                        .font(Theme.title(24)).foregroundStyle(Theme.tin).multilineTextAlignment(.center)
                    if gift != nil {
                        Text("Toca-la per tallar-la").font(Theme.text(13)).foregroundStyle(Theme.muted).padding(.bottom, 12)
                    } else {
                        HStack(spacing: 4) {
                            ForEach(0..<of, id: \.self) { i in
                                let lit = ready || i < got
                                Capsule().fill(lit ? light : .white.opacity(0.13)).frame(maxWidth: 22).frame(height: 4)
                                    .shadow(color: light.opacity(lit ? 0.9 : 0), radius: 3)
                            }
                        }
                        .padding(.horizontal, 48)
                        Self.next(ready: ready, left: of - got).font(Theme.text(13)).foregroundStyle(Theme.muted)
                            .multilineTextAlignment(.center).padding(.horizontal, 24)
                    }
                }
                // The cave's last tenth is already black, so the name sits up into it.
                .padding(.top, -34)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.card)
        .accessibilityElement(children: .combine)
    }

    /// How far, and what still adds to it today.
    private static func next(ready: Bool, left: Int) -> Text {
        if ready { return Text("Toca-la per tallar-la") }
        let progress = Progress.shared
        if !progress.trainedToday { return left == 1 ? Text("Un puzzle i la tens plena") : Text("Et falten \(left) punts: el puzzle d'avui en suma un") }
        if !progress.analysisDays.contains(PuzzleStore.dayNumber(Date())) {
            return left == 1 ? Text("Repassa una partida i la tens plena") : Text("Et falten \(left) punts: repassar una partida en suma un")
        }
        return left == 1 ? Text("Et falta un punt: demà més") : Text("Et falten \(left) punts: demà més")
    }
}

/// The filling stone in one line, for the end of whatever filled it.
struct StoneRow: View {
    var body: some View {
        let progress = Progress.shared, ready = progress.waiting > 0
        let (got, of) = progress.stoneProgress
        let gift = progress.gifts.first
        let mineral = gift?.mineral ?? Cutting.offer(progress.held).first
        let subject: Subject = gift?.wonder.map { .raw($0) } ?? mineral.map { .rough($0) } ?? .raw(progress.nextFind)
        let light = gift?.light ?? mineral?.light ?? progress.nextFind.light
        do {
            HStack(spacing: 12) {
                Image(uiImage: GemView.image(subject)).resizable().frame(width: 52, height: 52)
                VStack(alignment: .leading, spacing: 7) {
                    Group {
                        if ready { Text("Pedra plena: talla-la a Avui") }
                        else if of - got == 1 { Text("Et falta un punt") }
                        else { Text("Et falten \(of - got) punts") }
                    }
                    .font(Theme.text(15, .semibold)).foregroundStyle(Theme.tin)
                    HStack(spacing: 4) {
                        ForEach(0..<of, id: \.self) { i in
                            Capsule().fill(ready || i < got ? light : .white.opacity(0.13)).frame(height: 4)
                        }
                    }
                }
            }
            .panel(padding: 12)
            .accessibilityElement(children: .combine)
        }
    }
}

/// A series: its six places, those you have and those still empty.
private struct SeriesCard: View {
    let mineral: Mineral
    let owned: [Figure]
    /// One of the two on offer at the next cut.
    let open: Bool
    let playing: Bool
    let look: (Figure) -> Void

    var body: some View {
        let count = Cutting.count(mineral, in: owned)
        // The strip's renders carry their own air above, so the name row sits down into it.
        VStack(spacing: -8) {
            HStack(spacing: 8) {
                Circle().fill(mineral.light).frame(width: 8, height: 8).opacity(count > 0 || open ? 1 : 0.35)
                Text(verbatim: mineral.name).font(Theme.title(18)).foregroundStyle(Theme.tin)
                Spacer()
                if count == 6 {
                    Button { withAnimation(Motion.state) { mineral.play() }; Haptics.slot() } label: {
                        Label(playing ? "En joc" : "Juga-hi", systemImage: playing ? "checkmark" : "play.fill")
                            .font(Theme.text(14, .semibold)).foregroundStyle(playing ? Theme.good : .black)
                            .padding(.horizontal, 14).frame(height: 30)
                            .background(playing ? AnyShapeStyle(Theme.good.opacity(0.16)) : AnyShapeStyle(Color.white), in: Capsule())
                            .frame(minHeight: 44)
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .buttonStyle(.card)
                    .accessibilityAddTraits(playing ? .isSelected : [])
                } else {
                    Text("\(count) de 6").font(Theme.text(13)).foregroundStyle(Theme.muted).monospacedDigit().frame(minHeight: 44)
                }
            }
            SeriesStrip(mineral: mineral, owned: owned, look: look)
            // A mineral with its own way says what it asks.
            if let goal = mineral.goal(done: Progress.shared.done(mineral.route), held: Progress.shared.held) {
                Text(verbatim: goal).font(Theme.text(13)).foregroundStyle(count > 0 ? Theme.muted : mineral.light)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 14)
            }
            // Stays once the series is whole: your code, and deleting it, live here.
            if mineral.route == .friends { InviteRow().padding(.top, 4) }
        }
        .padding(.horizontal, 14).padding(.bottom, 8)
        .glassCard(tint: count == 6 ? mineral.light : .white, radius: 18)
    }
}

struct SeriesStrip: View {
    let mineral: Mineral
    let owned: [Figure]
    var look: ((Figure) -> Void)? = nil

    var body: some View {
        HStack(spacing: 0) {
            ForEach(PieceKind.allCases, id: \.self) { piece in
                let figure = Figure(piece: piece, mineral: mineral), mine = owned.contains(figure)
                let picture = Image(uiImage: GemView.image(.figure(figure))).renderingMode(mine ? .original : .template).resizable().aspectRatio(1, contentMode: .fit)
                    .foregroundStyle(.white.opacity(0.09))
                    .frame(maxWidth: .infinity)
                // Without somewhere to look, it is only a picture: a button here would swallow the tap of the card around it.
                Group {
                    if let look { Button { look(figure) } label: { picture }.buttonStyle(.card) } else { picture }
                }
                .accessibilityLabel(Text(verbatim: figure.title))
                .accessibilityValue(mine ? Text("La tens") : Text("Encara no"))
            }
        }
    }
}

/// One figure of yours, close up.
private struct FigureView: View {
    let figure: Figure
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let owned = Progress.shared.figures, mine = figure.wonder != nil ? Progress.shared.wonders.contains(figure) : owned.contains(figure)
        let count = Cutting.count(figure.mineral, in: owned)
        VStack(spacing: 0) {
            CaveStage(subject: .figure(figure), forged: mine ? 1 : 0, moving: mine, turnable: mine)
            VStack(spacing: 6) {
                Text(verbatim: figure.title).font(Theme.title(28)).foregroundStyle(Theme.tin).multilineTextAlignment(.center)
                Group {
                    if let wonder = figure.wonder {
                        if wonder.isMonthly { Text("La gemma d'un mes") } else { Text("Troballa núm. \(wonder.seed) · \(String(localized: wonder.look.pattern.rarity))") }
                    }
                    else if mine { Text("\(figure.mineral.name), \(count) de 6") }
                    // Only two series are on offer at a time, so say whether this one is among them.
                    else if Progress.shared.gifts.contains(figure) { Text("Ja és teva: talla-la a Avui.") }
                    else if let goal = figure.mineral.goal(done: Progress.shared.done(figure.mineral.route), held: Progress.shared.held) { Text(verbatim: goal) }
                    else if Cutting.offer(owned).contains(figure.mineral) { Text("Encara no la tens. Surt d'una pedra \(figure.mineral.of): ja la pots triar.") }
                    else { Text("Encara no la tens. Les pedres \(figure.mineral.of) s'obren quan completis una sèrie començada.") }
                    if !mine && figure.wonder == nil && figure.piece == .pawn { Text("També te'l dona el guardià \(figure.mineral.of) si el guanyes.") }
                }
                .font(Theme.text(15)).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
            }
            .padding(.horizontal, 24).padding(.top, -30)
            Spacer(minLength: 12)
            if mine {
                ShareLink(item: card, preview: SharePreview(figure.title, image: card)) { Label("Comparteix", systemImage: "square.and.arrow.up") }
                    .font(Theme.text(16, .semibold)).foregroundStyle(Theme.tin).frame(minHeight: 44).padding(.bottom, 16)
            } else {
                StoneRow().padding(.horizontal, 20).padding(.bottom, 16)
            }
        }
        .background(Theme.field.ignoresSafeArea())
        .presentationDragIndicator(.visible)
    }

    private var card: Image { Cave.card(figure) }
}

/// The cave a stone lives in: rendered crag, mist and shaft of light, lit in the stone's colour.
struct Cave: View {
    let gem: Mineral
    /// Height over width of the render, and how far down it the top of the crag is.
    static let ratio: CGFloat = 1.16
    static let foot: CGFloat = 0.7683

    var body: some View {
        Image(uiImage: Self.image(gem)).resizable().aspectRatio(1 / Self.ratio, contentMode: .fit)
            .accessibilityHidden(true)
    }

    private static let cache = NSCache<NSString, UIImage>()
    static func image(_ gem: Mineral) -> UIImage {
        let name = "cave-\(gem.rawValue)" as NSString
        if let image = cache.object(forKey: name) { return image }
        guard let image = Bundle.main.url(forResource: name as String, withExtension: "jpg").flatMap({ UIImage(contentsOfFile: $0.path) }) else { return UIImage() }
        cache.setObject(image, forKey: name)
        return image
    }

    /// How a whole series stands, back row first: piece, how far across, and how far in front.
    static let lineUp: [(PieceKind, CGFloat, CGFloat)] = [(.rook, 0.17, 0), (.queen, 0.39, 0), (.king, 0.61, 0), (.bishop, 0.83, 0), (.knight, 0.33, 1), (.pawn, 0.67, 1)]

    /// A figure on its crag as one picture, to send.
    static func card(_ figure: Figure) -> Image {
        card(figure.mineral) { size in
            let side = size.width * 0.70
            GemView.image(.figure(figure)).draw(in: CGRect(x: (size.width - side) / 2, y: size.height * foot - side * (1 - 0.052), width: side, height: side))
        }
    }

    /// The six of a series together: the keepsake of having completed it.
    static func card(set mineral: Mineral) -> Image {
        card(mineral) { size in
            let side = size.width * 0.40
            for (piece, across, front) in lineUp {
                let middle = size.height * foot - side * 0.62 + front * side * 0.26
                GemView.image(.figure(Figure(piece: piece, mineral: mineral))).draw(in: CGRect(x: size.width * across - side / 2, y: middle - side / 2, width: side, height: side))
            }
        }
    }

    private static func card(_ mineral: Mineral, draw: (CGSize) -> Void) -> Image {
        let cave = image(mineral)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return Image(uiImage: UIGraphicsImageRenderer(size: cave.size, format: format).image { _ in
            cave.draw(at: .zero)
            draw(cave.size)
        })
    }
}

/// A stone or a figure standing on its crag.
struct CaveStage: View {
    let subject: Subject
    var forged: Double = 1
    var moving = true
    var turnable = false

    var body: some View {
        Cave(gem: subject.mineral)
            .overlay {
                GeometryReader { g in
                    let side = g.size.width * 0.70
                    // The foot of a render's piece is 5.2% above the bottom of its square.
                    GemView(subject: subject, moving: moving, forged: forged, turnable: turnable).frame(width: side, height: side)
                        .position(x: g.size.width / 2, y: g.size.height * Cave.foot - side * (0.5 - 0.052))
                }
            }
    }
}
