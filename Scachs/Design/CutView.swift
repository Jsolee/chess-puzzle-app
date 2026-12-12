import CoreHaptics
import SwiftUI
import simd

/// Cutting a full stone: choose one of two, hold to break it open, and what was inside comes out and takes its place.
struct CutView: View {
    let done: () -> Void
    /// A figure won outright: no choosing, only cutting it out.
    @State private var gift: Figure?

    private enum Stage { case choose, hold, out, series }
    @State private var stage = Stage.choose
    @State private var offer: [Mineral] = []
    @State private var mineral: Mineral?
    @State private var figure: Figure?
    /// Drawn once, while nothing is moving.
    @State private var card: Image?
    @State private var setCard: Image?
    @State private var landed = false
    @State private var pressed: Date?
    /// Where the charge was when the finger lifted, to drain from there.
    @State private var released: (at: Date, charge: Double) = (.distantPast, 0)
    @State private var burst: Date?
    @State private var named = false
    @State private var slotted = false
    @State private var ready = false
    /// When the pieces of a whole series began to arrive.
    @State private var crowned: CFTimeInterval = 0
    @State private var broken = Breakage()
    @State private var spin = Spin()
    @State private var work: Task<Void, Never>?
    @State private var rumble: [CHHapticPatternPlayer] = []
    /// Resets on its own when the system takes the touch away, which a plain drag never reports.
    @GestureState private var finger = false
    @GestureState private var turning = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// With `gift`, that one first; otherwise whatever is waiting.
    init(gift: Figure? = nil, done: @escaping () -> Void) {
        self.done = done
        let first = gift ?? Progress.shared.gifts.first
        _gift = State(initialValue: first)
        _stage = State(initialValue: first == nil ? .choose : .hold)
        _mineral = State(initialValue: first?.mineral)
        _figure = State(initialValue: first)
        _offer = State(initialValue: Cutting.offer(Progress.shared.held))
    }

