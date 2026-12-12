import Foundation
import Observation

enum AttemptContext: String, Codable { case blind, themed, lesson, retry, rush }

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
        /// Best win against each guardian, in gems (1 to 3).
        var guardians: [String: Int]?
        /// Best run of each timed mode.
        var rushBest: [String: Int]?
        var coordinatesBest: Int?
        /// Opening lines practised: how far up the ladder each is, and the day it is due again.
        var openingBoxes: [String: Int]?
        var openingDue: [String: Int]?
        /// Figures won outright and waiting to be cut out of their stone.
        var gifts: [String]?
        /// Puzzles solved against the clock, which the attempt log doesn't hold.
        var rushSolved: Int?
        /// Friends who came with your code, and whether you came with someone's.
        var friends: Int?
        var invited: Bool?
        /// Those counted under a code since deleted.
        var friendsBefore: Int?
        /// What this week's missions count that nothing else records, as "week.kind".
        var weekly: [String: Int]?
        /// Missions already paid, as "week.kind", and "week.all".
        var awarded: Set<String>?
        /// Finds so far: each takes the next number, and there is no last one.
        var finds: Int?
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
        if collect() { save() }
        quiet = false
    }

    // MARK: Mission notices

    /// What has just been won, for a line over the screen. Not kept: it only matters while it is happening.
    struct Announcement: Identifiable, Equatable {
        let id = UUID()
        /// Nil for the three of the week.
        let mission: Mission.Kind?
        let reward: Figure
    }
    private(set) var announcements: [Announcement] = []
    /// Catching up at launch says nothing: the notice is for what happens in front of you.
    @ObservationIgnored private var quiet = true

    func dismiss(_ id: UUID) { announcements.removeAll { $0.id == id } }
    #if DEBUG
    func debugAnnounce() { announcements.append(Announcement(mission: .guardians, reward: Figure(piece: .rook, wonder: Wonder.month()))) }
    #endif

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
        if !hinted && context != .retry && context != .rush && !playedIDs.contains(p.id) {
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
        // Before saving: the points it adds may be what fills the stone.
        if context == .blind && !hinted { holdMastery(of: p.themes) }
        save(on: date)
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
        save(on: date)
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
        save(on: date)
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
            + 2 * guardians.count
    }

    // MARK: Guardians and runs

    /// Best win against each guardian, in gems.
    var guardians: [String: Int] { stored.guardians ?? [:] }
    /// The softest stone not yet beaten, or the last if all are.
    var nextGuardian: Guardian { Guardian.all.first { guardians[$0.id] == nil } ?? Guardian.all[Guardian.all.count - 1] }

    /// A finished game trains the day; a first win over a guardian is worth two points. Returns whether it was the first.
    @discardableResult
    func recordGame(against id: String?, won: Bool, stars: Int, on date: Date = Date()) -> Bool {
        var first = false
        if let id, won {
            tally("guardians", 1, on: date)
            first = guardians[id] == nil
            stored.guardians = guardians.merging([id: stars]) { max($0, $1) }
        }
        train(on: date)
        save(on: date)
        return first
    }

    func rushBest(_ mode: String) -> Int { stored.rushBest?[mode] ?? 0 }
    /// Returns whether it beat the record.
    @discardableResult
    func recordRush(_ mode: String, score: Int, on date: Date = Date()) -> Bool {
        let record = score > rushBest(mode)
        stored.rushSolved = (stored.rushSolved ?? 0) + score
        tally("rush", score, best: true, on: date)
        tally("puzzles", score, on: date)
        if record { stored.rushBest = (stored.rushBest ?? [:]).merging([mode: score]) { $1 } }
        train(on: date)
        save(on: date)
        return record
    }

    /// The line to practise now: one that is due, else one never done, else the one due soonest.
    func openingToDrill(_ ids: [String], on date: Date = Date()) -> String? {
        let today = PuzzleStore.dayNumber(date), due = stored.openingDue ?? [:]
        if let overdue = ids.filter({ due[$0].map { $0 <= today } ?? false }).min(by: { due[$0]! < due[$1]! }) { return overdue }
        return ids.first { due[$0] == nil } ?? ids.min { due[$0]! < due[$1]! }
    }
    var openingsDrilled: Int { stored.openingDue?.count ?? 0 }

    /// Clean climbs the same ladder as the puzzles you miss; a slip brings it back tomorrow.
    func recordDrill(_ id: String, clean: Bool, on date: Date = Date()) {
        tally("openings", 1, on: date)
        // Repeating a line before it is due is practice: it doesn't push it further away.
        if clean, let due = stored.openingDue?[id], due > PuzzleStore.dayNumber(date) { train(on: date); save(on: date); return }
        let box = clean ? min((stored.openingBoxes?[id] ?? -1) + 1, Self.ladderDays.count - 1) : 0
        stored.openingBoxes = (stored.openingBoxes ?? [:]).merging([id: box]) { $1 }
        stored.openingDue = (stored.openingDue ?? [:]).merging([id: PuzzleStore.dayNumber(date) + Self.ladderDays[box]]) { $1 }
        train(on: date)
        save(on: date)
    }

    var coordinatesBest: Int { stored.coordinatesBest ?? 0 }
    @discardableResult
    func recordCoordinates(_ score: Int, on date: Date = Date()) -> Bool {
        let record = score > coordinatesBest
        tally("coordinates", score, best: true, on: date)
        if record { stored.coordinatesBest = score }
        train(on: date)
        save(on: date)
        return record
    }

    private var kept: [Figure] { (stored.figures ?? []).compactMap(Figure.init(code:)) }
    /// Of the seventy-two of the twelve minerals.
    var figures: [Figure] { kept.filter { $0.wonder == nil } }
    /// The month's gems and the finds, which have no end.
    var wonders: [Figure] { kept.filter { $0.wonder != nil } }
    var gifts: [Figure] { (stored.gifts ?? []).compactMap(Figure.init(code:)) }
    /// Yours already, cut or not: what a stone must not hold again.
    var held: [Figure] { kept + gifts }
    var stonesCut: Int { stored.stonesCut ?? 0 }
    /// Full stones waiting to be cut; none once there is nothing left to find in them.
    var stonesReady: Int { Cutting.offer(held).isEmpty ? 0 : max(0, Cutting.stones(at: points) - stonesCut) }
    /// Everything waiting under the chisel.
    var waiting: Int { gifts.count + stonesReady }

    // MARK: What is won outright

    /// How much you have done of what a mineral of its own asks.
    func done(_ route: Mineral.Route) -> Int {
        switch route {
        case .stones: 0
        // The daily puzzle is already among the attempts.
        case .puzzles: stored.attempts.filter { $0.solved && !$0.hinted }.count + (stored.rushSolved ?? 0)
        case .analysis: analysisDays.count
        // Coming with a friend's code counts as one too.
        case .friends: (stored.friends ?? 0) + (stored.invited == true ? 1 : 0)
        case .rush: stored.rushBest?.values.max() ?? 0
        case .lessons: completedLessons.count
        }
    }

    // MARK: The week's missions and the month's gem

    private static var linked: Bool {
        ["chessComUsername", "lichessUsername"].contains { !(UserDefaults.standard.string(forKey: $0) ?? "").trimmingCharacters(in: .whitespaces).isEmpty }
    }

    func missions(on date: Date = Date()) -> [Mission] {
        let week = Mission.week(of: date)
        // A week already under way keeps its three, whether an account is linked or unlinked in the middle of it.
        let online = stored.weekly?["\(week).linked"].map { $0 == 1 } ?? Self.linked
        return Mission.of(week: week, online: online)
    }

    /// How far along this week's mission is.
    func value(_ kind: Mission.Kind, on date: Date = Date()) -> Int {
        let week = Mission.week(of: date)
        let tally = stored.weekly?["\(week).\(kind.rawValue)"] ?? 0
        func days(_ set: Set<Int>) -> Int { set.filter { ($0 - 1) / 7 == week }.count }
        return switch kind {
        case .puzzles: tally + stored.attempts.suffix(600).filter { $0.solved && !$0.hinted && Mission.week(of: $0.date) == week }.count
        case .daily: days(dailyDays)
        case .analysis: days(analysisDays)
        case .guardians, .online, .rush, .lessons, .openings, .coordinates: tally
        }
    }

    func isPaid(_ mission: Mission, on date: Date = Date()) -> Bool { stored.awarded?.contains("\(Mission.week(of: date)).\(mission.id)") ?? false }

    /// Adds to this week's count, or with `best` keeps the highest.
    private func tally(_ key: String, _ n: Int, best: Bool = false, on date: Date) {
        let week = Mission.week(of: date)
        // Last week's stay, for what is only counted afterwards; and a late date never wipes a later week.
        var weekly = (stored.weekly ?? [:]).filter { Int($0.key.prefix { $0 != "." }) ?? 0 >= week - 1 }
        if weekly["\(week).linked"] == nil { weekly["\(week).linked"] = Self.linked ? 1 : 0 }
        let name = "\(week).\(key)"
        weekly[name] = best ? max(weekly[name] ?? 0, n) : (weekly[name] ?? 0) + n
        stored.weekly = weekly
    }

    func noteLesson(on date: Date = Date()) { tally("lessons", 1, on: date); save(on: date) }

    /// Games won on the sites this week, as the library has them.
    /// `date` is any day of the week they were won in.
    func noteOnlineWins(_ wins: Int, on date: Date = Date()) {
        guard wins > value(.online, on: date) else { return }
        tally("online", wins, best: true, on: date)
        save(on: date)
    }

    /// The pieces of a month's gem you already hold.
    func monthly(on date: Date = Date()) -> [Figure] {
        let gem = Wonder.month(of: date)
        return held.filter { $0.wonder == gem }
    }

    /// A piece of this month's gem you lack, the king last; once you have the six, a find.
    private func reward(_ owned: Set<String>, on date: Date) -> Figure {
        let gem = Wonder.month(of: date)
        var missing = PieceKind.allCases.map { Figure(piece: $0, wonder: gem) }.filter { !owned.contains($0.code) }
        if missing.count > 1 { missing.removeAll { $0.piece == .king } }
        return missing.isEmpty ? find() : missing[(Mission.week(of: date) &+ owned.count) % missing.count]
    }

    private func find() -> Figure {
        let n = (stored.finds ?? 0) + 1
        stored.finds = n
        return Figure(piece: PieceKind.allCases[(n * 5) % 6], wonder: Wonder(seed: n))
    }

    /// The stone that comes out when none of the twelve minerals has a piece left to give: a find, whose number is known beforehand.
    var nextFind: Wonder { Wonder(seed: (stored.finds ?? 0) + 1) }

    /// Sets aside every figure just earned. True if there is something new.
    private func collect(on date: Date = Date()) -> Bool {
        var owned = Set((stored.figures ?? []) + (stored.gifts ?? []))
        var new: [String] = []
        func give(_ figure: Figure) {
            if owned.insert(figure.code).inserted { new.append(figure.code) }
        }
        for mineral in Mineral.allCases where mineral.route != .stones {
            let reached = mineral.route.steps.filter { done(mineral.route) >= $0 }.count
            for piece in PieceKind.allCases.prefix(reached) { give(Figure(piece: piece, mineral: mineral)) }
        }
        for id in guardians.keys.sorted() {
            if let mineral = Mineral(rawValue: id) { give(Figure(piece: .pawn, mineral: mineral)) }
        }
        // Fixes the week's three the first time it is looked at.
        tally("linked", 0, on: date)
        let week = Mission.week(of: date), three = missions(on: date)
        for mission in three where value(mission.kind, on: date) >= mission.kind.goal && !isPaid(mission, on: date) {
            stored.awarded = (stored.awarded ?? []).union(["\(week).\(mission.id)"])
            let prize = reward(owned, on: date)
            give(prize)
            if !quiet { announcements.append(Announcement(mission: mission.kind, reward: prize)) }
        }
        if three.allSatisfy({ isPaid($0, on: date) }), stored.awarded?.contains("\(week).all") != true {
            stored.awarded = (stored.awarded ?? []).union(["\(week).all"])
            let prize = find()
            give(prize)
            if !quiet { announcements.append(Announcement(mission: nil, reward: prize)) }
        }
        // Stones keep filling after the minerals are done: each full one holds a find.
        if Cutting.offer(kept + (stored.gifts ?? []).compactMap(Figure.init(code:)) + new.compactMap(Figure.init(code:))).isEmpty {
            while Cutting.stones(at: points) > stonesCut {
                stored.stonesCut = stonesCut + 1
                give(find())
            }
        }
        guard !new.isEmpty else { return false }
        stored.gifts = (stored.gifts ?? []) + new
        return true
    }

    /// Cuts a figure that was already yours out of its stone.
    @discardableResult
    func open(_ figure: Figure) -> Bool {
        guard let i = stored.gifts?.firstIndex(of: figure.code) else { return false }
        stored.gifts?.remove(at: i)
        stored.figures = (stored.figures ?? []) + [figure.code]
        save()
        return true
    }

    /// What the server knows: friends who used your code, and that you used one.
    func setInvites(friends: Int? = nil, invited: Bool? = nil) {
        if let friends { stored.friends = max((stored.friendsBefore ?? 0) + friends, stored.friends ?? 0) }
        if invited == true { stored.invited = true }
        save()
    }

    /// A deleted code starts counting from nothing on the server.
    func forgetInvites() {
        stored.friendsBefore = stored.friends
        save()
    }
    /// Points into the stone now filling, and how many it takes.
    var stoneProgress: (got: Int, of: Int) {
        let from = Cutting.points(for: stonesCut), of = Cutting.points(for: stonesCut + 1) - from
        return (min(of, max(0, points - from)), of)
    }

    func inside(_ mineral: Mineral) -> Figure? { Cutting.inside(mineral, owned: held, seed: (stored.trained?.min() ?? 0) &+ stonesCut) }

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
        save(on: date)
    }
    func recordSunday(on date: Date = Date()) {
        stored.sundays = (stored.sundays ?? []).union([PuzzleStore.dayNumber(date)])
        train(on: date)
        save(on: date)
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

    func save(on date: Date = Date()) {
        _ = collect(on: date)
        do {
            try JSONEncoder().encode(stored).write(to: url, options: .atomic)
        } catch {
            print("Progress not saved: \(error)")
        }
    }
}
