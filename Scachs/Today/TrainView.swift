import SwiftUI

/// Everything you can practise: each door shows its own object, cut like the pieces.
struct TrainView: View {
    @State private var open: Door?
    @AppStorage("chartHeld") private var chartHeld = ""

    private enum Door: Hashable {
        case puzzles, lessons, themes, blindfold, sunday, daily, guardians, rush, coordinates, drill, friends
        case focus(Set<String>)
    }

    var body: some View {
        let mastered = ThemeMap.states(ThemeMap.standings(Progress.shared.attempts), mastered: Set(chartHeld.split(separator: ",").map(String.init)))
            .values.filter { $0 == .mastered }.count
        let done = Progress.shared.completedLessons.count, lessons = LessonLibrary.shared.metas.count
        let weak = Recommender.next(progress: .shared, lessons: LessonLibrary.shared.metas, reviewEvidence: GameLibrary.shared.missedTacticEvidence)?.lesson
        let coordinates = Progress.shared.coordinatesBest
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                guardians
                HStack(spacing: 12) {
                    tall("Puzzles", Text("A la teva mida"), "icon-puzzle", .amethyst, .puzzles)
                    tall("Contrarellotge", rushRecord, "icon-hourglass", .ruby, .rush)
                }
                DailyRow { open = .daily }

                SectionTitle("Aprèn").padding(.top, 10)
                door(.lessons, .lapis, glow: .trailing) {
                    HStack(spacing: 14) {
                        VStack(alignment: .leading, spacing: 8) {
                            label("Lliçons", Text("\(done) de \(lessons)"), size: 22)
                            BeadProgress(count: lessons, current: done).accessibilityHidden(true)
                        }
                        art("icon-book", .lapis, 92)
                    }
                    .padding(.leading, 18).padding(.trailing, 10).padding(.vertical, 12)
                }
                HStack(spacing: 10) {
                    small("Obertures", .emerald, .drill) { art("icon-openings", .emerald, 66) }
                    small("Els temes", .amethyst, .themes) { Crystal(stone: .amethyst, state: .mastered).frame(width: 74, height: 66) }
                        .accessibilityValue(Text("\(mastered) de \(ThemeMap.themes.count)"))
                    small("Tres puzzles", .rose, weak.map { .focus(Set($0.tags.keys)) } ?? .puzzles) { art("icon-target", .rose, 66) }
                        .accessibilityValue(weak?.title ?? "")
                }

                SectionTitle("D'una altra manera").padding(.top, 10)
                Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                    GridRow {
                        side("A cegues", Text("Amb auriculars"), "icon-headphones", .sapphire, .blindfold)
                        side("Coordenades", coordinates > 0 ? Text("Rècord \(coordinates)") : Text("Trenta segons"), "icon-board", .aquamarine, .coordinates)
                    }
                    GridRow {
                        side("Dos jugadors", Text("Un sol mòbil"), "icon-players", .ruby, .friends)
                        side("Diumenge", Text("Partida clàssica"), "icon-trophy", .topaz, .sunday)
                    }
                }
            }
            .padding(.horizontal, 14).padding(.top, 8).padding(.bottom, 16)
        }
        .fieldBackground()
        .headlineBar("Entrena")
        .navigationDestination(item: $open) { destination($0).pushed() }
        #if DEBUG
        .onAppear {
            switch ScreenshotScene.value {
            case "chart": open = .themes
            case "puzzles": open = .puzzles
            case "path", "openings", "lesson": open = .lessons
            case "guardian", "duel": open = .guardians
            case "rush", "rushdoors": open = .rush
            case "coordinates": open = .coordinates
            case "drill": open = .drill
            default: break
            }
        }
        #endif
    }

    @ViewBuilder private func destination(_ door: Door) -> some View {
        switch door {
        case .puzzles: PuzzleView(closable: true)
        case .lessons: LessonsView(closable: true)
        case .themes: ThemesView()
        case .blindfold: BlindfoldView()
        case .sunday: SundayGameView()
        case .daily: DailyPuzzleView()
        case .guardians: GuardiansView()
        case .rush: RushView()
        case .coordinates: CoordinatesView()
        case .drill: OpeningDrillView()
        case .friends: FriendsView()
        case .focus(let themes): PuzzleView(focus: themes)
        }
    }

    private var rushRecord: Text {
        let best = RushModel.Mode.allCases.map { Progress.shared.rushBest($0.rawValue) }.max() ?? 0
        return best > 0 ? Text("Rècord \(best)") : Text("Tres errors")
    }

    /// The main door: whoever is next, standing in their cave.
    private var guardians: some View {
        let kept = GuardianGame.unfinished.flatMap { Guardian.with($0.guardian) }
        let next = kept ?? Progress.shared.nextGuardian
        return Button { open = .guardians } label: {
            GeometryReader { card in
                let w = card.size.width, h = card.size.height
                // The crag sits at seven tenths across, under the figure.
                let cave = w * 1.4
                ZStack(alignment: .topLeading) {
                    Image(uiImage: Cave.image(next.mineral)).resizable()
                        .frame(width: cave, height: cave * Cave.ratio)
                        .offset(y: h * 0.80 - cave * Cave.ratio * Cave.foot)
                    GemView(subject: .figure(next.figure), moving: true).frame(width: h * 0.92, height: h * 0.92)
                        .offset(x: w * 0.70 - h * 0.46, y: h * 0.84 - h * 0.87)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Els guardians").font(Theme.title(28)).foregroundStyle(Theme.tin)
                        (kept != nil ? Text("Tens una partida a mitges") : Text("\(Progress.shared.guardians.count) de 12 vençuts")).font(Theme.text(14)).foregroundStyle(Theme.quiet)
                    }
                    .shadow(color: .black, radius: 8)
                    .padding(18)
                    .frame(width: w, height: h, alignment: .bottomLeading)
                }
                .frame(width: w, height: h, alignment: .topLeading)
            }
            .frame(height: 208)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .glassCard(radius: 24)
            .contentShape(RoundedRectangle(cornerRadius: 24))
        }
        .buttonStyle(.card)
        .accessibilityElement(children: .combine)
    }

    /// Smoked glass lit from where the object sits, in its mineral's colour.
    private func door<C: View>(_ target: Door, _ mineral: Mineral, glow: UnitPoint, @ViewBuilder content: () -> C) -> some View {
        Button { open = target } label: {
            content()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(RadialGradient(colors: [mineral.light.opacity(0.36), mineral.light.opacity(0.05), .clear], center: glow, startRadius: 2, endRadius: 150))
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                .glassCard(tint: mineral.light, radius: 24)
                .contentShape(RoundedRectangle(cornerRadius: 24))
        }
        .buttonStyle(.card)
        .accessibilityElement(children: .combine)
    }

    private func art(_ name: String, _ mineral: Mineral, _ size: CGFloat) -> some View {
        Image(uiImage: PieceImage.load(name)).resizable().scaledToFit().frame(width: size, height: size)
            .shadow(color: mineral.light.opacity(0.55), radius: 16, y: 6)
            .accessibilityHidden(true)
    }

    private func label(_ title: LocalizedStringKey, _ detail: Text?, size: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(Theme.title(size)).foregroundStyle(Theme.tin).lineLimit(1).minimumScaleFactor(0.65)
            detail?.font(Theme.text(12)).foregroundStyle(Theme.quiet).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func tall(_ title: LocalizedStringKey, _ detail: Text, _ image: String, _ mineral: Mineral, _ target: Door) -> some View {
        door(target, mineral, glow: .top) {
            VStack(spacing: 6) {
                art(image, mineral, 108).frame(maxWidth: .infinity)
                label(title, detail, size: 19)
            }
            .padding(14)
        }
    }

    private func small<Art: View>(_ title: LocalizedStringKey, _ mineral: Mineral, _ target: Door, @ViewBuilder art: () -> Art) -> some View {
        door(target, mineral, glow: .top) {
            VStack(spacing: 8) {
                art()
                Text(title).font(Theme.text(13, .semibold)).foregroundStyle(Theme.tin).lineLimit(1).minimumScaleFactor(0.7)
            }
            .padding(.vertical, 14).padding(.horizontal, 6)
        }
    }

    private func side(_ title: LocalizedStringKey, _ detail: Text, _ image: String, _ mineral: Mineral, _ target: Door) -> some View {
        door(target, mineral, glow: .leading) {
            HStack(spacing: 8) {
                art(image, mineral, 52)
                label(title, detail, size: 15)
            }
            .padding(.leading, 10).padding(.trailing, 8).padding(.vertical, 14)
        }
    }
}
