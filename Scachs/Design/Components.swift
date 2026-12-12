import CoreHaptics
import SwiftUI

// The pieces every screen is built from: a night ground lit from above, cards of smoked glass with a lit top edge,
// Liquid Glass for what floats, white capsules for the one thing to do.

/// Three speeds, used everywhere: a press, a change of state, a reward.
enum Motion {
    static let press = Animation.snappy(duration: 0.2)
    static let state = Animation.smooth(duration: 0.35)
    static let reward = Animation.spring(duration: 0.6, bounce: 0.22)
}

/// A press that has to be held: the fill crosses the capsule and the taps in your hand get harder until it gives.
struct HoldButton: View {
    let title: LocalizedStringKey
    var colour: Color = Theme.gold
    let done: () -> Void
    @State private var progress: CGFloat = 0
    @State private var task: Task<Void, Never>?
    @State private var rumble: [CHHapticPatternPlayer] = []
    private static let seconds = 1.2

    var body: some View {
        Text(task == nil ? title : "Aguanta")
            .font(Theme.text(17.5, .semibold)).foregroundStyle(Theme.tin)
            .shadow(color: .black.opacity(0.6), radius: 3)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(alignment: .leading) {
                GeometryReader { g in Rectangle().fill(colour).frame(width: g.size.width * progress) }
            }
            .background(Color.white.opacity(0.10))
            .clipShape(Capsule())
            .overlay(Capsule().strokeBorder(Theme.rule, lineWidth: 1))
            .contentShape(Capsule())
            .scaleEffect(task == nil ? 1 : 0.97)
            .animation(Motion.press, value: task == nil)
            .gesture(DragGesture(minimumDistance: 0).onChanged { _ in start() }.onEnded { _ in cancel() })
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(title))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { done() }
    }

    private func start() {
        guard task == nil else { return }
        withAnimation(.linear(duration: Self.seconds)) { progress = 1 }
        rumble = Haptics.charge(Self.seconds)
        task = Task {
            try? await Task.sleep(for: .seconds(Self.seconds))
            if !Task.isCancelled { done() }
        }
    }

    private func cancel() {
        rumble.forEach { try? $0.stop(atTime: CHHapticTimeImmediate) }
        rumble = []
        task?.cancel()
        task = nil
        withAnimation(.easeOut(duration: 0.25)) { progress = 0 }
    }
}

/// One sweep of light across a button as the screen arrives.
struct Shine: ViewModifier {
    @State private var across = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .overlay {
                GeometryReader { g in
                    LinearGradient(colors: [.clear, Color(hex: 0x9FC4FF).opacity(0.55), .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(width: g.size.width * 0.3)
                        .rotationEffect(.degrees(16))
                        .offset(x: across ? g.size.width * 1.2 : -g.size.width * 0.45)
                }
                .clipShape(Capsule())
                .allowsHitTesting(false)
                .opacity(reduceMotion ? 0 : 1)
            }
            .onAppear {
                across = false
                withAnimation(.timingCurve(0.65, 0, 0.35, 1, duration: 1.0).delay(0.9)) { across = true }
            }
    }
}

/// The ground under every screen, with the light of whatever matters on it.
struct FieldBackground: View {
    var light: Color = Color(hex: 0x55698F)
    var body: some View {
        ZStack {
            Theme.field
            RadialGradient(colors: [light.opacity(0.20), light.opacity(0)], center: .init(x: 0.5, y: 0.02), startRadius: 0, endRadius: 430)
        }
        .animation(.easeOut(duration: 0.45), value: light)
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

extension View {
    // No screen shows a scroll bar. It is set here and not only at the root because covers don't inherit it.
    func fieldBackground() -> some View { background(FieldBackground().ignoresSafeArea()).scrollIndicators(.never).missionToasts() }
    func fieldBackground(light: Color) -> some View { background(FieldBackground(light: light).ignoresSafeArea()).scrollIndicators(.never).missionToasts() }
}

/// A card of smoked glass: a faint fill and a top edge that catches the light.
struct GlassCard: ViewModifier {
    var tint: Color = .white
    var radius: CGFloat = 20
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background(shape.fill(LinearGradient(colors: [tint.opacity(0.11), tint.opacity(0.05)], startPoint: .top, endPoint: .bottom)))
            .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.26), .white.opacity(0.05)], startPoint: .top, endPoint: .bottom), lineWidth: 1)
                .allowsHitTesting(false))
    }
}