    private static let hold = 2.0
    /// The stone draws in for this long before it goes.
    private static let breath = 0.16

    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            ZStack(alignment: .top) {
                Theme.field.ignoresSafeArea()
                if let mineral {
                    Cave(gem: mineral).frame(width: w).ignoresSafeArea().transition(.opacity)
                }
                switch stage {
                case .choose: choice(w, h)
                // In front of the choice while it fades, or a quick finger lands on what is leaving.
                case .hold, .out: cutting(w, h).zIndex(1)
                case .series: whole(w, h).zIndex(1)
                }
                BarButton(systemImage: "xmark", label: "Tanca", action: done)
                    .frame(maxWidth: .infinity, alignment: .trailing).padding(.trailing, 14)
                    .opacity(stage == .choose || stage == .hold && pressed == nil || ready ? 1 : 0)
                    .zIndex(2)
            }
        }
        .onChange(of: finger) { _, down in if down { press() } else { lift() } }
        .onChange(of: turning) { _, down in if !down { spin.cancel() } }
        .accessibilityAddTraits(.isModal)
        .task {
            if let gift { card = Cave.card(gift) }
            await begin()
        }
        #if DEBUG
        .task { if ScreenshotScene.is("whole") { mineral = .ruby; await crown() } }
        #endif
        .onDisappear { work?.cancel(); stopRumble() }
    }

    // MARK: Choosing

    private func choice(_ w: CGFloat, _ h: CGFloat) -> some View {
        let owned = Progress.shared.figures
        return VStack(spacing: 0) {
            Spacer()
            Text("Quina talles?").font(Theme.title(34)).fontWidth(.expanded).foregroundStyle(Theme.tin).accessibilityAddTraits(.isHeader)
            Text("En sortirà una peça que encara no tens. Amb les sis hi podràs jugar.").font(Theme.text(15)).foregroundStyle(Theme.muted)
                .multilineTextAlignment(.center).padding(.top, 6).padding(.horizontal, 32)
            HStack(spacing: 12) {
                ForEach(Array(offer.enumerated()), id: \.element) { i, m in
                    Button { pick(m) } label: {
                        VStack(spacing: 6) {
                            GemView(subject: .rough(m), moving: true)
                                .background { Circle().fill(RadialGradient(colors: [m.light.opacity(0.45), .clear], center: .center, startRadius: 0, endRadius: w * 0.19)).offset(y: w * 0.05) }
                                .offset(y: landed || reduceMotion ? 0 : -h * 0.55)
                                .animation(.spring(duration: 0.65, bounce: 0.28).delay(Double(i) * 0.16), value: landed)
                            Text(verbatim: m.name).font(Theme.title(19)).foregroundStyle(Theme.tin).lineLimit(1).minimumScaleFactor(0.7)
                            Group {
                                if Cutting.count(m, in: owned) == 5 {
                                    // The one that finishes a set stands apart from every other choice.
                                    Label("L'última que falta", systemImage: "sparkles").font(Theme.text(13, .semibold)).foregroundStyle(m.light)
                                        .symbolEffect(.breathe)
                                } else {
                                    Text("\(Cutting.count(m, in: owned)) de 6").font(Theme.text(13)).foregroundStyle(Theme.muted)
                                }
                            }
                            .frame(height: 18)
                            SeriesStrip(mineral: m, owned: owned).padding(.horizontal, 8)
                        }
                        .padding(.vertical, 14)
                        .frame(maxWidth: .infinity)
                        .glassCard(tint: m.light, radius: 24)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.card)
                }
            }
            .padding(.horizontal, 14).padding(.top, 28)
            Spacer()
            Spacer()
        }
        .transition(.opacity.combined(with: .scale(scale: 0.94)))
    }

    private func pick(_ m: Mineral) {
        guard stage == .choose, let inside = Progress.shared.inside(m) else { return }
        Haptics.land(0.85)
        figure = inside
        Task { card = Cave.card(inside) }
        withAnimation(.spring(duration: 0.7, bounce: 0.18)) { mineral = m; stage = .hold }
    }

    // MARK: Cutting

    /// The light the stone gives: its mineral's, or its own for one beyond them.
    private func glow(_ m: Mineral) -> Color { figure?.light ?? m.light }

    /// What is on the label before it is cut. A find keeps what it is to itself.
    private func stoneName(_ m: Mineral) -> String {
        guard let wonder = figure?.wonder else { return String(localized: "La sèrie \(m.of)") }
        return wonder.isMonthly ? wonder.name : String(localized: "Una troballa")
    }

    private func cutting(_ w: CGFloat, _ h: CGFloat) -> some View {
        let side = w * 0.72, foot = w * Cave.ratio * Cave.foot
        // The square the stills were rendered in, standing on the crag.
        let square = CGRect(x: (w - side) / 2, y: foot - side * (1 - 0.052), width: side, height: side)
        // Where the eye is: the middle of the stone, not of its square.
        let heart = CGPoint(x: w / 2, y: foot - side * 0.30)
        return ZStack(alignment: .top) {
            ZStack {
                effects(w) { m, c, after, time in
                    if let t = after, !reduceMotion {
                        Rays(colour: glow(m), t: t).frame(width: w * 1.5, height: w * 1.5).position(heart)
                    } else if burst == nil, !reduceMotion {
                        Motes(colour: glow(m), charge: c, t: time).frame(width: w, height: w).position(heart)
                    }
                }
                if let m = mineral {
                    GemCanvas(running: !reduceMotion || stage == .out, fast: true) { time in scene(time, m, square: square, heart: heart) }
                        .frame(width: w, height: h)
                        .accessibilityElement()
                        .accessibilityLabel(Text(verbatim: stage == .out ? figure?.title ?? "" : stoneName(m)))
                }
                effects(w) { m, _, after, _ in
                    if let t = after, !reduceMotion {
                        Ring(colour: glow(m), t: t).frame(width: w, height: h * 2).position(heart)
                        Twinkles(colour: glow(m), t: t).frame(width: side, height: side * 0.8).position(heart)
                    }
                }
            }
            .frame(width: w, height: h)
            .allowsHitTesting(false)
            VStack(spacing: 0) {
                // Once it is out, a finger on it spins it.
                Color.clear.frame(height: foot + 14)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 4).updating($turning) { _, down, _ in down = true }
                                .onChanged { spin.drag($0.translation.width) }.onEnded { spin.release($0.velocity.width) },
                             including: stage == .out ? .all : .subviews)
                if stage == .hold, let m = mineral {
                    Text(verbatim: stoneName(m)).font(Theme.title(26)).foregroundStyle(Theme.tin)
                    Spacer()
                    HoldHint(colour: glow(m), pressed: pressed, seconds: Self.hold)
                        .padding(.bottom, 30)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Mantén per tallar-la")
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction { explode() }
                } else {
                    prize
                }
            }
            .frame(width: w, height: h)
            // The whole screen is the thing you hold.
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).updating($finger) { _, down, _ in down = true }, including: stage == .hold ? .all : .subviews)
        }
        .transition(.opacity)
    }

    /// The flat light around the stone, redrawn every frame.
    private func effects(_ w: CGFloat, @ViewBuilder _ content: @escaping (Mineral, Double, Double?, Double) -> some View) -> some View {
        TimelineView(.animation) { time in
            ZStack {
                if let m = mineral {
                    let after = burst.map { time.date.timeIntervalSince($0) - Self.breath }
                    content(m, charge(at: time.date), after.flatMap { $0 >= 0 ? $0 : nil }, time.date.timeIntervalSinceReferenceDate)
                }
            }
        }
    }

    /// The stone, charging and breaking, and what comes out of it.
    private func scene(_ time: CFTimeInterval, _ m: Mineral, square: CGRect, heart: CGPoint) -> GemScene {
        let now = Date()
        let since = burst.map { now.timeIntervalSince($0) }
        let after: Double? = since.flatMap { reduceMotion ? 10 : $0 >= Self.breath ? $0 - Self.breath : nil }
        let tilt = TiltSource.shared.tilt
        /// The camera pushes in on the heart of the stone.
        func closer(_ k: CGFloat) -> CGRect {
            CGRect(x: heart.x + (square.minX - heart.x) * k, y: heart.y + (square.minY - heart.y) * k, width: square.width * k, height: square.height * k)
        }

        guard let t = after.map(Float.init), let figure else {
            let c = Float(charge(at: now)), inhale = Float(min(1, (since ?? 0) / Self.breath)), clock = Float(time.truncatingRemainder(dividingBy: 1000))
            // It spins faster the harder it is held.
            let turn = broken.turn(time, speed: reduceMotion ? 0 : 0.4 + 8 * Double(c * c))
            let shake = reduceMotion ? 0 : c * c * (1 - inhale)
            let stone = GemItem(mesh: "x-shards", mineral: m,
                                at: [sin(clock * 61) * shake * 0.07, 0.2 * c + cos(clock * 47) * shake * 0.05, 0],
                                turn: Float(turn) + tilt.x, tip: tilt.y * 0.35, scale: 1 + 0.05 * c - 0.2 * inhale,
                                charge: min(1, c * 0.85 + inhale * 0.4),
                                shards: broken.cracked(charge: c, inhale: inhale, clock: clock), matter: figure?.wonder?.matter)
            return GemScene(items: [stone], square: closer(1 + CGFloat(c * c) * 0.12), flash: 0.06 * c * c * c + 0.22 * inhale, flashAt: heart, light: 1 + 0.2 * c)
        }

        let idle = reduceMotion ? 0 : time.truncatingRemainder(dividingBy: 15) / 15 * 2 * .pi
        let grow = 1 - exp(-9 * t)
        var items = [GemItem(mesh: figure.piece.artCode, mineral: m, at: [0, (1 - grow) * 0.55, 0],
                             turn: Float(idle + spin.step(time)) + 4 * .pi * exp(-2.4 * t) + tilt.x * 1.4, tip: tilt.y * 0.35,
                             scale: 0.35 + 0.65 * grow, charge: 0.85 * exp(-3.5 * t), matter: figure.wonder?.matter)]
        if t < 2 {
            let heading = Float(broken.angle)
            items.append(GemItem(mesh: "x-shards", mineral: m, turn: heading, charge: 0.7 * exp(-9 * t), shards: broken.flown(t, heading: heading), matter: figure.wonder?.matter))
            // And again, small, for the splinters.
            items.append(GemItem(mesh: "x-shards", mineral: m, at: [0, 0.55, 0], turn: heading + 2.1, scale: 0.4, charge: 0.8 * exp(-4 * t),
                                 shards: broken.flown(t * 1.3, heading: heading + 2.1), matter: figure.wonder?.matter))
        }
        return GemScene(items: items, square: closer(1 + 0.12 * CGFloat(exp(-4 * t))), flash: 0.7 * exp(-11 * t), flashAt: heart, light: 1 + 1.2 * exp(-3 * t))
    }

    private func charge(at now: Date) -> Double {
        if burst != nil { return 1 }
        if let pressed { return min(1, now.timeIntervalSince(pressed) / Self.hold) }
        // Nothing drains where nothing moves: the stone is whole again at once.
        if reduceMotion { return 0 }
        return max(0, released.charge - now.timeIntervalSince(released.at) * 2.5)
    }

    private func press() {
        guard stage == .hold, pressed == nil, burst == nil else { return }
        pressed = Date()
        rumble = Haptics.charge(Self.hold)
        work = Task {
            try? await Task.sleep(for: .seconds(Self.hold))
            if !Task.isCancelled { explode() }
        }
    }

    private func lift() {
        guard let start = pressed, burst == nil else { return }
        released = (Date(), min(1, Date().timeIntervalSince(start) / Self.hold))
        pressed = nil
        work?.cancel()
        stopRumble()
    }

    private func stopRumble() {
        rumble.forEach { try? $0.stop(atTime: CHHapticTimeImmediate) }
        rumble = []
    }

    private func explode() {
        guard stage == .hold, burst == nil, let m = mineral, let cut = take(m) else { return }
        stopRumble()
        figure = cut
        burst = Date()
        work = Task {
            try? await Task.sleep(for: .seconds(Self.breath))
            Haptics.shatter()
            Sound.reflex()
            withAnimation(Motion.state) { stage = .out }
            try? await Task.sleep(for: .seconds(0.85))
            withAnimation(Motion.reward) { named = true }
            try? await Task.sleep(for: .seconds(0.55))
            withAnimation(.spring(duration: 0.4, bounce: 0.35)) { slotted = true }
            try? await Task.sleep(for: .seconds(0.24))
            Haptics.slot()
            try? await Task.sleep(for: .seconds(0.4))
            withAnimation(Motion.state) { ready = true }
            try? await Task.sleep(for: .seconds(0.4))
            WidgetSnapshot.write()
        }
    }

    private func take(_ m: Mineral) -> Figure? {
        guard let gift else { return Progress.shared.cut(m) }
        return Progress.shared.open(gift) ? gift : nil
    }

    // MARK: What came out

    @ViewBuilder private var prize: some View {
        if let figure {
            let wonder = figure.wonder
            let owned = wonder == nil ? Progress.shared.figures : Progress.shared.wonders
            let complete = wonder == nil && Cutting.isComplete(figure.mineral, in: owned)
            let row = PieceKind.allCases.map { piece in wonder.map { Figure(piece: piece, wonder: $0) } ?? Figure(piece: piece, mineral: figure.mineral) }
            VStack(spacing: 8) {
                Text(verbatim: figure.title).font(Theme.title(32)).fontWidth(.expanded).foregroundStyle(Theme.tin)
                    .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.6).padding(.horizontal, 20)
                Group {
                    if let wonder, wonder.isMonthly { Text("La gemma del mes, \(Progress.shared.wonders.filter { $0.wonder == wonder }.count) de 6") }
                    else if let wonder { Text("Troballa núm. \(wonder.seed) · \(String(localized: wonder.look.pattern.rarity))") }
                    else { Text("\(figure.mineral.name), \(Cutting.count(figure.mineral, in: owned)) de 6") }
                }
                .font(Theme.text(15)).foregroundStyle(Theme.muted)
            }
            .opacity(named ? 1 : 0).offset(y: named || reduceMotion ? 0 : 22)
            Spacer(minLength: 8)
            // Its place stays empty until it drops in.
            ZStack {
                // A find is one of a kind: there is no row for it to join.
                GemStrip(figures: row, owned: slotted ? owned : owned.filter { $0 != figure }).opacity(wonder?.isMonthly == false ? 0 : 1)
                HStack(spacing: 0) {
                    ForEach(PieceKind.allCases, id: \.self) { piece in
                        ZStack {
                            if piece == figure.piece {
                                Circle().fill(figure.light.opacity(0.35)).blur(radius: 10).opacity(slotted ? 1 : 0)
                                    .scaleEffect(slotted ? 1 : 2.6)
                            }
                        }
                        .frame(maxWidth: .infinity).aspectRatio(1, contentMode: .fit)
                    }
                }
                .allowsHitTesting(false)
            }
            .padding(.horizontal, 20)
            // The glow overlaps the strip: fade them as one, or the overlap shows through.
            .compositingGroup()
            .opacity(named && wonder?.isMonthly != false ? 1 : 0)
            Spacer(minLength: 8)
            VStack(spacing: 4) {
                if complete {
                    Button { Task { await crown() } } label: { Text("Mira el joc sencer") }.buttonStyle(.plaque)
                } else if Progress.shared.waiting > 0 {
                    Button(action: again) { Text("Talla'n una altra") }.buttonStyle(.plaque)
                } else {
                    Button(action: done) { Text("Continua") }.buttonStyle(.plaque)
                }
                if let card {
                    ShareLink(item: card, preview: SharePreview(figure.title, image: card)) { Label("Comparteix", systemImage: "square.and.arrow.up") }
                        .font(Theme.text(16, .semibold)).foregroundStyle(Theme.muted).frame(minHeight: 44)
                }
            }
            .padding(.horizontal, 20).padding(.bottom, 6)
            .opacity(ready ? 1 : 0).allowsHitTesting(ready).accessibilityHidden(!ready)
        }
    }

    private func again() {
        offer = Cutting.offer(Progress.shared.held)
        gift = Progress.shared.gifts.first
        named = false; slotted = false; ready = false; burst = nil; pressed = nil; released = (.distantPast, 0); figure = nil; card = nil
        broken = Breakage(); spin = Spin()
        figure = gift
        if let gift { card = Cave.card(gift) }
        withAnimation(Motion.state) { mineral = gift?.mineral; stage = gift == nil ? .choose : .hold; landed = false }
        Task { await begin() }
    }

    private func begin() async {
        // The stones drop once the screen has finished coming up, not over what is behind it.
        try? await Task.sleep(for: .milliseconds(380))
        landed = true
        guard !reduceMotion else { return }
        for i in offer.indices {
            try? await Task.sleep(for: .seconds(i == 0 ? 0.36 : 0.16))
            if stage == .choose { Haptics.land(0.6) }
        }
    }

    // MARK: The series, whole

    private func crown() async {
        ready = false
        crowned = CACurrentMediaTime()
        withAnimation(Motion.state) { stage = .series }
        guard let m = mineral else { return }
        setCard = Cave.card(set: m)
        for i in 1...6 {
            try? await Task.sleep(for: .milliseconds(190))
            Haptics.land(0.4 + Float(i) * 0.09)
        }
        try? await Task.sleep(for: .milliseconds(420))
        Haptics.crown()
        Sound.reflex()
        withAnimation(Motion.reward) { ready = true }
    }

    private func whole(_ w: CGFloat, _ h: CGFloat) -> some View {
        let foot = w * Cave.ratio * Cave.foot, side = w * 0.40
        return ZStack(alignment: .top) {
            if let m = mineral {
                if ready, !reduceMotion {
                    TimelineView(.animation) { time in
                        Rays(colour: m.light, t: time.date.timeIntervalSinceReferenceDate)
                    }
                    .frame(width: w * 1.6, height: w * 1.6).position(x: w / 2, y: foot - side * 0.4)
                }
                GemCanvas(running: !reduceMotion, fast: true) { time in line(time, m, w: w, foot: foot) }
                    .frame(width: w, height: h)
                    .allowsHitTesting(false)
                    .accessibilityElement()
                    .accessibilityLabel(Text(verbatim: PieceKind.allCases.map { Figure(piece: $0, mineral: m).title }.joined(separator: ", ")))
                VStack(spacing: 8) {
                    Text("El joc \(m.of) és teu").font(Theme.title(32)).fontWidth(.expanded).foregroundStyle(Theme.tin)
                        .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.6)
                    Text("Juga-hi: el teu bàndol serà \(m.of).").font(Theme.text(16)).foregroundStyle(Theme.quiet).multilineTextAlignment(.center)
                    Spacer()
                    Button { m.play(); Haptics.slot(); done() } label: { Text("Juga-hi") }.buttonStyle(.plaque)
                    HStack(spacing: 28) {
                        if let setCard {
                            ShareLink(item: setCard, preview: SharePreview(Text("El joc \(m.of) és teu"), image: setCard)) { Label("Comparteix", systemImage: "square.and.arrow.up") }
                        }
                        Button("Més tard", action: done)
                    }
                    .font(Theme.text(16, .semibold)).foregroundStyle(Theme.muted).frame(minHeight: 44)
                }
                .padding(.horizontal, 20).padding(.bottom, 6).padding(.top, foot + 26)
                .opacity(ready ? 1 : 0).allowsHitTesting(ready)
            }
        }
        .transition(.opacity)
    }

    /// The six dropping into line, spinning, and a flash when the last has landed.
    private func line(_ time: CFTimeInterval, _ m: Mineral, w: CGFloat, foot: CGFloat) -> GemScene {
        let side = w * 0.40, feet = foot - side * 0.31
        let square = CGRect(x: 0, y: feet + 0.052 * w - w, width: w, height: w)
        let since = reduceMotion ? 100 : time - crowned
        let items = Cave.lineUp.enumerated().map { i, place in
            let k = Float(min(1, max(0, (since - Double(i) * 0.19) / 0.28))), left = (1 - k) * (1 - k)
            let sway = reduceMotion ? 0 : Float(sin(time * 0.7 + Double(i) * 1.1)) * 0.55
            return GemItem(mesh: place.0.artCode, mineral: m,
                           at: [Float(place.1 - 0.5) * 3.04, left * 5 - Float(place.2 * side * 0.26 / w) * 3.04, Float(place.2) * 0.5],
                           turn: sway + left * 4 + TiltSource.shared.tilt.x, scale: 0.40, fade: k > 0 ? 1 : 0)
        }
        let landed = Float(since - 1.56)
        return GemScene(items: items, square: square, flash: landed > 0 ? 0.28 * exp(-6 * landed) : 0,
                        flashAt: CGPoint(x: w / 2, y: foot - side * 0.4), light: 1 + (landed > 0 ? 1.5 * exp(-3 * landed) : 0))
    }
}

