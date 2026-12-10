import CoreHaptics
import SwiftUI

/// Cutting a full stone: choose one of two, hold to break it open, and what was inside comes out and takes its place.
struct CutView: View {
    let done: () -> Void

    private enum Stage { case choose, hold, out, series }
    @State private var stage = Stage.choose
    @State private var offer = Cutting.offer(Progress.shared.figures)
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
    @State private var arrived = 0
    @State private var work: Task<Void, Never>?
    @State private var rumble: [CHHapticPatternPlayer] = []
    /// Resets on its own when the system takes the touch away, which a plain drag never reports.
    @GestureState private var finger = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
        .accessibilityAddTraits(.isModal)
        .task { await begin() }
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
        Task { await GemView.preload(.figure(inside)); card = Cave.card(inside) }
        withAnimation(.spring(duration: 0.7, bounce: 0.18)) { mineral = m; stage = .hold }
    }

    // MARK: Cutting

    private func cutting(_ w: CGFloat, _ h: CGFloat) -> some View {
        let side = w * 0.72, foot = w * Cave.ratio * Cave.foot
        let centre = CGPoint(x: w / 2, y: foot - side * (0.5 - 0.052))
        // Where the eye is: the middle of the stone, not of its square.
        let heart = CGPoint(x: w / 2, y: foot - side * 0.30)
        return ZStack(alignment: .top) {
            TimelineView(.animation) { time in
                let c = charge(at: time.date)
                let since = burst.map { time.date.timeIntervalSince($0) }
                let after = since.map { max(0, $0 - Self.breath) }
                let out = (since ?? 0) >= Self.breath
                ZStack {
                    if let m = mineral {
                        if out, !reduceMotion { Rays(colour: m.light, t: after ?? 0).frame(width: w * 1.5, height: w * 1.5).position(heart) }
                        if !out {
                            if !reduceMotion, since == nil { Motes(colour: m.light, charge: c, t: time.date.timeIntervalSinceReferenceDate).frame(width: w, height: w).position(heart) }
                            stone(m, side: side, charge: c, inhale: since.map { $0 / Self.breath } ?? 0, t: time.date.timeIntervalSinceReferenceDate)
                                .position(centre)
                                // It is gone when it breaks: nothing of it lingers over what comes out.
                                .transition(.identity)
                        } else if let figure, let t = after {
                            // It springs up out of the light, spinning, and settles into its slow sway.
                            let spring = reduceMotion ? 1 : 1 - exp(-7 * t) * cos(10 * t) * 0.5
                            GemView(subject: .figure(figure), phase: t / 7 + 1.5 * (1 - exp(-1.8 * t)))
                                .frame(width: side, height: side)
                                .brightness(max(0, 0.7 - t * 1.3))
                                .scaleEffect(spring, anchor: .bottom)
                                .shadow(color: m.light.opacity(0.7), radius: 24)
                                .position(centre)
                            if !reduceMotion {
                                Burst(colour: m.light, t: t).frame(width: w, height: h * 2).position(heart)
                                Twinkles(colour: m.light, t: t).frame(width: side, height: side * 0.8).position(heart)
                            }
                        }
                    }
                }
                .frame(width: w, height: h)
                .overlay {
                    if let t = after, out, t < 0.3, !reduceMotion, let m = mineral {
                        RadialGradient(colors: [.white, m.light.opacity(0.6), .clear], center: UnitPoint(x: 0.5, y: heart.y / h), startRadius: 0, endRadius: h * 0.7)
                            .opacity(0.85 * pow(1 - t / 0.3, 2)).blendMode(.plusLighter).ignoresSafeArea()
                    }
                }
            }
            .allowsHitTesting(false)
            VStack(spacing: 0) {
                Color.clear.frame(height: foot + 14)
                if stage == .hold, let m = mineral {
                    Text("La sèrie \(m.of)").font(Theme.title(26)).foregroundStyle(Theme.tin)
                    Spacer()
                    HoldHint(colour: m.light, pressed: pressed, seconds: Self.hold)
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

    private func stone(_ m: Mineral, side: CGFloat, charge c: Double, inhale: Double, t: Double) -> some View {
        let shake = reduceMotion ? 0 : c * c * (1 - min(1, inhale))
        let picture = GemView(subject: .rough(m), phase: t / 7)
        return picture
            .overlay {
                Cracks(colour: m.light, charge: c, thresholds: Haptics.beats(Self.hold).dropFirst().map { $0 / Self.hold })
                    .mask { picture }
            }
            .frame(width: side, height: side)
            .brightness(c * 0.18 + inhale * 0.5)
            .shadow(color: m.light.opacity(0.45 + c * 0.55), radius: 18 + c * 40)
            .scaleEffect(1 + c * 0.07 - inhale * 0.2, anchor: .center)
            .offset(x: sin(t * 61) * shake * 6, y: cos(t * 47) * shake * 4)
            .rotationEffect(.degrees(sin(t * 53) * shake * 2.4), anchor: .bottom)
    }

    private func charge(at now: Date) -> Double {
        if burst != nil { return 1 }
        if let pressed { return min(1, now.timeIntervalSince(pressed) / Self.hold) }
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
        guard stage == .hold, burst == nil, let m = mineral, let cut = Progress.shared.cut(m) else { return }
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

    // MARK: What came out

    @ViewBuilder private var prize: some View {
        if let figure {
            let owned = Progress.shared.figures, complete = Cutting.isComplete(figure.mineral, in: owned)
            VStack(spacing: 8) {
                Text(verbatim: figure.title).font(Theme.title(32)).fontWidth(.expanded).foregroundStyle(Theme.tin)
                    .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.6).padding(.horizontal, 20)
                Text("\(figure.mineral.name), \(Cutting.count(figure.mineral, in: owned)) de 6").font(Theme.text(15)).foregroundStyle(Theme.muted)
            }
            .opacity(named ? 1 : 0).offset(y: named || reduceMotion ? 0 : 22)
            Spacer(minLength: 8)
            // Its place stays empty until it drops in.
            ZStack {
                SeriesStrip(mineral: figure.mineral, owned: slotted ? owned : owned.filter { $0 != figure })
                HStack(spacing: 0) {
                    ForEach(PieceKind.allCases, id: \.self) { piece in
                        ZStack {
                            if piece == figure.piece {
                                Circle().fill(figure.mineral.light.opacity(0.35)).blur(radius: 10).opacity(slotted ? 1 : 0)
                                    .scaleEffect(slotted ? 1 : 2.6)
                            }
                        }
                        .frame(maxWidth: .infinity).aspectRatio(1, contentMode: .fit)
                    }
                }
                .allowsHitTesting(false)
            }
            .padding(.horizontal, 20)
            .opacity(named ? 1 : 0)
            Spacer(minLength: 8)
            VStack(spacing: 4) {
                if complete {
                    Button { Task { await crown() } } label: { Text("Mira el joc sencer") }.buttonStyle(.plaque)
                } else if Progress.shared.stonesReady > 0 {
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
        offer = Cutting.offer(Progress.shared.figures)
        named = false; slotted = false; ready = false; burst = nil; pressed = nil; released = (.distantPast, 0); figure = nil; card = nil
        withAnimation(Motion.state) { mineral = nil; stage = .choose; landed = false }
        Task { await begin() }
    }

    private func begin() async {
        for m in offer { await GemView.preload(.rough(m)) }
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
        withAnimation(Motion.state) { stage = .series }
        guard let m = mineral else { return }
        for piece in PieceKind.allCases { await GemView.preload(.figure(Figure(piece: piece, mineral: m))) }
        setCard = Cave.card(set: m)
        for i in 1...6 {
            try? await Task.sleep(for: .milliseconds(190))
            withAnimation(.spring(duration: 0.5, bounce: 0.3)) { arrived = i }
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
                ForEach(Array(Cave.lineUp.enumerated()), id: \.element.0) { i, place in
                    GemView(subject: .figure(Figure(piece: place.0, mineral: m)), moving: true)
                        .frame(width: side, height: side)
                        .shadow(color: m.light.opacity(0.6), radius: 16)
                        .position(x: w * place.1, y: foot - side * 0.62 + place.2 * side * 0.26)
                        .offset(y: arrived > i || reduceMotion ? 0 : -h * 0.5)
                        .opacity(arrived > i ? 1 : 0)
                }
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

/// Light finding its way out: each crack opens on one of the taps you feel.
private struct Cracks: View {
    let colour: Color
    let charge: Double
    let thresholds: [Double]

    var body: some View {
        Canvas { context, size in
            var dice = Dice(7)
            context.addFilter(.shadow(color: colour, radius: 6))
            for (i, start) in thresholds.enumerated() where charge >= start {
                var angle = Double(i) * 2.4 + dice.roll(-0.4...0.4)
                var point = CGPoint(x: size.width * (0.5 + dice.roll(-0.08...0.08)), y: size.height * (0.66 + dice.roll(-0.08...0.08)))
                var path = Path()
                path.move(to: point)
                for _ in 0..<5 {
                    angle += dice.roll(-0.7...0.7)
                    let step = size.width * dice.roll(0.04...0.09)
                    point = CGPoint(x: point.x + cos(angle) * step, y: point.y + sin(angle) * step)
                    path.addLine(to: point)
                }
                let open = min(1, (charge - start) / 0.12 + 0.25)
                context.stroke(path.trimmedPath(from: 0, to: open), with: .color(.white), style: StrokeStyle(lineWidth: 1 + charge * 1.8, lineCap: .round, lineJoin: .round))
            }
        }
        .blendMode(.plusLighter)
        .allowsHitTesting(false)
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

/// The break: a ring of pressure and splinters that fly, tumble and fall.
private struct Burst: View {
    let colour: Color
    let t: Double

    var body: some View {
        Canvas { context, size in
            let centre = CGPoint(x: size.width / 2, y: size.height / 2)
            if t < 0.9 {
                let k = 1 - pow(1 - t / 0.9, 3), r = size.width * 0.12 + size.width * 0.62 * k
                context.stroke(Path(ellipseIn: CGRect(x: centre.x - r, y: centre.y - r, width: r * 2, height: r * 2)),
                               with: .color(colour.opacity(pow(1 - t / 0.9, 1.4))), lineWidth: 22 * (1 - k) + 2)
            }
            guard t < 2.4 else { return }
            var dice = Dice(3)
            for i in 0..<96 {
                let angle = dice.roll(0...(2 * .pi)), speed = dice.roll(260...1150), spin = dice.roll(-9...9), long = dice.roll(7...34), life = dice.roll(1.0...2.4)
                guard t < life else { continue }
                // Air takes their speed away; gravity does not let up.
                let flown = speed * (1 - exp(-2.8 * t)) / 2.8
                var piece = context
                piece.translateBy(x: centre.x + cos(angle) * flown, y: centre.y + sin(angle) * flown + 150 * t * t)
                piece.rotate(by: .radians(spin * t))
                var shard = Path()
                shard.move(to: CGPoint(x: 0, y: -long / 2)); shard.addLine(to: CGPoint(x: long * 0.3, y: long / 2)); shard.addLine(to: CGPoint(x: -long * 0.24, y: long * 0.3)); shard.closeSubpath()
                // They catch the light as they turn.
                let glint = abs(sin(spin * t * 1.7 + Double(i)))
                let fade = min(1, (life - t) / (life * 0.5))
                piece.fill(shard, with: .color((glint > 0.8 ? .white : colour).opacity(fade * (0.65 + glint * 0.35))))
            }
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