extension View {
    func glassCard(tint: Color = .white, radius: CGFloat = 20) -> some View { modifier(GlassCard(tint: tint, radius: radius)) }
}

/// A thin thread of light under a title.
struct GoldRule: View {
    var section = false
    var centered = false
    var body: some View {
        LinearGradient(colors: [Theme.gold.opacity(centered ? 0 : 0.7), Theme.gold.opacity(centered ? 0.7 : 0), Theme.gold.opacity(0)],
                       startPoint: .leading, endPoint: .trailing)
            .frame(height: 1).frame(maxWidth: section ? 210 : 290, alignment: .leading)
            .accessibilityHidden(true)
    }
}

/// A quiet label above something.
struct RubricLabel: View {
    let text: Text
    var color = Theme.muted
    var size: CGFloat = 13
    init(_ key: LocalizedStringKey, color: Color = Theme.muted, size: CGFloat = 13) { text = Text(key); self.color = color; self.size = size }
    init(verbatim: String, color: Color = Theme.muted, size: CGFloat = 13) { text = Text(verbatim: verbatim); self.color = color; self.size = size }
    init(text: Text, color: Color = Theme.muted, size: CGFloat = 13) { self.text = text; self.color = color; self.size = size }

    var body: some View {
        text.foregroundStyle(color).font(Theme.text(max(13, size), .semibold)).lineLimit(1).minimumScaleFactor(0.8)
    }
}

/// What leads somewhere.
struct Manicule: View {
    var color = Theme.muted
    var body: some View { Image(systemName: "chevron.right").font(.system(size: 14, weight: .semibold)).foregroundStyle(color).accessibilityHidden(true) }
}

/// A screen's name, large.
struct BigTitle: View {
    let text: String
    var size: CGFloat = 36
    init(_ resource: LocalizedStringResource, size: CGFloat = 36) { text = String(localized: resource); self.size = size }
    init(verbatim: String, size: CGFloat = 36) { text = verbatim; self.size = size }

    var body: some View {
        Text(verbatim: text).font(Theme.title(size)).foregroundStyle(Theme.tin).lineLimit(1).minimumScaleFactor(0.6)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A screen's bar: its buttons and its name. With a headline, the name is set large under them.
struct TopBar<Leading: View, Trailing: View>: View {
    let title: Text
    var headline: LocalizedStringResource?
    @ViewBuilder var leading: Leading
    @ViewBuilder var trailing: Trailing

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // A headline with no buttons doesn't keep an empty row above it.
            if headline == nil || Leading.self != EmptyView.self || Trailing.self != EmptyView.self {
                ZStack {
                    if headline == nil {
                        title.font(Theme.title(19)).foregroundStyle(Theme.tin).lineLimit(1).minimumScaleFactor(0.7)
                            .padding(.horizontal, 52).accessibilityAddTraits(.isHeader)
                    }
                    HStack(spacing: 0) { leading; Spacer(minLength: 0); trailing }.padding(.horizontal, 6)
                }
                .frame(height: 46).frame(maxWidth: .infinity)
            }
            if let headline { BigTitle(headline).padding(.horizontal, 20).padding(.bottom, 8).frame(maxWidth: .infinity, alignment: .leading) }
        }
        // No ground of its own: the system softens what scrolls under it, and the room's light stays.
        .zIndex(1)
    }
}