/// How the stone comes apart: the same pieces every time, cracking as it charges and flying when it goes.
@MainActor private final class Breakage {
    private(set) var angle = 0.0
    private var last: CFTimeInterval = 0
    private let pieces: [(out: SIMD3<Float>, speed: Float, axis: SIMD3<Float>, spin: Float, toward: Float)]
    /// Cracks open on the taps you feel.
    private let taps: [Float]

    init() {
        var dice = Dice(5)
        func roll(_ range: ClosedRange<Double>) -> Float { Float(dice.roll(range)) }
        pieces = (GemGPU.shared.mesh("x-shards")?.centres ?? []).enumerated().map { i, centre in
            let jitter = SIMD3<Float>(roll(-0.25...0.25), roll(-0.2...0.3), roll(-0.25...0.25))
            return (normalize(centre - [0, 0.95, 0] + jitter), roll(5...13), normalize([roll(-1...1), roll(-1...1), roll(-1...1)] + [0, 0.01, 0]),
                    roll(-7...7), i % 3 == 0 ? roll(5...14) : 0)
        }
        taps = Haptics.beats(2).dropFirst().map { Float($0 / 2) }
    }

    func turn(_ now: CFTimeInterval, speed: Double) -> Double {
        angle += min(0.05, max(0, now - last)) * speed
        last = now
        return angle
    }

