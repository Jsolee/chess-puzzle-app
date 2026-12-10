import SwiftUI

/// Everything you can practise, as a few large doors.
struct TrainView: View {
    @State private var cover: Cover?
    @State private var focus: Focus?
    @AppStorage("chartHeld") private var chartHeld = ""

    private enum Cover: Int, Identifiable {
        case puzzles, lessons, themes, blindfold, sunday, daily, guardians, rush, coordinates, drill, friends
        var id: Int { rawValue }
    }
    private struct Focus: Identifiable { let themes: Set<String>; var id: String { themes.sorted().joined() } }

    var body: some View {
        let mastered = ThemeMap.states(ThemeMap.standings(Progress.shared.attempts), mastered: Set(chartHeld.split(separator: ",").map(String.init)))
            .values.filter { $0 == .mastered }.count
        let done = Progress.shared.completedLessons.count
        let weak = Recommender.next(progress: .shared, lessons: LessonLibrary.shared.metas, reviewEvidence: GameLibrary.shared.missedTacticEvidence)?.lesson
        // Fits one screen: the guardian's cave takes whatever height the others leave.
        GeometryReader { screen in
            ScrollView {
                VStack(spacing: 10) {
                    guardians
                    HStack(spacing: 10) {
                        door("Puzzles", Text("A la teva mida"), .puzzles) {
                            Image(uiImage: PieceImage.load(PieceSet.current.image("wn"))).resizable().aspectRatio(contentMode: .fit)
                        }
                        door("Contrarellotge", rushRecord, .rush) { GemView(subject: .rough(.topaz)) }
                    }
                    DailyRow { cover = .daily }
                    Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                        GridRow {
                            tile("Lliçons", "book.fill", Text("\(done) de \(LessonLibrary.shared.metas.count)")) { cover = .lessons }
                            tile("Els temes", "diamond.fill", Text("\(mastered) de \(ThemeMap.themes.count)")) { cover = .themes }
                            tile("Obertures", "arrow.triangle.branch", nil) { cover = .drill }
                            tile("Coordenades", "square.grid.3x3.fill", nil) { cover = .coordinates }
                        }
                        GridRow {
                            tile("Tres puzzles", "scope", nil) { if let weak { focus = Focus(themes: Set(weak.tags.keys)) } else { cover = .puzzles } }
                                .accessibilityValue(weak?.title ?? "")
                            tile("A cegues", "headphones", nil) { cover = .blindfold }
                            tile("Diumenge", "star.fill", nil) { cover = .sunday }
                                .accessibilityValue(SundayGames.current().title.current)
                            tile("Dos jugadors", "person.2.fill", nil) { cover = .friends }
                        }
                    }
                }
                .padding(.horizontal, 14).padding(.vertical, 8)
                .frame(minHeight: screen.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .fieldBackground()
        .headlineBar("Entrena")
        .fullScreenCover(item: $cover) { cover in
            switch cover {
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
            }
        }
        .fullScreenCover(item: $focus) { PuzzleView(focus: $0.themes) }
        #if DEBUG
        .onAppear {
            switch ScreenshotScene.value {
            case "chart": cover = .themes
            case "puzzles": cover = .puzzles
            case "path", "openings", "lesson": cover = .lessons
            case "guardian", "duel": cover = .guardians
            case "rush", "rushdoors": cover = .rush
            case "coordinates": cover = .coordinates
            case "drill": cover = .drill
            default: break
            }
        }
        #endif
    }

    private var rushRecord: Text {
        let best = RushModel.Mode.allCases.map { Progress.shared.rushBest($0.rawValue) }.max() ?? 0
        return best > 0 ? Text("Rècord \(best)") : Text("Tres errors")
    }

    /// The main door: whoever is next, standing in their cave.
    private var guardians: some View {
        let kept = GuardianGame.unfinished.flatMap { Guardian.with($0.guardian) }
        let next = kept ?? Progress.shared.nextGuardian
        return Button { cover = .guardians } label: {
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
            .frame(minHeight: 170, maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .glassCard(radius: 24)
            .contentShape(RoundedRectangle(cornerRadius: 24))
        }
        .buttonStyle(.card)
        .accessibilityElement(children: .combine)
    }

    private func door<Art: View>(_ title: LocalizedStringKey, _ detail: Text, _ target: Cover, @ViewBuilder art: () -> Art) -> some View {
        Button { cover = target } label: {
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(Theme.title(17)).foregroundStyle(Theme.tin).lineLimit(1).minimumScaleFactor(0.65)
                    detail.font(Theme.text(12)).foregroundStyle(Theme.muted).lineLimit(1)
                }
                Spacer(minLength: 0)
                art().frame(width: 44, height: 62).accessibilityHidden(true)
            }
            .padding(.horizontal, 12).frame(height: 86)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassCard(radius: 22)
            .contentShape(Rectangle())
        }
        .buttonStyle(.card)
        .accessibilityElement(children: .combine)
    }

    private func tile(_ title: LocalizedStringKey, _ icon: String, _ detail: Text?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 19, weight: .semibold)).foregroundStyle(Theme.gold).frame(height: 22)
                Text(title).font(Theme.text(12, .semibold)).foregroundStyle(Theme.tin).lineLimit(1).minimumScaleFactor(0.7)
                (detail ?? Text(verbatim: " ")).font(Theme.text(11)).foregroundStyle(Theme.muted).lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 9).padding(.horizontal, 3)
            .glassCard(radius: 18)
            .contentShape(Rectangle())
        }
        .buttonStyle(.card)
        .accessibilityElement(children: .combine)
    }
}