extension TopBar where Leading == EmptyView, Trailing == EmptyView {
    init(title: Text) { self.init(title: title) { EmptyView() } trailing: { EmptyView() } }
}

/// A hairline of light, where something must be parted.
struct BarRule: View {
    var body: some View { Rectangle().fill(Theme.hairline).frame(height: 1).accessibilityHidden(true) }
}

extension EnvironmentValues {
    /// This screen was pushed, so its way out goes back and not away.
    @Entry var isPushed = false
}

extension View {
    /// A screen opened from another: it slides in, goes back with a swipe and has the tab bar out of its way.
    func pushed() -> some View {
        environment(\.isPushed, true).preference(key: TabBarHidden.self, value: true).toolbar(.hidden, for: .navigationBar)
    }
    /// A screen laid over a pushed one, which closes as usual.
    func laidOver() -> some View { environment(\.isPushed, false) }
}

/// A bar's button: an icon in a 44 pt square.
struct BarButton: View {
    @Environment(\.isPushed) private var pushed
    let systemImage: String
    let label: LocalizedStringKey
    let action: () -> Void
    private var back: Bool { pushed && systemImage == "xmark" }
    var body: some View {
        Button(action: action) {
            Image(systemName: back ? "chevron.backward" : systemImage).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.tin).frame(width: 38, height: 38)
                .glassEffect(.regular.interactive(), in: Circle()).frame(width: 44, height: 44)
        }
        .buttonStyle(.card)
        .accessibilityLabel(back ? "Enrere" : label)
    }
}

extension View {
    /// Pins a TopBar above the content and hides the system bar.
    func topBar<L: View, T: View>(_ title: Text, @ViewBuilder leading: () -> L, @ViewBuilder trailing: () -> T) -> some View {
        let bar = TopBar(title: title, leading: leading, trailing: trailing)
        return safeAreaBar(edge: .top, spacing: 0) { bar }.toolbar(.hidden, for: .navigationBar)
    }
    func topBar(_ title: Text) -> some View { topBar(title, leading: { EmptyView() }, trailing: { EmptyView() }) }

    /// Like `topBar`, with the screen's name set big in textura under the buttons.
    func headlineBar<L: View, T: View>(_ headline: LocalizedStringResource, @ViewBuilder leading: () -> L, @ViewBuilder trailing: () -> T) -> some View {
        let bar = TopBar(title: Text(headline), headline: headline, leading: leading, trailing: trailing)
        return safeAreaBar(edge: .top, spacing: 0) { bar }.toolbar(.hidden, for: .navigationBar)
    }
    func headlineBar(_ headline: LocalizedStringResource) -> some View { headlineBar(headline, leading: { EmptyView() }, trailing: { EmptyView() }) }
}

/// A section's name as a rubric, with an optional count on the right.
struct SectionTitle: View {
    let text: Text
    var detail: Text?
    init(_ key: LocalizedStringKey, detail: Text? = nil, size: CGFloat = 0) { text = Text(key); self.detail = detail }
    init(verbatim: String, detail: Text? = nil, size: CGFloat = 0) { text = Text(verbatim: verbatim); self.detail = detail }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            RubricLabel(text: text).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            if let detail { detail.font(Theme.label(13)).foregroundStyle(Theme.muted) }
        }
        .frame(minHeight: 22)
    }
}

/// Small gold capitals above a board's title: where you are and what it's about.
struct Rubric: View {
    let text: Text
    init(_ key: LocalizedStringKey) { text = Text(key) }
    init(verbatim: String) { text = Text(verbatim: verbatim) }
    var body: some View {
        RubricLabel(text: text)
    }
}