    func cracked(charge c: Float, inhale: Float, clock: Float) -> (move: [SIMD4<Float>], turn: [SIMD4<Float>]) {
        var move: [SIMD4<Float>] = [], turn: [SIMD4<Float>] = []
        for (i, p) in pieces.enumerated() {
            let open = min(1, max(0, (c - taps[i % taps.count]) / 0.06))
            let gap = open * (0.012 + 0.09 * c * c) * (1 - inhale)
            move.append(SIMD4(p.out * gap, 1))
            turn.append(SIMD4(p.axis, open * c * 0.09 * sin(clock * 31 + Float(i)) * (1 - inhale)))
        }
        return (move, turn)
    }

    /// `t` seconds after the break. Some come at you; `heading` is how the stone was turned, so they still do.
    func flown(_ t: Float, heading: Float) -> (move: [SIMD4<Float>], turn: [SIMD4<Float>]) {
        // Air takes their speed away; gravity does not let up.
        let far = (1 - exp(-3.2 * t)) / 3.2, fall = 1.8 * t * t, size = 1 - min(1, max(0, (t - 0.8) / 1.1))
        let ahead = SIMD3<Float>(-sin(heading), 0, cos(heading))
        return (pieces.map { SIMD4($0.out * ($0.speed * far) + ahead * ($0.toward * far) - [0, fall, 0], size) },
                pieces.map { SIMD4($0.axis, $0.spin * (far * 2.4 + t * 0.35)) })
    }
}

