import SwiftUI

/// A theme's crystals: bare rock, a first shard, or the whole cluster in its group's colour.
struct Crystal: View {
    let stone: Mineral
    let state: ThemeMap.State

    var body: some View {
        Image(uiImage: Self.image(stone, state)).resizable().aspectRatio(1, contentMode: .fit).accessibilityHidden(true)
    }

    private static let cache = NSCache<NSString, UIImage>()
    private static func image(_ stone: Mineral, _ state: ThemeMap.State) -> UIImage {
        let name = (state == .untried ? "cluster-rough" : "cluster-\(stone.rawValue)-\(state == .started ? "half" : "lit")") as NSString
        if let image = cache.object(forKey: name) { return image }
        guard let image = Bundle.main.url(forResource: name as String, withExtension: "webp").flatMap({ UIImage(contentsOfFile: $0.path) }) else { return UIImage() }
        cache.setObject(image, forKey: name)
        return image
    }
}

/// Every puzzle theme as a crystal to grow, full screen like the vitrine.
struct ThemesView: View {
    @Environment(\.dismiss) private var dismiss
    // The keys predate this screen; what you had mastered stays mastered.
    @AppStorage("chartHeld") private var masteredStore = ""
    @AppStorage("chartRank") private var seenLevel = 0
    @State private var selected: Pick?
    @State private var focus: Pick?
    @State private var levelUp: Int?
    @Namespace private var zoom

    private struct Pick: Identifiable { let theme: String; var id: String { theme } }

    var body: some View {
        let standings = ThemeMap.standings(Progress.shared.attempts)
        let mastered = Set(masteredStore.split(separator: ",").map(String.init)).union(standings.filter { $0.value.state == .mastered }.keys)
        let states = ThemeMap.states(standings, mastered: mastered)
        let level = ThemeMap.level(mastered: mastered.count)
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                header(mastered.count, level)
                ForEach(ThemeMap.groups.indices, id: \.self) { i in group(ThemeMap.groups[i], states) }
            }
            .padding(.horizontal, 16).padding(.bottom, 20)
        }
        .fieldBackground()
        .topBar(Text("Els temes")) { BarButton(systemImage: "xmark", label: "Tanca") { dismiss() } } trailing: { EmptyView() }
        .safeAreaBar(edge: .bottom, spacing: 0) {
            if let target = ThemeMap.target(states, standings) {
                Button { focus = Pick(theme: target) } label: { Text("Següent: \(ThemeNames.name(target)) · 3 puzzles").padding(.horizontal, 8) }
                    .buttonStyle(.plaque).padding(.horizontal, 20).padding(.vertical, 8)
            }
        }
        .sheet(item: $selected) { pick in
            ThemeSheet(theme: pick.theme, state: states[pick.theme] ?? .untried, standing: standings[pick.theme] ?? ThemeMap.Standing()) {
                selected = nil
                focus = pick
            }
            .navigationTransition(.zoom(sourceID: pick.theme, in: zoom))
        }
        .fullScreenCover(item: $focus) { PuzzleView(focus: [$0.theme]).laidOver() }
        .overlay { if let l = levelUp { LevelUp(level: l, mastered: mastered.count) { withAnimation(Motion.state) { levelUp = nil } }.transition(.opacity) } }
        .onAppear { remember(mastered, level) }
        .onChange(of: mastered.count) { remember(mastered, level) }
    }

    private func header(_ mastered: Int, _ level: Int) -> some View {
        VStack(spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(verbatim: "\(mastered)").font(Theme.title(64)).foregroundStyle(Theme.tin).contentTransition(.numericText())
                Text("de \(ThemeMap.themes.count)").font(Theme.title(22)).foregroundStyle(Theme.muted)
            }
            Text("temes dominats").font(Theme.text(15)).foregroundStyle(Theme.muted)
            if level + 1 < ThemeMap.levels.count {
                let from = ThemeMap.levels[level], to = ThemeMap.levels[level + 1]
                BeadProgress(count: to - from, current: mastered - from).padding(.horizontal, 56).padding(.top, 8)
                Text("Nivell \(level + 1). El següent, amb \(to).").font(Theme.text(13)).foregroundStyle(Theme.muted)
            } else {
                Text("Nivell \(level + 1)").font(Theme.text(13)).foregroundStyle(Theme.muted)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func group(_ group: ThemeMap.Group, _ states: [String: ThemeMap.State]) -> some View {
        let done = group.themes.filter { states[$0.0] == .mastered }.count
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(group.name).font(Theme.title(22)).foregroundStyle(Theme.tin).accessibilityAddTraits(.isHeader)
                Spacer()
                Text("\(done) de \(group.themes.count)").font(Theme.text(14)).foregroundStyle(Theme.muted)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                ForEach(group.themes, id: \.0) { theme, _ in
                    let state = states[theme] ?? .untried
                    Button { selected = Pick(theme: theme) } label: {
                        VStack(spacing: 2) {
                            Crystal(stone: group.stone, state: state)
                            Text(verbatim: ThemeNames.name(theme)).font(Theme.text(12, state == .untried ? .regular : .semibold))
                                .foregroundStyle(state == .untried ? Theme.muted : Theme.tin)
                                .multilineTextAlignment(.center).lineLimit(2, reservesSpace: true).minimumScaleFactor(0.8)
                        }
                        .padding(.horizontal, 6).padding(.bottom, 8)
                        .glassCard(tint: state == .mastered ? group.stone.light : .white, radius: 18)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.card)
                    .matchedTransitionSource(id: theme, in: zoom)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: ThemeNames.name(theme)))
                    .accessibilityValue(Text(Self.name(state)))
                    .accessibilityAddTraits(.isButton)
                }
            }
        }
    }

    static func name(_ state: ThemeMap.State) -> LocalizedStringKey {
        switch state { case .untried: "Per provar"; case .started: "Començat"; case .mastered: "Dominat" }
    }

    /// Keeps new mastery for good and celebrates each level once.
    private func remember(_ mastered: Set<String>, _ level: Int) {
        let joined = mastered.sorted().joined(separator: ",")
        if joined != masteredStore { masteredStore = joined }
        if level > seenLevel { seenLevel = level; withAnimation(Motion.state) { levelUp = level } }
    }
}

