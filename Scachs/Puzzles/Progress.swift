import Foundation
import Observation

enum AttemptContext: String, Codable { case blind, themed, lesson, retry }

struct Attempt: Codable {
    var puzzleID: String
    var index: Int
    var date: Date
    var solved: Bool
    var hinted: Bool
    var context: AttemptContext
    var puzzleRating: Int
    var ratingBefore: Double
    var themes: [String]
}

@Observable final class Progress {
    static let shared = Progress(url: defaultURL)

    private struct Stored: Codable {
        var glicko = Glicko2.Rating.start
        var lastRated = Date()
        var attempts: [Attempt] = []
        var completedLessons: Set<String> = []
        var dismissedLessons: [String: Date] = [:]
        /// Optional because files saved before the daily puzzle don't have the key, and a missing key would fail the whole file.
        var dailyDays: Set<Int>?
        var mistakes: [MistakeCard]?
        /// Games whose review has been read for mistakes, so deleting a card doesn't bring it back.
        var harvestedGames: Set<String>?
        var mistakeDay: Int?
        var mistakeCount: Int?
        /// Days on which you went through one of your games.
        var analysisDays: Set<Int>?
        /// Days on which you did anything at all. Kept so counting them doesn't walk the whole attempt log.
        var trained: Set<Int>?
        /// Figures owned, as codes, in the order they arrived.
        var figures: [String]?
        var stonesCut: Int?
        /// Days on which a game you went through had a great move of yours, and days you played the Sunday game.
        var findDays: Set<Int>?
        var sundays: Set<Int>?
    }

    private var stored: Stored
    @ObservationIgnored private let url: URL
    // Both rebuilt from the attempt log on load, and keyed by id so they survive a recut of puzzles.bin.
    @ObservationIgnored private var playedIDs: Set<String> = []
    @ObservationIgnored private var retries: [String: Retry] = [:]

    private struct Retry { var box: Int; var due: Date }
    private static let ladderDays = [1, 3, 7, 21, 60]