/// What to do, with a ring that closes while you do it.
private struct HoldHint: View {
    let colour: Color
    let pressed: Date?
    let seconds: Double

    var body: some View {
        VStack(spacing: 12) {
            TimelineView(.animation(paused: pressed == nil)) { time in
                let c = pressed.map { min(1, time.date.timeIntervalSince($0) / seconds) } ?? 0
                ZStack {
                    Circle().stroke(.white.opacity(0.14), lineWidth: 4)
                    Circle().trim(from: 0, to: c).stroke(colour, style: StrokeStyle(lineWidth: 4, lineCap: .round)).rotationEffect(.degrees(-90))
                        .shadow(color: colour, radius: 6)
                    Circle().fill(colour.opacity(0.18 + c * 0.6)).padding(12 - c * 5)
                    Image(systemName: "hand.tap.fill").font(.system(size: 22, weight: .semibold)).foregroundStyle(.white)
                }
                .frame(width: 76, height: 76)
                .scaleEffect(pressed == nil ? 1 : 1.12)
            }
            .phaseAnimator([1.0, 1.06]) { ring, scale in ring.scaleEffect(pressed == nil ? scale : 1) } animation: { _ in .easeInOut(duration: 0.9) }
            Text(pressed == nil ? "Mantén per tallar-la" : "Aguanta").font(Theme.text(16, .semibold)).foregroundStyle(Theme.tin).contentTransition(.opacity)
        }
        .animation(Motion.press, value: pressed == nil)
    }
}