private struct ThemeSheet: View {
    let theme: String
    let state: ThemeMap.State
    let standing: ThemeMap.Standing
    let practise: () -> Void

    var body: some View {
        let group = ThemeMap.group(of: theme)
        VStack(spacing: 8) {
            Crystal(stone: group.stone, state: state).frame(height: 128)
            Text(verbatim: ThemeNames.name(theme)).font(Theme.title(24)).foregroundStyle(Theme.tin).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.7)
            Text(text).font(Theme.text(15)).foregroundStyle(Theme.quiet).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            if state != .mastered {
                BeadProgress(count: state == .untried ? 3 : 10, current: state == .untried ? standing.tried : standing.towardsMastered).padding(.horizontal, 40).padding(.top, 6)
                Text(state == .untried ? "\(standing.tried) de 3 per fer créixer el primer cristall" : "\(standing.towardsMastered) de 10 cap a dominar-lo")
                    .font(Theme.text(13)).foregroundStyle(Theme.muted)
            }
            Spacer(minLength: 8)
            Button(action: practise) { Text("Tres puzzles") }.buttonStyle(.plaque)
        }
        .padding(.horizontal, 22).padding(.top, 22).padding(.bottom, 12)
        .fieldBackground(light: group.stone.light)
        .presentationDetents([.height(440)])
        .presentationDragIndicator(.visible)
    }

    private var text: LocalizedStringKey {
        switch state {
        case .untried: "Encara no l'has provat."
        case .started: "\(standing.solved) resolts. Per dominar-lo, una mica per sobre del que toca al teu nivell."
        case .mastered: "\(standing.solved) resolts, per sobre del teu nivell. És teu."
        }
    }
}

/// Once per new level.
private struct LevelUp: View {
    let level: Int
    let mastered: Int
    let done: () -> Void
    @State private var shown = false

    var body: some View {
        VStack(spacing: 8) {
            Spacer()
            ZStack {
                if shown { Glints(color: Mineral.amethyst.light, radius: 180) }
                Crystal(stone: .amethyst, state: .mastered).frame(height: 260)
                    .scaleEffect(shown ? 1 : 0.8).blur(radius: shown ? 0 : 12).opacity(shown ? 1 : 0)
            }
            Text("Nivell \(level + 1)").font(Theme.title(44)).foregroundStyle(Theme.tin)
            Text("Domines \(mastered) temes.").font(Theme.text(17)).foregroundStyle(Theme.quiet)
            Spacer()
            Button(action: done) { Text("Continua") }.buttonStyle(.plaque).padding(.bottom, 12)
        }
        .padding(.horizontal, 28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture {}
        .fieldBackground(light: Mineral.amethyst.light)
        .onAppear { withAnimation(Motion.reward) { shown = true }; Haptics.reflex(); Sound.reflex() }
    }
}
