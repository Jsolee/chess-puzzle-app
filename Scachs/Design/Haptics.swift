import CoreHaptics
import SwiftUI

/// The hand's half of every moment. Short knocks for things you touch; sound-like shapes, rising and dying,
/// for things you watch happen: a stone charging, breaking open, filling.
@MainActor enum Haptics {
    private static var engine: CHHapticEngine? = {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return nil }
        let e = try? CHHapticEngine()
        e?.playsHapticsOnly = true
        e?.isAutoShutdownEnabled = true
        e?.resetHandler = { try? e?.start() }
        try? e?.start()
        return e
    }()
    static var enabled: Bool { UserDefaults.standard.object(forKey: "haptics") as? Bool ?? true }

    private typealias Knock = (at: Double, intensity: Float, sharpness: Float)

    // MARK: Touch

    static func tap(_ intensity: Float = 0.5, sharpness: Float = 0.6) { play([knock((0, intensity, sharpness))]) }
    /// Any button going down: low and short, so it reads as the surface giving.
    static func press() { tap(0.42, sharpness: 0.35) }
    /// Moving between tabs or segments.
    static func select() { tap(0.36, sharpness: 0.82) }
    static func lift() { tap(0.35, sharpness: 0.35) }
    static func step() { tap(0.18, sharpness: 0.9) }

    // MARK: The board

    static func place() { play(knocks([(0, 0.62, 0.75), (0.028, 0.24, 0.3)])) }
    static func capture() { play(knocks([(0, 0.85, 0.55), (0.035, 0.42, 0.25), (0.07, 0.2, 0.2)])) }
    static func wrong() { play(knocks([(0, 0.55, 0.12), (0.09, 0.36, 0.1)])) }
    static func mate() { play(knocks([(0, 1, 0.3), (0.1, 0.7, 0.2)]), hum: hum(0.1, 0.42, 0.55, 0.1), curve: fall(from: 0.1, to: 0.52)) }

    /// A roll that follows the wave across the board.
    static func reflex() {
        var beats: [Knock] = []
        for t in stride(from: 0.0, to: 0.72, by: 0.06) {
            beats.append((t, Float(0.68 - t * 0.62), Float(0.62 + t * 0.35)))
        }
        play(knocks(beats), hum: hum(0, 0.6, 0.38, 0.25), curve: fall(from: 0.1, to: 0.6))
    }

    /// What a move was worth, felt before it is read. Ordinary moves stay quiet.
    static func verdict(_ cls: MoveClass) {
        switch cls {
        case .brilliant, .great: play(knocks([(0, 0.45, 0.6), (0.07, 0.6, 0.75), (0.14, 0.8, 0.95), (0.23, 0.35, 1)]))
        case .best: play(knocks([(0, 0.4, 0.8), (0.07, 0.6, 0.9)]))
        case .mistake, .miss: play(knocks([(0, 0.65, 0.2)]), hum: hum(0.02, 0.16, 0.35, 0.05))
        case .blunder: play(knocks([(0, 1, 0.15), (0.13, 0.8, 0.1)]), hum: hum(0.13, 0.22, 0.5, 0.02), curve: fall(from: 0.13, to: 0.35))
        default: break
        }
    }

    // MARK: Moments you watch

    /// When the taps of a charge land, in seconds: closer and closer. The cracks on a stone open on them.
    static func beats(_ seconds: Double) -> [Double] {
        var times: [Double] = [], t = 0.0, gap = seconds / 6
        while t < seconds - 0.02 {
            times.append(t)
            t += gap; gap = max(0.045, gap * 0.8)
        }
        return times
    }

    /// Holding to cut a stone: a rumble that swells and sharpens, with ticks closing in. Stop it if the finger lifts.
    static func charge(_ seconds: Double) -> [CHHapticPatternPlayer] {
        let knocksIn = beats(seconds).map { t in let k = Float(t / seconds); return (at: t, intensity: 0.3 + k * 0.7, sharpness: 0.3 + k * 0.65) }
        return play(knocks(knocksIn), hum: hum(0, seconds, 1, 0.4), curve: [
            curve(.hapticIntensityControl, [(0, 0.12), (Float(seconds) * 0.6, 0.45), (Float(seconds), 0.95)]),
            curve(.hapticSharpnessControl, [(0, -0.3), (Float(seconds), 0.35)]),
        ])
    }

    /// The stone opens: two heavy knocks, a ringing that dies away and splinters falling further apart.
    static func shatter() {
        play(knocks([(0, 1, 0.35), (0.032, 1, 0.95), (0.13, 0.7, 0.9), (0.19, 0.55, 1), (0.27, 0.46, 0.85), (0.36, 0.36, 1), (0.48, 0.27, 0.9), (0.63, 0.19, 1), (0.82, 0.12, 0.95)]),
             hum: hum(0.01, 0.9, 1, 0.3), curve: fall(from: 0.07, to: 0.9))
    }

    /// Something with weight coming to rest.
    static func land(_ weight: Float = 0.7) { play(knocks([(0, weight, 0.3), (0.034, weight * 0.4, 0.2)])) }
    /// A figure dropping into its place: a thunk and its little ring.
    static func slot() { play(knocks([(0, 0.95, 0.45), (0.045, 0.5, 0.9), (0.12, 0.22, 1)])) }
    /// A series made whole: a swell, three rising strikes and a long fade.
    static func crown() {
        play(knocks([(0.18, 0.55, 0.5), (0.3, 0.75, 0.7), (0.42, 1, 0.85), (0.47, 0.7, 0.4), (0.68, 0.3, 1), (0.84, 0.18, 1)]),
             hum: hum(0, 1.2, 0.75, 0.35), curve: [curve(.hapticIntensityControl, [(0, 0.1), (0.42, 1), (0.6, 0.55), (1.2, 0.02)])])
    }

    /// Colour rising inside a stone, ending in a click when it settles.
    static func fill(_ seconds: Double) {
        play([knock((seconds + 0.02, 0.7, 0.8))], hum: hum(0, seconds, 0.7, 0.25), curve: [
            curve(.hapticIntensityControl, [(0, 0.08), (Float(seconds) * 0.7, 0.55), (Float(seconds), 0.7)]),
            curve(.hapticSharpnessControl, [(0, -0.25), (Float(seconds), 0.3)]),
        ])
    }

    /// A figure counting up: ticks like a dial, slowing as it arrives.
    static func count(_ seconds: Double, after delay: Double = 0) {
        var beats: [Knock] = [], t = 0.0, gap = 0.045
        while t < seconds - 0.08 {
            beats.append((delay + t, 0.22 + Float(t / seconds) * 0.2, 0.85))
            t += gap; gap *= 1.16
        }
        beats.append((delay + seconds, 0.65, 0.5))
        play(knocks(beats))
    }

    // MARK: Building blocks

    private static func knock(_ k: Knock) -> CHHapticEvent {
        CHHapticEvent(eventType: .hapticTransient, parameters: [
            .init(parameterID: .hapticIntensity, value: k.intensity), .init(parameterID: .hapticSharpness, value: k.sharpness),
        ], relativeTime: k.at)
    }
    private static func knocks(_ k: [Knock]) -> [CHHapticEvent] { k.map(knock) }
    private static func hum(_ at: Double, _ duration: Double, _ intensity: Float, _ sharpness: Float) -> CHHapticEvent {
        CHHapticEvent(eventType: .hapticContinuous, parameters: [
            .init(parameterID: .hapticIntensity, value: intensity), .init(parameterID: .hapticSharpness, value: sharpness),
        ], relativeTime: at, duration: duration)
    }
    private static func curve(_ id: CHHapticDynamicParameter.ID, _ points: [(Float, Float)]) -> CHHapticParameterCurve {
        CHHapticParameterCurve(parameterID: id, controlPoints: points.map { .init(relativeTime: TimeInterval($0.0), value: $0.1) }, relativeTime: 0)
    }
    /// The hum holds until `from`, then dies away.
    private static func fall(from: Float, to: Float) -> [CHHapticParameterCurve] {
        [curve(.hapticIntensityControl, [(0, 1), (from, 1), (to, 0.05)])]
    }

    /// A curve scales everything in its pattern, so the hum and its curve play apart from the knocks.
    @discardableResult
    private static func play(_ knocks: [CHHapticEvent], hum: CHHapticEvent? = nil, curve: [CHHapticParameterCurve] = []) -> [CHHapticPatternPlayer] {
        guard enabled, let engine else { return [] }
        try? engine.start()
        let patterns = [try? CHHapticPattern(events: knocks, parameters: []), hum.flatMap { try? CHHapticPattern(events: [$0], parameterCurves: curve) }]
        return patterns.compactMap { pattern in
            guard let pattern, let player = try? engine.makePlayer(with: pattern) else { return nil }
            try? player.start(atTime: CHHapticTimeImmediate)
            return player
        }
    }
}

/// A card or row that gives under the finger.
struct CardButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .brightness(configuration.isPressed ? 0.05 : 0)
            .animation(Motion.press, value: configuration.isPressed)
            .pressHaptic(configuration.isPressed)
    }
}

extension ButtonStyle where Self == CardButtonStyle {
    static var card: CardButtonStyle { CardButtonStyle() }
}

extension View {
    func pressHaptic(_ pressed: Bool) -> some View {
        onChange(of: pressed) { _, down in if down { Haptics.press() } }
    }
}