/// A repeatable stream, so every redraw puts the same splinter in the same place.
private struct Dice {
    private var state: UInt64
    init(_ seed: UInt64) { state = seed &* 0x9E3779B97F4A7C15 | 1 }
    mutating func roll(_ range: ClosedRange<Double> = 0...1) -> Double {
        state ^= state << 13; state ^= state >> 7; state ^= state << 17
        return range.lowerBound + Double(state % 10_000) / 10_000 * (range.upperBound - range.lowerBound)
    }
}

/// Specks drawn into the stone, faster the harder it is charged.
private struct Motes: View {
    let colour: Color
    let charge: Double
    let t: Double

    var body: some View {
        Canvas { context, size in
            guard charge > 0.02 else { return }
            var dice = Dice(11)
            for _ in 0..<44 {
                let angle = dice.roll(0...(2 * .pi)), speed = dice.roll(0.5...1.1), shift = dice.roll(), big = dice.roll(1.2...3.2)
                let k = (t * speed + shift).truncatingRemainder(dividingBy: 1)
                let reach = size.width * 0.5 * (1 - k * k) + size.width * 0.08
                let at = CGPoint(x: size.width / 2 + cos(angle) * reach, y: size.height / 2 + sin(angle) * reach)
                context.fill(Path(ellipseIn: CGRect(x: at.x, y: at.y, width: big, height: big)), with: .color(colour.opacity(charge * min(1, k * 2.5))))
            }
        }
        .blendMode(.plusLighter)
        .allowsHitTesting(false)
    }
}