    static var defaultURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("progress.json")
    }

    init(url: URL) {
        self.url = url
        stored = Self.load(url)
        for a in stored.attempts { absorb(a) }
        if stored.trained == nil {
            stored.trained = Set(stored.attempts.map { PuzzleStore.dayNumber($0.date) })
                .union(stored.dailyDays ?? []).union(stored.analysisDays ?? [])
        }
        seedCollection()
    }

    private static func load(_ url: URL) -> Stored {
        guard FileManager.default.fileExists(atPath: url.path) else { return Stored() }
        if let data = try? Data(contentsOf: url), let s = try? JSONDecoder().decode(Stored.self, from: data) { return s }
        // Unreadable: keep the bytes for later, since the next save would overwrite them.
        let aside = url.deletingPathExtension().appendingPathExtension("corrupt-\(Int(Date().timeIntervalSince1970)).json")
        try? FileManager.default.moveItem(at: url, to: aside)
        return Stored()
    }

    // MARK: Rating

    var rating: Double { stored.glicko.rating }
    var deviation: Double { deviation(at: Date()) }
    var isProvisional: Bool { deviation >= Glicko2.provisionalDeviation }
    var attempts: [Attempt] { stored.attempts }

    private func deviation(at date: Date) -> Double {
        Glicko2.liveDeviation(stored.glicko, days: date.timeIntervalSince(stored.lastRated) / 86400)
    }

    func setInitialRating(_ r: Double) {
        stored.glicko = Glicko2.Rating(rating: r, deviation: 350, volatility: Glicko2.Rating.start.volatility)
        stored.lastRated = Date()
        save()
    }

    /// Logs the attempt and returns the rating change. Hints, retries and replays leave the rating alone.
    @discardableResult
    func record(_ p: Puzzle, solved: Bool, hinted: Bool, context: AttemptContext, at date: Date = Date()) -> Double {
        let before = rating
        if !hinted && context != .retry && !playedIDs.contains(p.id) {
            // When the theme was known, its class of hint is taken from the puzzle's most telling tag.
            let theme = context == .blind ? nil : ThemeNames.primaryTag(of: p.themes)
            var live = stored.glicko
            live.deviation = deviation(at: date)
            stored.glicko = Glicko2.update(live, puzzle: p.rating, solved: solved, weight: Glicko2.weight(theme: theme, solved: solved))
            stored.lastRated = date
        }
        let attempt = Attempt(puzzleID: p.id, index: p.index, date: date, solved: solved, hinted: hinted, context: context,
                              puzzleRating: p.rating, ratingBefore: before, themes: p.themes)
        stored.attempts.append(attempt)
        absorb(attempt)
        train(on: date)
        save()
        if context == .blind && !hinted { holdMastery(of: p.themes) }
        return rating - before
    }

    /// A theme mastered stays mastered, whether or not its screen has been opened since; its points never go back.
    private func holdMastery(of themes: [String]) {
        let standings = ThemeMap.standings(attempts)
        let new = themes.filter { standings[$0]?.state == .mastered }
        let held = Set((UserDefaults.standard.string(forKey: "chartHeld") ?? "").split(separator: ",").map(String.init))
        guard !held.isSuperset(of: new) else { return }
        UserDefaults.standard.set(held.union(new).sorted().joined(separator: ","), forKey: "chartHeld")
    }

    // MARK: Daily puzzle

    var dailyDays: Set<Int> { stored.dailyDays ?? [] }

    func recordDaily(on date: Date = Date()) {
        stored.dailyDays = dailyDays.union([PuzzleStore.dayNumber(date)])
        train(on: date)
        save()
    }

    // MARK: Analysis and what it earns

    var analysisDays: Set<Int> { stored.analysisDays ?? [] }

    func analysisStreak(on date: Date = Date()) -> DailyStreak { DailyStreak(days: analysisDays, today: PuzzleStore.dayNumber(date)) }

    /// Marks today as a day of analysis and returns the board it has just unlocked, if any.
    @discardableResult
    func recordAnalysis(on date: Date = Date()) -> PieceSet? {
        let day = PuzzleStore.dayNumber(date)
        guard !analysisDays.contains(day) else { return nil }
        let before = analysisStreak(on: date).best
        stored.analysisDays = analysisDays.union([day])
        train(on: date)
        save()
        let after = analysisStreak(on: date).best
        return PieceSet.allCases.first { !$0.isUnlocked(bestStreak: before) && $0.isUnlocked(bestStreak: after) }
    }

    /// Whether you have already done a set on `theme` today.
    func drilled(_ theme: String, on date: Date = Date()) -> Bool {
        let today = PuzzleStore.dayNumber(date)
        return attempts.suffix(40).filter { $0.context == .themed && $0.themes.contains(theme) && PuzzleStore.dayNumber($0.date) == today }.count >= 3
    }

    // MARK: The collection

    /// Everything that fills a stone. A day trained is one; going through your own game, finding something great
    /// in it, mastering a theme and the Sunday game add to it.
    var points: Int {
        let held = Set((UserDefaults.standard.string(forKey: "chartHeld") ?? "").split(separator: ",").map(String.init))
        let mastered = ThemeMap.states(ThemeMap.standings(attempts), mastered: held).values.filter { $0 == .mastered }.count
        return trainedDays + analysisDays.count + (stored.findDays?.count ?? 0) + (stored.sundays?.count ?? 0) + 2 * mastered
    }

    var figures: [Figure] { (stored.figures ?? []).compactMap(Figure.init(code:)) }
    var stonesCut: Int { stored.stonesCut ?? 0 }
    /// Full stones waiting to be cut; none once there is nothing left to find in them.
    var stonesReady: Int { figures.count < 72 ? max(0, Cutting.stones(at: points) - stonesCut) : 0 }
    /// Points into the stone now filling, and how many it takes.
    var stoneProgress: (got: Int, of: Int) {
        let from = Cutting.points(for: stonesCut), of = Cutting.points(for: stonesCut + 1) - from
        return (min(of, max(0, points - from)), of)
    }

    func inside(_ mineral: Mineral) -> Figure? { Cutting.inside(mineral, owned: figures, seed: (stored.trained?.min() ?? 0) &+ stonesCut) }

    /// Cuts a full stone of `mineral` and keeps what comes out.
    @discardableResult
    func cut(_ mineral: Mineral) -> Figure? {
        guard stonesReady > 0, let figure = inside(mineral) else { return nil }
        stored.figures = (stored.figures ?? []) + [figure.code]
        stored.stonesCut = stonesCut + 1
        save()
        return figure
    }

    /// Once, on the first run with the collection: what you had earned becomes figures, and one stone is waiting.
    private func seedCollection() {
        guard stored.figures == nil else { return }
        stored.figures = Cutting.legacy(trained: trainedDays).map(\.code)
        stored.stonesCut = max(0, Cutting.stones(at: points) - 1)
        save()
    }

    func recordFind(on date: Date = Date()) {
        let day = PuzzleStore.dayNumber(date)
        guard stored.findDays?.contains(day) != true else { return }
        stored.findDays = (stored.findDays ?? []).union([day])
        save()
    }
    func recordSunday(on date: Date = Date()) {
        stored.sundays = (stored.sundays ?? []).union([PuzzleStore.dayNumber(date)])
        train(on: date)
        save()
    }

    /// Days on which you trained in any way.
    var trainedDays: Int { stored.trained?.count ?? 0 }
    var trainedToday: Bool { stored.trained?.contains(PuzzleStore.dayNumber(Date())) ?? false }

    /// For training that logs nothing else, like the move of the first run.
    func trainToday() { train(on: Date()); save() }

    private func train(on date: Date) { stored.trained = (stored.trained ?? []).union([PuzzleStore.dayNumber(date)]) }

    // MARK: Your own mistakes

    var mistakes: [MistakeCard] { stored.mistakes ?? [] }

    func harvest(_ review: GameReview, game: ImportedGame, now: Date = Date()) {
        guard game.mySide != nil, !(stored.harvestedGames ?? []).contains(game.id) else { return }
        stored.harvestedGames = (stored.harvestedGames ?? []).union([game.id])
        stored.mistakes = mistakes + MistakeCard.cards(from: review, game: game, now: now)
        save()
    }

    /// Due first, newest game first among equals, and only a few a day: this is meant to be a pleasure.
    func nextMistake(at date: Date = Date()) -> MistakeCard? {
        guard answeredToday(at: date) < MistakeCard.perDay else { return nil }
        return mistakes.filter { $0.due <= date }.min { ($0.due, $1.gameDate) < ($1.due, $0.gameDate) }
    }

    func answeredToday(at date: Date = Date()) -> Int {
        stored.mistakeDay == PuzzleStore.dayNumber(date) ? stored.mistakeCount ?? 0 : 0
    }

    /// Same ladder as puzzle retries. Found first time climbs; missed goes back to tomorrow; off the top it is learnt.
    func answerMistake(_ card: MistakeCard, solved: Bool, at date: Date = Date()) {
        stored.mistakeCount = answeredToday(at: date) + 1
        stored.mistakeDay = PuzzleStore.dayNumber(date)
        train(on: date)
        var all = mistakes
        if let i = all.firstIndex(where: { $0.id == card.id }) {
            let box = solved ? all[i].box + 1 : 0
            if box < Self.ladderDays.count {
                all[i].box = box
                all[i].due = Self.days(Self.ladderDays[solved ? box : 0], after: date)
            } else {
                all.remove(at: i)
            }
        }
        stored.mistakes = all
        save()
    }

    // MARK: Lessons

    var completedLessons: Set<String> {
        get { stored.completedLessons }
        set { stored.completedLessons = newValue; save() }
    }

    var dismissedLessons: [String: Date] {
        get { stored.dismissedLessons }
        set { stored.dismissedLessons = newValue; save() }
    }

    // MARK: Played and retries

    func played(_ index: Int) -> Bool { playedIDs.contains(PuzzleStore.shared.id(at: index)) }

    /// Ids of due retries, oldest first, at most `limit`. There is deliberately no way to ask how many are waiting.
    func dueRetries(limit: Int, at date: Date = Date()) -> [String] {
        let due = retries.filter { $0.value.due <= date }.sorted { ($0.value.due, $0.key) < ($1.value.due, $1.key) }
        return due.prefix(limit).map(\.key)
    }

    private func absorb(_ a: Attempt) {
        playedIDs.insert(a.puzzleID)
        if !a.solved || a.hinted {
            retries[a.puzzleID] = Retry(box: 0, due: Self.days(Self.ladderDays[0], after: a.date))
        } else if var r = retries[a.puzzleID] {
            r.box += 1
            if r.box < Self.ladderDays.count {
                r.due = Self.days(Self.ladderDays[r.box], after: a.date)
                retries[a.puzzleID] = r
            } else {
                retries[a.puzzleID] = nil
            }
        }
    }

    /// Counted in calendar days, so "tomorrow" holds whatever the hour you come back.
    private static func days(_ n: Int, after date: Date) -> Date {
        let calendar = Calendar.current
        return calendar.date(byAdding: .day, value: n, to: calendar.startOfDay(for: date)) ?? date.addingTimeInterval(Double(n) * 86400)
    }

    // MARK: Persistence

    func save() {
        do {
            try JSONEncoder().encode(stored).write(to: url, options: .atomic)
        } catch {
            print("Progress not saved: \(error)")
        }
    }
}
