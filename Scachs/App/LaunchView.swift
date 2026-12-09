import SwiftUI
import QuartzCore

/// First thing on screen: the crystal knight coming into the light, one glint across it, the name under it. A tap skips it.
struct LaunchView: View {
    var done: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        LaunchStone(reduceMotion: reduceMotion, done: done)
            .background(Theme.field)
            .ignoresSafeArea()
            .contentShape(Rectangle())
            .onTapGesture(perform: done)
            .accessibilityHidden(true)
    }
}

private struct LaunchStone: UIViewRepresentable {
    let reduceMotion: Bool
    let done: () -> Void
    func makeUIView(context: Context) -> StoneView { StoneView(reduceMotion: reduceMotion, done: done) }
    func updateUIView(_ view: StoneView, context: Context) {}
}

/// Core Animation, not SwiftUI: it runs in the render server, so it stays smooth while the first screen blocks the main thread.
private final class StoneView: UIView {
    private let reduceMotion: Bool
    private let done: () -> Void
    private var started = false
    private static let quint = CAMediaTimingFunction(controlPoints: 0.22, 1, 0.36, 1)

    init(reduceMotion: Bool, done: @escaping () -> Void) {
        self.reduceMotion = reduceMotion
        self.done = done
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard !started, bounds.width > 0 else { return }
        started = true

        let image = PieceImage.load("launch-knight")
        let height = min(bounds.height * 0.3, 260), width = height * image.size.width / max(image.size.height, 1)
        let knight = UIImageView(image: image)
        knight.frame = CGRect(x: bounds.midX - width / 2, y: bounds.midY - height * 0.66, width: width, height: height)
        // The crag under it, its top where the knight's foot is.
        let cave = UIImageView(image: Cave.image(.amethyst))
        let caveHeight = bounds.width * Cave.ratio
        cave.frame = CGRect(x: 0, y: knight.frame.maxY - caveHeight * Cave.foot, width: bounds.width, height: caveHeight)
        addSubview(cave)
        addSubview(knight)
        fade(cave.layer, at: 0, for: 0.5)

        let name = UILabel()
        name.text = "Scachs"
        name.font = .systemFont(ofSize: 40, weight: .bold)
        name.textColor = UIColor(Theme.tin)
        name.sizeToFit()
        name.center = CGPoint(x: bounds.midX, y: knight.frame.maxY + caveHeight * (1 - Cave.foot) + 24)
        addSubview(name)

        guard !reduceMotion else {
            fade(knight.layer, at: 0, for: 0.3)
            fade(name.layer, at: 0, for: 0.3)
            finish(after: 0.8)
            return
        }

        // A white copy of the knight, shown only where a narrow band is passing.
        let glint = UIImageView(image: image.withRenderingMode(.alwaysTemplate))
        glint.tintColor = .white
        glint.frame = knight.bounds
        let band = CAGradientLayer()
        band.colors = [UIColor.clear.cgColor, UIColor.black.withAlphaComponent(0.75).cgColor, UIColor.clear.cgColor]
        band.startPoint = CGPoint(x: 0, y: 0.3)
        band.endPoint = CGPoint(x: 1, y: 0.7)
        band.locations = [1, 1.15, 1.3]
        band.frame = knight.bounds
        glint.layer.mask = band
        knight.addSubview(glint)

        fade(knight.layer, at: 0.05, for: 0.6)
        let grow = CABasicAnimation(keyPath: "transform.scale")
        grow.fromValue = 0.88
        grow.toValue = 1
        grow.duration = 1.1
        grow.timingFunction = Self.quint
        knight.layer.add(grow, forKey: "grow")

        let sweep = CABasicAnimation(keyPath: "locations")
        sweep.fromValue = [-0.3, -0.15, 0]
        sweep.toValue = [1, 1.15, 1.3]
        sweep.beginTime = CACurrentMediaTime() + 0.55
        sweep.duration = 0.8
        sweep.fillMode = .backwards
        sweep.timingFunction = CAMediaTimingFunction(controlPoints: 0.65, 0, 0.35, 1)
        band.add(sweep, forKey: "sweep")

        fade(name.layer, at: 0.45, for: 0.6)
        finish(after: 1.6)
    }

    private func finish(after delay: TimeInterval) { DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: done) }

    private func fade(_ layer: CALayer, at delay: CFTimeInterval, for duration: CFTimeInterval) {
        let a = CABasicAnimation(keyPath: "opacity")
        a.fromValue = 0
        a.toValue = 1
        a.beginTime = CACurrentMediaTime() + delay
        a.duration = duration
        a.timingFunction = Self.quint
        a.fillMode = .backwards
        layer.add(a, forKey: "fade")
    }
}