/// The block above a board: rubric, a textura title that changes with the moment, and one quiet line.
struct BoardHeader<Trailing: View>: View {
    var rubric: Text?
    let title: Text
    var subtitle: Text?
    var warn = false
    @ViewBuilder var trailing: Trailing

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let rubric { RubricLabel(text: rubric) }
            HStack(alignment: .firstTextBaseline) {
                title.font(Theme.title(30)).foregroundStyle(Theme.tin).lineLimit(1).minimumScaleFactor(0.6).contentTransition(.opacity)
                Spacer(minLength: 8)
                trailing
            }
            if let subtitle {
                subtitle.font(Theme.text(16)).foregroundStyle(warn ? Theme.warn : Theme.quiet).contentTransition(.opacity)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

extension BoardHeader where Trailing == EmptyView {
    init(rubric: Text? = nil, title: Text, subtitle: Text? = nil, warn: Bool = false) {
        self.init(rubric: rubric, title: title, subtitle: subtitle, warn: warn) { EmptyView() }
    }
}

/// A screen's one primary action: a white capsule. Secondary and disabled actions are glass.
struct PlaqueButtonStyle: ButtonStyle {
    var secondary = false
    /// Sized to its label, for a tool row.
    var compact = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed && enabled
        let solid = enabled && !secondary
        return configuration.label
            .font(Theme.text(compact ? 15 : 17.5, .semibold))
            .foregroundStyle(solid ? Theme.onGold : enabled ? Theme.tin : Theme.muted)
            .lineLimit(1).minimumScaleFactor(0.75)
            .padding(.horizontal, compact ? 16 : 20)
            .frame(maxWidth: compact ? nil : .infinity, minHeight: compact ? 46 : 54)
            .background { if solid { Capsule().fill(Color(hex: 0xF4F3FF)) } else { Capsule().fill(.white.opacity(0.09)).overlay(Capsule().strokeBorder(Theme.rule, lineWidth: 1)) } }
            .contentShape(Capsule())
            .scaleEffect(pressed ? 0.96 : 1)
            .animation(Motion.press, value: pressed)
            .pressHaptic(pressed)
    }
}

extension ButtonStyle where Self == PlaqueButtonStyle {
    static var plaque: PlaqueButtonStyle { PlaqueButtonStyle() }
    static func plaque(secondary: Bool = false, compact: Bool = false) -> PlaqueButtonStyle { PlaqueButtonStyle(secondary: secondary, compact: compact) }
}

/// A tool under the board: an icon over its name, lit when it's on.
struct ToolButtonStyle: ButtonStyle {
    var on = false
    /// A round button with the icon alone; VoiceOver still reads its name.
    var iconOnly = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return configuration.label
            .labelStyle(ToolLabelStyle(on: on, iconOnly: iconOnly))
            .padding(.horizontal, iconOnly ? 0 : 4)
            .frame(minWidth: iconOnly ? 46 : 50, minHeight: iconOnly ? 46 : 50)
            .background(shape.fill(on ? Theme.gold.opacity(0.22) : .white.opacity(configuration.isPressed ? 0.16 : 0.07)))
            .overlay(shape.strokeBorder(on ? Theme.gold.opacity(0.8) : .white.opacity(0.08), lineWidth: 1))
            .opacity(enabled ? 1 : 0.38)
            .contentShape(shape)
            .pressHaptic(configuration.isPressed && enabled)
    }
}

struct ToolLabelStyle: LabelStyle {
    var on = false
    var iconOnly = false
    func makeBody(configuration: Configuration) -> some View {
        VStack(spacing: 4) {
            configuration.icon.font(.system(size: 16, weight: .semibold)).foregroundStyle(on ? Theme.gold : Theme.tin).frame(height: 18)
            if !iconOnly { configuration.title.font(Theme.label(11)).foregroundStyle(on ? Theme.tin : Theme.muted).lineLimit(1) }
        }
    }
}

extension ButtonStyle where Self == ToolButtonStyle {
    static var tool: ToolButtonStyle { ToolButtonStyle() }
    static func tool(on: Bool = false, iconOnly: Bool = false) -> ToolButtonStyle { ToolButtonStyle(on: on, iconOnly: iconOnly) }
}

