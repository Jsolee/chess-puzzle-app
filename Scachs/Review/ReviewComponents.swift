import SwiftUI

/// A cut stone for each class of move: told apart by glyph first, then colour.
struct MoveClassBadge: View {
    let cls: MoveClass
    var size: CGFloat = 20
    var body: some View {
        ZStack {
            Image(uiImage: PieceImage.load("stone-\(cls == .forced ? "best" : cls.rawValue)")).resizable().interpolation(.high)
            glyph.shadow(color: .black.opacity(0.55), radius: size * 0.04, y: size * 0.02)
        }
        .frame(width: size, height: size)
        .shadow(color: cls.fill.opacity(0.65), radius: size * 0.22)
        .accessibilityElement(children: .ignore).accessibilityLabel(cls.displayName)
    }

    @ViewBuilder private var glyph: some View {
        switch cls.glyph {
        case "star": icon("star.fill")
        case "thumb": icon("hand.thumbsup.fill")
        case "check": icon("checkmark")
        case "book": icon("book.fill")
        case "x": icon("xmark")
        case "forced": icon("arrow.right")
        default:
            Text(verbatim: cls.glyph).font(.custom(Theme.TextWeight.semibold.rawValue, fixedSize: size * (cls.glyph.count > 1 ? 0.54 : 0.68)))
                .tracking(-0.3).foregroundStyle(.white)
        }
    }
    private func icon(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: size * 0.44, weight: .bold)).foregroundStyle(.white)
    }
}

/// A scatter of four-point glints that opens from a point and is gone: for a move worth stopping at.
struct Glints: View {
    var color: Color
    var radius: CGFloat = 60
    @State private var t: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            ForEach(0..<14, id: \.self) { i in
                let angle = Double(i) / 14 * 2 * .pi + Double(i % 3) * 0.35
                let reach = radius * (0.55 + CGFloat((i * 7) % 5) / 8)
                Glint().fill(i % 3 == 0 ? .white : color)
                    .frame(width: CGFloat(6 + (i * 5) % 9), height: CGFloat(6 + (i * 5) % 9))
                    .offset(x: cos(angle) * reach * t, y: sin(angle) * reach * t)
                    .scaleEffect(1 - t * 0.5)
                    .opacity(Double(1 - t * t))
            }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
        .opacity(reduceMotion ? 0 : 1)
        .onAppear { withAnimation(.timingCurve(0.16, 1, 0.3, 1, duration: 0.95)) { t = 1 } }
    }
}

struct Glint: Shape {
    func path(in r: CGRect) -> Path {
        let c = CGPoint(x: r.midX, y: r.midY), k = r.width * 0.09
        return Path { p in
            p.move(to: CGPoint(x: c.x, y: r.minY))
            p.addQuadCurve(to: CGPoint(x: r.maxX, y: c.y), control: CGPoint(x: c.x + k, y: c.y - k))
            p.addQuadCurve(to: CGPoint(x: c.x, y: r.maxY), control: CGPoint(x: c.x + k, y: c.y + k))
            p.addQuadCurve(to: CGPoint(x: r.minX, y: c.y), control: CGPoint(x: c.x - k, y: c.y + k))
            p.addQuadCurve(to: CGPoint(x: c.x, y: r.minY), control: CGPoint(x: c.x - k, y: c.y - k))
        }
    }
}

/// White's share of the game, as a column of light in a tube.
struct EvalBar: View {
    let winPercent: Double
    let label: String
    let flipped: Bool
    var body: some View {
        GeometryReader { g in
            let white = g.size.height * CGFloat(max(3, min(97, winPercent)) / 100)
            ZStack(alignment: flipped ? .top : .bottom) {
                Capsule().fill(Color(hex: 0x1B1930))
                Rectangle().fill(LinearGradient(colors: [Color(hex: 0xFFFFFF), Color(hex: 0xC9C1FF)], startPoint: flipped ? .bottom : .top, endPoint: flipped ? .top : .bottom))
                    .frame(height: white)
                    .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.55), value: winPercent)
            }
            .clipShape(Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.14), lineWidth: 1))
        }
        .accessibilityElement().accessibilityLabel("Avaluació \(label)")
    }
}

/// The game as a landscape of light: White's ground rising and falling, a stone on every moment that mattered.
/// Drag to scrub, with a detent per move.
struct EvalGraph: View {
    let values: [Double?]          // white win percent per position
    var marks: [(ply: Int, cls: MoveClass)] = []
    var current: Int?
    var flipped = false
    var onScrub: ((Int) -> Void)?
    /// For a graph inside a scrolling page: a tap goes there, a drag still scrolls.
    var onTap: ((Int) -> Void)?

