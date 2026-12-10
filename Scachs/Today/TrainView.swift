import SwiftUI

/// Everything you can practise, as a few large doors.
struct TrainView: View {
    @State private var cover: Cover?
    @State private var focus: Focus?
    @AppStorage("chartHeld") private var chartHeld = ""

    private enum Cover: Int, Identifiable { case puzzles, lessons, themes, blindfold, sunday, daily; var id: Int { rawValue } }
    private struct Focus: Identifiable { let themes: Set<String>; var id: String { themes.sorted().joined() } }

    var body: some View {
        let mastered = ThemeMap.states(ThemeMap.standings(Progress.shared.attempts), mastered: Set(chartHeld.split(separator: ",").map(String.init)))
            .values.filter { $0 == .mastered }.count
        let done = Progress.shared.completedLessons.count
        let weak = Recommender.next(progress: .shared, lessons: LessonLibrary.shared.metas, reviewEvidence: GameLibrary.shared.missedTacticEvidence)?.lesson
        // Fits one screen: the puzzle door takes whatever height the others leave.
        GeometryReader { screen in
            ScrollView {
                VStack(spacing: 10) {
                    puzzles
                    DailyRow { cover = .daily }
                    HStack(spacing: 10) {
                        door("Lliçons", Text("\(done) de \(LessonLibrary.shared.metas.count)"), .lessons) { GemView(subject: .figure(Mineral.amethyst.emblem)).scaleEffect(1.25) }
                        door("Els temes", Text("\(mastered) de \(ThemeMap.themes.count)"), .themes) { Crystal(stone: .emerald, state: .mastered) }
                    }
                    HStack(spacing: 10) {
                        if let weak {
                            tile("Tres puzzles", "scope") { focus = Focus(themes: Set(weak.tags.keys)) }
                                .accessibilityValue(weak.title)
                        }
                        tile("A cegues", "headphones") { cover = .blindfold }
                        tile("Diumenge", "star.fill") { cover = .sunday }
                            .accessibilityValue(SundayGames.current().title.current)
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
            }
        }
        .fullScreenCover(item: $focus) { PuzzleView(focus: $0.themes) }
        #if DEBUG
        .onAppear {
            switch ScreenshotScene.value {
            case "chart": cover = .themes
            case "puzzles": cover = .puzzles
            case "path", "openings", "lesson": cover = .lessons
            default: break
            }
        }
        #endif
    }

    /// The main door: endless puzzles at your size, with a knight standing on the crag.
    private var puzzles: some View {
        Button { cover = .puzzles } label: {
            GeometryReader { card in
                let w = card.size.width, h = card.size.height
                // The crag sits at seven tenths across, under the knight.
                let cave = w * 1.4
                ZStack(alignment: .topLeading) {
                    Image(uiImage: Cave.image(.sapphire)).resizable()
                        .frame(width: cave, height: cave * Cave.ratio)
                        .offset(y: h * 0.80 - cave * Cave.ratio * Cave.foot)
                    pieces(["wn"]).frame(width: h * 0.80, height: h * 0.80)
                        .offset(x: w * 0.70 - h * 0.40, y: h * 0.82 - h * 0.80)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Puzzles").font(Theme.title(30)).foregroundStyle(Theme.tin)
                        Text("A la teva mida").font(Theme.text(14)).foregroundStyle(Theme.quiet)
                    }
                    .shadow(color: .black, radius: 8)
                    .padding(18)
                    .frame(width: w, height: h, alignment: .bottomLeading)
                }
                .frame(width: w, height: h, alignment: .topLeading)
            }
            .frame(minHeight: 150, maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .glassCard(radius: 24)
            .contentShape(RoundedRectangle(cornerRadius: 24))
        }
        .buttonStyle(.card)
        .accessibilityElement(children: .combine)
    }

    /// Pieces of the set in use, standing together.
    private func pieces(_ codes: [String]) -> some View {
        HStack(alignment: .bottom, spacing: -28) {
            ForEach(codes, id: \.self) { code in
                Image(uiImage: PieceImage.load(PieceSet.current.image(code))).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
            }
        }
        .shadow(color: .black.opacity(0.5), radius: 10, y: 8)
        .accessibilityHidden(true)
    }

    private func door<Art: View>(_ title: LocalizedStringKey, _ detail: Text, _ target: Cover, @ViewBuilder art: () -> Art) -> some View {
        Button { cover = target } label: {
            VStack(alignment: .leading, spacing: 2) {
                art().frame(maxWidth: .infinity).frame(height: 62)
                Text(title).font(Theme.title(18)).foregroundStyle(Theme.tin).lineLimit(1).minimumScaleFactor(0.8)
                detail.font(Theme.text(13)).foregroundStyle(Theme.muted)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassCard(radius: 22)
            .contentShape(Rectangle())
        }
        .buttonStyle(.card)
        .accessibilityElement(children: .combine)
    }

    private func tile(_ title: LocalizedStringKey, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: icon).font(.system(size: 20, weight: .semibold)).foregroundStyle(Theme.gold).frame(height: 24)
                Text(title).font(Theme.text(13, .semibold)).foregroundStyle(Theme.tin).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14).padding(.horizontal, 4)
            .glassCard(radius: 20)
            .contentShape(Rectangle())
        }
        .buttonStyle(.card)
        .accessibilityElement(children: .combine)
    }
}
