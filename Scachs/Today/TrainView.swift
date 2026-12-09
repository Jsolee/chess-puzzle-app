import SwiftUI

/// Everything you can practise, as a few large doors.
struct TrainView: View {
    @State private var cover: Cover?
    @State private var focus: Focus?
    @AppStorage("chartHeld") private var chartHeld = ""

    private enum Cover: Int, Identifiable { case puzzles, lessons, themes, openings, blindfold, sunday, daily; var id: Int { rawValue } }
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
                    HStack(spacing: 10) {
                        door("Lliçons", Text("\(done) de \(LessonLibrary.shared.metas.count)"), .lessons) { GemView(gem: .amethyst).scaleEffect(1.25) }
                        door("Els temes", Text("\(mastered) de \(ThemeMap.themes.count)"), .themes) { Crystal(stone: .emerald, state: .mastered) }
                    }
                    HStack(spacing: 10) {
                        door("Obertures", Text("Les teves"), .openings) { pieces(["bn", "wp"]) }
                        door("A cegues", Text("Amb auriculars"), .blindfold) {
                            Image(systemName: "headphones").font(.system(size: 40, weight: .semibold)).foregroundStyle(Theme.tin)
                        }
                    }
                    DailyRow { cover = .daily }
                    HStack(spacing: 10) {
                        if let weak {
                            line("Tres puzzles", weak.title, icon: "scope") { focus = Focus(themes: Set(weak.tags.keys)) }
                        }
                        line("Diumenge", SundayGames.current().title.current, icon: "star.fill") { cover = .sunday }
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
            case .openings: OpeningsRecordView()
            case .blindfold: BlindfoldView()
            case .sunday: SundayGameView()
            case .daily: DailyPuzzleView()
            }
        }
        .fullScreenCover(item: $focus) { PuzzleView(focus: $0.themes) }
        #if DEBUG
        .onAppear {
            switch ScreenshotScene.value {
            case "atlas": cover = .openings
            case "chart": cover = .themes
            case "puzzles": cover = .puzzles
            case "path", "openings", "exercises", "lesson": cover = .lessons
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
        .buttonStyle(.plain)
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
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    private func line(_ title: LocalizedStringKey, _ detail: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.system(size: 18, weight: .semibold)).foregroundStyle(Theme.gold).frame(width: 24)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(Theme.text(15, .semibold)).foregroundStyle(Theme.tin).lineLimit(1).minimumScaleFactor(0.8)
                    Text(verbatim: detail).font(Theme.text(12)).foregroundStyle(Theme.muted).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .frame(minHeight: 34)
            .panel(padding: 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