/// The wave of pressure from the break.
private struct Ring: View {
    let colour: Color
    let t: Double

    var body: some View {
        Canvas { context, size in
            guard t < 0.9 else { return }
            let centre = CGPoint(x: size.width / 2, y: size.height / 2)
            let k = 1 - pow(1 - t / 0.9, 3), r = size.width * 0.12 + size.width * 0.62 * k
            context.stroke(Path(ellipseIn: CGRect(x: centre.x - r, y: centre.y - r, width: r * 2, height: r * 2)),
                           with: .color(colour.opacity(pow(1 - t / 0.9, 1.4))), lineWidth: 9 * (1 - k) + 1)
        }
        .blendMode(.plusLighter)
        .allowsHitTesting(false)
    }
}

/// Slow beams behind a prize.
private struct Rays: View {
    let colour: Color
    let t: Double

    var body: some View {
        Canvas { context, size in
            let centre = CGPoint(x: size.width / 2, y: size.height / 2), r = size.width / 2
            for i in 0..<14 {
                let angle = Double(i) / 14 * 2 * .pi + t * 0.12, wide = i % 2 == 0 ? 0.11 : 0.05
                var beam = Path()
                beam.move(to: centre)
                beam.addArc(center: centre, radius: r, startAngle: .radians(angle - wide), endAngle: .radians(angle + wide), clockwise: false)
                beam.closeSubpath()
                context.fill(beam, with: .radialGradient(Gradient(colors: [colour.opacity(0.34), colour.opacity(0.1), .clear]), center: centre, startRadius: 0, endRadius: r * 0.92))
            }
        }
        .blur(radius: 14)
        .opacity(min(1, t * 1.6))
        .blendMode(.plusLighter)
        .allowsHitTesting(false)
    }
}

/// Glints that keep catching on the new piece.
private struct Twinkles: View {
    let colour: Color
    let t: Double

    var body: some View {
        Canvas { context, size in
            var dice = Dice(23)
            for _ in 0..<9 {
                let x = dice.roll(0.15...0.85), y = dice.roll(0.05...0.95), every = dice.roll(1.4...3.2), shift = dice.roll(), big = dice.roll(8...18)
                let k = (t / every + shift).truncatingRemainder(dividingBy: 1)
                guard k < 0.3 else { continue }
                let s = sin(k / 0.3 * .pi) * big
                context.fill(Glint().path(in: CGRect(x: size.width * x - s / 2, y: size.height * y - s / 2, width: s, height: s)), with: .color(.white))
            }
        }
        .opacity(min(1, max(0, t - 0.5)))
        .blendMode(.plusLighter)
        .allowsHitTesting(false)
    }
}