    private func index(at x: CGFloat, width: CGFloat) -> Int {
        max(0, min(values.count - 1, Int((x / width * CGFloat(values.count - 1)).rounded())))
    }

    var body: some View {
        GeometryReader { g in
            Canvas { ctx, size in
                guard values.count > 1 else { return }
                let w = size.width, h = size.height, step = w / CGFloat(values.count - 1)
                func y(_ v: Double) -> CGFloat { let t = CGFloat(v / 100); return flipped ? 6 + t * (h - 12) : 6 + (1 - t) * (h - 12) }
                let known = values.enumerated().compactMap { i, v in v.map { CGPoint(x: CGFloat(i) * step, y: y($0)) } }
                guard let first = known.first, let last = known.last else { return }
                var line = Path()
                line.move(to: first)
                for (a, b) in zip(known, known.dropFirst()) {
                    let mid = (a.x + b.x) / 2
                    line.addCurve(to: b, control1: CGPoint(x: mid, y: a.y), control2: CGPoint(x: mid, y: b.y))
                }
                var area = line
                area.addLine(to: CGPoint(x: last.x, y: flipped ? 0 : h))
                area.addLine(to: CGPoint(x: first.x, y: flipped ? 0 : h))
                area.closeSubpath()
                ctx.fill(area, with: .linearGradient(Gradient(colors: [.white.opacity(0.62), Color(hex: 0x8F7BFF).opacity(0.30), Color(hex: 0x4A3FA8).opacity(0.04)]),
                                                     startPoint: CGPoint(x: 0, y: flipped ? h : 0), endPoint: CGPoint(x: 0, y: flipped ? 0 : h)))
                ctx.stroke(Path { $0.move(to: CGPoint(x: 0, y: h / 2)); $0.addLine(to: CGPoint(x: w, y: h / 2)) },
                           with: .color(.white.opacity(0.22)), style: StrokeStyle(lineWidth: 0.75, dash: [1.5, 4]))
                var glow = ctx
                glow.addFilter(.shadow(color: Color(hex: 0xB9AEFF), radius: 4))
                glow.stroke(line, with: .color(.white), style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
                if let c = current, c < values.count {
                    let x = CGFloat(c) * step
                    ctx.stroke(Path { $0.move(to: CGPoint(x: x, y: 0)); $0.addLine(to: CGPoint(x: x, y: h)) }, with: .color(.white.opacity(0.7)), lineWidth: 1)
                    if let v = values[c] {
                        glow.fill(Path(ellipseIn: CGRect(x: x - 4.5, y: y(v) - 4.5, width: 9, height: 9)), with: .color(.white))
                    }
                }
                let stoneSize = min(15, h * 0.22)
                for m in marks where m.ply < values.count {
                    guard let v = values[m.ply] else { continue }
                    let name = "stone-\(m.cls == .forced ? "best" : m.cls.rawValue)"
                    var s = ctx
                    s.addFilter(.shadow(color: m.cls.fill.opacity(0.9), radius: 3))
                    s.draw(Image(uiImage: PieceImage.load(name)), in: CGRect(x: CGFloat(m.ply) * step - stoneSize / 2, y: y(v) - stoneSize / 2, width: stoneSize, height: stoneSize))
                }
            }
            .contentShape(Rectangle())
            .gesture(onScrub == nil ? nil : DragGesture(minimumDistance: 0).onChanged { v in
                guard values.count > 1 else { return }
                onScrub?(index(at: v.location.x, width: g.size.width))
            })
            .gesture(onTap == nil ? nil : SpatialTapGesture().onEnded { v in
                guard values.count > 1 else { return }
                onTap?(index(at: v.location.x, width: g.size.width))
            })
        }
        .accessibilityElement().accessibilityLabel("Gràfic d'avaluació")
    }
}

extension View {
    /// The graph's glass.
    func wireFrame() -> some View {
        clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous)).glassCard(radius: 16)
    }

    /// The coach's card: the move, its class and the evaluation on top, the note below, lit by the class of the move.
    func manuscript(_ tint: Color = .white) -> some View {
        padding(.horizontal, 15).padding(.vertical, 13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassCard(tint: tint, radius: 22)
    }
}

extension Score {
    /// "+0,74", "-1,20", "M3" with the sign of the side it favours, seen from White.
    func whiteLabel(sideToMove: Side) -> String {
        switch self {
        case .cp(let c):
            let v = Double(sideToMove == .white ? c : -c) / 100
            return (v >= 0 ? "+" : "") + v.formatted(.number.precision(.fractionLength(1)))
        case .mate(let m):
            let mine = sideToMove == .white ? m : -m
            return (mine >= 0 ? "M" : "-M") + "\(abs(m))"
        }
    }
}