/// The row of tools under a board, floating on glass, with the primary action on the right.
struct Dock<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        HStack(alignment: .center, spacing: 5) { content }
            .padding(8)
            .frame(maxWidth: .infinity)
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .padding(.horizontal, 8).padding(.bottom, 4)
    }
}

extension View {
    /// A card with its padding.
    func panel(_ fill: Color = Theme.panel, padding: CGFloat = 14) -> some View {
        self.padding(padding).glassCard(tint: fill == Theme.goodPanel ? Theme.good : .white)
    }

    /// The board in its setting: rounded, with a lit rim and a deep shadow under it.
    func boardFrame() -> some View {
        self.clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(LinearGradient(colors: [.white.opacity(0.35), .white.opacity(0.06)], startPoint: .top, endPoint: .bottom), lineWidth: 1)
                .allowsHitTesting(false).accessibilityHidden(true))
            .shadow(color: .black.opacity(0.55), radius: 18, y: 12)
            .padding(.horizontal, 8)
    }
}

/// A switch drawn in wire: a hollow bead when off, a tin bead in a gold track when on.
struct WireToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack {
                configuration.label
                Spacer(minLength: 12)
                ZStack(alignment: configuration.isOn ? .trailing : .leading) {
                    Capsule().fill(configuration.isOn ? Theme.gold.opacity(0.2) : Theme.fieldDeep)
                    Capsule().strokeBorder(configuration.isOn ? Theme.gold : Theme.tin.opacity(0.4), lineWidth: 1.25)
                    Group {
                        if configuration.isOn {
                            Circle().fill(Theme.tin).overlay(Circle().strokeBorder(Theme.copper, lineWidth: 1.5))
                        } else {
                            Circle().strokeBorder(Theme.tin.opacity(0.55), lineWidth: 1.5)
                        }
                    }
                    .frame(width: 18, height: 18).padding(.horizontal, 5)
                }
                .frame(width: 50, height: 28)
                .animation(.easeOut(duration: 0.2), value: configuration.isOn)
            }
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }
}

/// A segmented row of section names in a glass capsule; the chosen one lit white.
struct SectionPicker<Value: Hashable>: View {
    let items: [(LocalizedStringKey, Value)]
    @Binding var selection: Value

    var body: some View {
        HStack(spacing: 0) {
            ForEach(items.indices, id: \.self) { i in
                let (title, value) = items[i], on = value == selection
                Button { withAnimation(.easeOut(duration: 0.2)) { selection = value } } label: {
                    Text(title).font(Theme.text(14, .semibold)).foregroundStyle(on ? Theme.onGold : Theme.muted)
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background(Capsule().fill(on ? Color(hex: 0xF4F3FF) : .clear))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Capsule().fill(.white.opacity(0.07)))
        .frame(minHeight: 46)
        .onChange(of: selection) { Haptics.select() }
    }
}

/// How far through a lesson or a set: a thin gold rule over a hairline.
struct BeadProgress: View {
    let count: Int
    let current: Int

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.12))
                Capsule().fill(Theme.gold).frame(width: g.size.width * min(1, CGFloat(current) / CGFloat(max(count, 1))))
            }
        }
        .frame(height: 4)
        .animation(.easeOut(duration: 0.25), value: current)
        .accessibilityElement().accessibilityLabel("Progrés")
        .accessibilityValue(Text("\(min(current, count)) de \(count)"))
    }
}

/// A row's mark: its icon in colour on a tinted tile.
struct Medallion: View {
    let image: Image
    var color = Theme.gold
    var body: some View {
        image.renderingMode(.template).resizable().scaledToFit().frame(width: 20, height: 20).foregroundStyle(color)
            .frame(width: 42, height: 42)
            .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(color.opacity(0.17)))
            .accessibilityHidden(true)
    }
}

/// The way out of a full-screen page, the same everywhere.
struct CloseButton: View {
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark").font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.tin).frame(width: 44, height: 44)
        }
        .accessibilityLabel("Tanca")
    }
}
