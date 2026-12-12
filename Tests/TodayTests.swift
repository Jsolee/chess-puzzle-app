import XCTest
import CoreGraphics
import UIKit
@testable import Scachs

final class TodayTests: XCTestCase {
    private func move(_ ply: Int, _ side: Side, _ san: String, _ uci: String, cls: MoveClass, best: String, gap: Double? = 0.2, before: Score = .cp(50), lost: Double = 0.3) -> GameReview.ReviewedMove {
        GameReview.ReviewedMove(ply: ply, side: side, san: san, uci: uci, moveClass: cls, evalBefore: before, evalAfter: .cp(-300), bestMove: Move(uci: best), bestSAN: nil,
                                bestLine: Move(uci: best).map { [$0] } ?? [], refutation: [], secondBestGap: gap, epLost: lost, clock: nil, coach: nil, isKey: true, wasDeepSearched: true)
    }

    private func review(_ moves: [GameReview.ReviewedMove]) -> GameReview {
        let player = GameReview.PlayerReview(accuracy: 80, counts: [:], gameRating: nil, averageCentipawnLoss: nil)
        let engine = GameReview.EngineInfo(name: "x", firstPassNodes: 1, deepPassNodes: 1, searchedPositions: 1, deepPlies: 1, averageDepth: nil, maxDepth: nil)
        return GameReview(id: "r", startFEN: Position.start.fen, moves: moves, white: player, black: player, phases: [], opening: nil, engine: engine, isComplete: true)
    }

    private func game(side: Side? = .white, result: String = "1-0", pgn: String = "1. e4 e5") -> ImportedGame {
        ImportedGame(id: "g", source: .pgn, white: "me", black: "them", mySide: side, result: result, termination: .other, timeClass: .blitz, date: Date(timeIntervalSince1970: 1_000), pgn: pgn)
    }

    func testOnlyClearErrorsOfYoursBecomeCards() {
        let moves = [
            move(0, .white, "a3", "a2a3", cls: .blunder, best: "e2e4"),                       // yours, clear: kept
            move(1, .black, "a6", "a7a6", cls: .blunder, best: "e7e5"),                       // theirs
            move(2, .white, "b3", "b2b3", cls: .mistake, best: "e2e4", gap: 0.01),            // several fine moves
            move(3, .black, "b6", "b7b6", cls: .good, best: "e7e5"),
            move(4, .white, "c3", "c2c3", cls: .inaccuracy, best: "e2e4"),                    // too small
            move(5, .black, "c6", "c7c6", cls: .good, best: "e7e5"),
            move(6, .white, "d3", "d2d3", cls: .miss, best: "e2e4", before: .cp(-900)),       // already lost
        ]
        let cards = MistakeCard.cards(from: review(moves), game: game())
        XCTAssertEqual(cards.map(\.playedSAN), ["a3"])
        XCTAssertEqual(cards[0].fen, Position.start.fen)
        XCTAssertEqual(cards[0].bestUCI, "e2e4")
        XCTAssertEqual(cards[0].opponent, "them")
        XCTAssertTrue(MistakeCard.cards(from: review(moves), game: game(side: nil)).isEmpty, "whose game is it?")
    }

    func testAnalysingDaysInARowUnlocksWoodThenMarble() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let p = Progress(url: url)
        let day = { (n: Int) in Date(timeIntervalSince1970: 1_700_000_000 + Double(n) * 86_400) }
        XCTAssertNil(p.recordAnalysis(on: day(0)))
        XCTAssertNil(p.recordAnalysis(on: day(0)), "the same day counts once")
        XCTAssertNil(p.recordAnalysis(on: day(1)))
        XCTAssertEqual(p.recordAnalysis(on: day(2)), .wood)
        for n in 3..<9 { XCTAssertNil(p.recordAnalysis(on: day(n))) }
        XCTAssertEqual(p.recordAnalysis(on: day(9)), .marble)
        // A long gap breaks the streak but takes nothing back.
        XCTAssertNil(p.recordAnalysis(on: day(40)))
        XCTAssertEqual(p.analysisStreak(on: day(40)).current, 1)
        XCTAssertTrue(PieceSet.marble.isUnlocked(bestStreak: p.analysisStreak(on: day(40)).best))
        XCTAssertEqual(Progress(url: url).analysisDays.count, 11, "saved")
    }

    func testEveryKindOfTrainingFeedsTheGemsOncePerDay() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let p = Progress(url: url)
        let day = { (n: Int) in Date(timeIntervalSince1970: 1_700_000_000 + Double(n) * 86_400) }
        p.recordDaily(on: day(0))
        p.recordAnalysis(on: day(0))
        XCTAssertEqual(p.trainedDays, 1)
        p.answerMistake(MistakeCard.cards(from: review([move(0, .white, "a3", "a2a3", cls: .blunder, best: "e2e4")]), game: game())[0], solved: true, at: day(1))
        XCTAssertEqual(p.trainedDays, 2, "your own mistakes count too")
        XCTAssertEqual(Progress(url: url).trainedDays, 2, "saved")
    }

    func testStonesComeQuicklyAtFirstThenEveryFourPoints() {
        XCTAssertEqual((1...6).map(Cutting.points(for:)), [1, 3, 6, 10, 14, 18])
        XCTAssertEqual([0, 1, 2, 3, 6, 9, 10].map(Cutting.stones(at:)), [0, 1, 1, 2, 3, 3, 4])
    }

    func testEachStoneGivesAPieceYouDontHaveAndTheKingLast() {
        var owned: [Figure] = []
        let inStones = Mineral.allCases.filter { $0.route == .stones }.count * 6
        XCTAssertEqual(inStones, 42)
        for seed in 0..<inStones {
            let mineral = Cutting.offer(owned)[seed % Cutting.offer(owned).count]
            let figure = Cutting.inside(mineral, owned: owned, seed: seed)!
            XCTAssertEqual(figure, Cutting.inside(mineral, owned: owned, seed: seed), "no rerolls")
            XCTAssertFalse(owned.contains(figure))
            if figure.piece == .king { XCTAssertEqual(Cutting.count(mineral, in: owned), 5) }
            XCTAssertEqual(Figure(code: figure.code), figure)
            XCTAssertEqual(mineral.route, .stones)
            owned.append(figure)
            if owned.count == inStones - 1 { break }
        }
        XCTAssertEqual(Cutting.offer(owned).count, 1, "one series left")
    }

    func testFiveMineralsAreWonByOneThingOnly() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("progress-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let p = Progress(url: url)
        XCTAssertEqual(p.gifts, [])
        for day in 0..<5 { p.recordAnalysis(on: Date(timeIntervalSince1970: 1_700_000_000 + Double(day) * 86_400)) }
        XCTAssertEqual(p.gifts.filter { $0.wonder == nil }.map(\.code), ["p-emerald", "n-emerald"], "two and five days of analysis")
        p.recordRush("three", score: 8)
        XCTAssertTrue(p.gifts.contains(Figure(piece: .pawn, mineral: .ruby)))
        p.recordGame(against: "jade", won: true, stars: 3)
        XCTAssertTrue(p.gifts.contains(Figure(piece: .pawn, mineral: .jade)), "a guardian gives its pawn")
        XCTAssertFalse(Cutting.inside(.jade, owned: p.held, seed: 3)?.piece == .pawn, "no stone gives it twice")
        p.setInvites(friends: 2)
        XCTAssertTrue(p.gifts.contains(Figure(piece: .knight, mineral: .rose)))
        p.setInvites(invited: true)
        XCTAssertTrue(p.gifts.contains(Figure(piece: .bishop, mineral: .rose)), "coming with a code counts too")
        p.forgetInvites()
        p.setInvites(friends: 1, invited: false)
        XCTAssertEqual(p.done(.friends), 4, "a new code adds to those already counted")
        p.recordGame(against: "sapphire", won: true, stars: 1)
        XCTAssertEqual(Mineral.sapphire.goal(done: 0, held: p.held)?.contains("60"), true, "a pawn already won is not promised again")
        let first = p.gifts.first { $0.wonder == nil }!
        XCTAssertTrue(p.open(first))
        XCTAssertFalse(p.open(first))
        XCTAssertTrue(Progress(url: url).figures.contains(first))
        XCTAssertFalse(Progress(url: url).gifts.contains(first))
    }

    func testTheWeekAsksThreeThingsAndPaysEachOnce() {
        let calendar = Calendar.current
        let monday = calendar.date(from: DateComponents(year: 2027, month: 3, day: 1, hour: 12))!
        let day = { (n: Int) in calendar.date(byAdding: .day, value: n, to: monday)! }
        XCTAssertEqual(Mission.week(of: day(6)), Mission.week(of: monday), "Sunday closes the week")
        XCTAssertEqual(Mission.week(of: day(-1)), Mission.week(of: monday) - 1)
        XCTAssertEqual(Mission.daysLeft(in: monday), 7)
        for week in 100_000..<100_200 {
            XCTAssertEqual(Set(Mission.of(week: week, online: true).map(\.kind)).count, 3)
            XCTAssertFalse(Mission.of(week: week, online: false).contains { $0.kind == .online })
        }

        let url = FileManager.default.temporaryDirectory.appendingPathComponent("progress-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let p = Progress(url: url)
        for mission in p.missions(on: monday) {
            let goal = mission.kind.goal
            switch mission.kind {
            case .puzzles, .rush: p.recordRush("three", score: goal, on: monday)
            case .daily: for n in 0..<goal { p.recordDaily(on: day(n)) }
            case .guardians: for _ in 0..<goal { p.recordGame(against: "jade", won: true, stars: 1, on: monday) }
            case .online: p.noteOnlineWins(goal, on: monday)
            case .analysis: for n in 0..<goal { p.recordAnalysis(on: day(n)) }
            case .lessons: for _ in 0..<goal { p.noteLesson(on: monday) }
            case .openings: for n in 0..<goal { p.recordDrill("O0\(n)", clean: true, on: monday) }
            case .coordinates: p.recordCoordinates(goal, on: monday)
            }
        }
        XCTAssertTrue(p.missions(on: monday).allSatisfy { p.isPaid($0, on: monday) })
        XCTAssertEqual(p.announcements.filter { $0.mission != nil }.count, 3, "each mission says so when it is done")
        XCTAssertEqual(p.announcements.filter { $0.mission == nil }.count, 1, "and the week once")
        p.dismiss(p.announcements[0].id)
        XCTAssertEqual(p.announcements.count, 3)
        XCTAssertTrue(Progress(url: url).announcements.isEmpty, "catching up at launch is silent")
        XCTAssertEqual(p.monthly(on: monday).count, 3, "a piece of March's gem for each")
        XCTAssertEqual(p.gifts.filter { $0.wonder?.isMonthly == false }.count, 1, "and a find for the three")
        let gifts = p.gifts.count
        p.noteLesson(on: day(1))
        XCTAssertEqual(Progress(url: url).gifts.count, gifts, "paid once")
        p.noteLesson(on: day(7))
        p.noteLesson(on: day(6))
        XCTAssertEqual(p.value(.lessons, on: day(7)), 1, "a late note for last week leaves this one alone")
    }

    func testStonesNeverRunOut() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("progress-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        Progress(url: url).trainToday()
        var stored = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        let today = PuzzleStore.dayNumber(Date())
        stored["trained"] = (0..<40).map { today - $0 }
        stored["stonesCut"] = 0
        stored["figures"] = Mineral.allCases.flatMap { m in PieceKind.allCases.map { Figure(piece: $0, mineral: m).code } }
        stored["gifts"] = [String]()
        try JSONSerialization.data(withJSONObject: stored).write(to: url)

        let p = Progress(url: url)
        XCTAssertEqual(p.gifts.count, Cutting.stones(at: p.points), "every full stone holds a find")
        XCTAssertGreaterThan(p.gifts.count, 5)
        XCTAssertEqual(Set(p.gifts.map(\.code)).count, p.gifts.count)
        let find = p.gifts[0]
        XCTAssertEqual(Figure(code: find.code), find)
        XCTAssertTrue(p.open(find))
        XCTAssertEqual(p.wonders, [find])
        XCTAssertEqual(p.figures.count, 72, "finds don't count among the seventy-two")
        XCTAssertEqual(Set((1...500).map { Wonder(seed: $0).name }).count > 200, true, "they don't all look alike")
    }

    func testTheSeriesUnderWayAreOfferedFirst() {
        XCTAssertEqual(Cutting.offer([]), [.aquamarine, .amethyst])
        let owned = [Figure(piece: .pawn, mineral: .jade), Figure(piece: .rook, mineral: .opal), Figure(piece: .king, mineral: .opal)]
        XCTAssertEqual(Cutting.offer(owned), [.opal, .jade])
    }

    func testWhatWasEarnedBecomesFiguresAndAStoneWaits() {
        XCTAssertEqual(Cutting.legacy(trained: 23).map(\.code), ["p-aquamarine", "b-amethyst", "r-sapphire"])
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("progress-\(UUID().uuidString).json")
        // Mastered themes also count, and the app hosting the tests may have some.
        let held = UserDefaults.standard.string(forKey: "chartHeld")
        UserDefaults.standard.removeObject(forKey: "chartHeld")
        defer { try? FileManager.default.removeItem(at: url); UserDefaults.standard.set(held, forKey: "chartHeld") }
        let p = Progress(url: url)
        XCTAssertEqual(p.stonesReady, 0)
        p.recordDaily()
        XCTAssertEqual(p.stonesReady, 1)
        let figure = p.cut(.jade)
        XCTAssertEqual(figure.map { [$0] }, Progress(url: url).figures, "saved")
        XCTAssertEqual(p.stonesReady, 0)
        XCTAssertNil(p.cut(.jade), "an empty hand cuts nothing")
    }

    func testTheTacticToDrillIsTheOneThatCostMost() {
        XCTAssertNil(GameLibrary.worst([:], times: 1))
        XCTAssertNil(GameLibrary.worst(["fork": 1], times: 2), "once is not a habit")
        XCTAssertEqual(GameLibrary.worst(["pin": 1, "hangingPiece": 3], times: 2)?.tag, "hangingPiece")
        XCTAssertEqual(GameLibrary.worst(["hangingPiece": 2, "fork": 2], times: 2)?.tag, "fork", "a tie goes to the more telling one")
    }

    func testTheRivalKeepsItsColourWhenYouPlayASeries() {
        let name = { (code: String, army: Mineral, bottom: Side) in PieceImage.name(code, set: .crystal, army: army, bottom: bottom) }
        XCTAssertEqual(name("bn", .jade, .black), "army-jade-n")
        XCTAssertEqual(name("wn", .jade, .black), "set-marble-wn")
        XCTAssertEqual(name("bn", .jade, .white), "set-crystal-bn")
        XCTAssertEqual(name("bn", .obsidian, .white), "set-marble-bn")
    }

    func testCardsPerGameKeepTheWorst() {
        let moves = (0..<5).flatMap { i in [
            move(i * 2, .white, "m\(i)", ["a2a3", "b2b3", "c2c3", "d2d3", "f2f3"][i], cls: .blunder, best: "e2e4", lost: Double(i) / 10 + 0.2),
            move(i * 2 + 1, .black, "r\(i)", ["a7a6", "b7b6", "c7c6", "d7d6", "f7f6"][i], cls: .good, best: "e7e5"),
        ] }
        XCTAssertEqual(MistakeCard.cards(from: review(moves), game: game()).map(\.playedSAN), ["m4", "m3", "m2"])
    }

    func testMistakesClimbTheLadderAndComeBackWhenMissed() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("progress-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let progress = Progress(url: url)
        let now = Date()
        let r = review([move(0, .white, "a3", "a2a3", cls: .blunder, best: "e2e4")])
        progress.harvest(r, game: game(), now: now)
        progress.harvest(r, game: game(), now: now)
        XCTAssertEqual(progress.mistakes.count, 1, "a game is read once")

        let card = try XCTUnwrap(progress.nextMistake(at: now))
        progress.answerMistake(card, solved: true, at: now)
        XCTAssertNil(progress.nextMistake(at: now), "not again today")
        let climbed = try XCTUnwrap(progress.mistakes.first)
        XCTAssertEqual(climbed.box, 1)
        let threeDays = Calendar.current.date(byAdding: .day, value: 3, to: Calendar.current.startOfDay(for: now))!
        XCTAssertEqual(climbed.due, threeDays)

        progress.answerMistake(climbed, solved: false, at: threeDays)
        let fell = try XCTUnwrap(progress.mistakes.first)
        XCTAssertEqual(fell.box, 0)
        XCTAssertEqual(fell.due, Calendar.current.date(byAdding: .day, value: 1, to: threeDays))

        var last = fell
        for _ in 0..<5 {
            progress.answerMistake(last, solved: true, at: last.due)
            guard let next = progress.mistakes.first else { break }
            last = next
        }
        XCTAssertTrue(progress.mistakes.isEmpty, "off the top of the ladder it is learnt")
        XCTAssertEqual(Progress(url: url).mistakes.count, 0)
    }

    func testOnlyAFewADay() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("progress-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let progress = Progress(url: url)
        let now = Date()
        for i in 0..<5 {
            var g = game()
            g.id = "g\(i)"
            progress.harvest(review([move(0, .white, "a3", "a2a3", cls: .blunder, best: "e2e4")]), game: g, now: now)
        }
        for _ in 0..<MistakeCard.perDay {
            let card = try XCTUnwrap(progress.nextMistake(at: now))
            progress.answerMistake(card, solved: true, at: now)
        }
        XCTAssertNil(progress.nextMistake(at: now))
        XCTAssertNotNil(progress.nextMistake(at: Calendar.current.date(byAdding: .day, value: 1, to: now)!))
    }

    func testAtlasGroupsByFamilyAndFindsDragons() {
        let sicilian = "1. e4 c5 2. Nf3 d6 3. d4 cxd4 4. Nxd4 Nf6 5. Nc3 a6"
        var games = (0..<3).map { _ in game(result: "0-1", pgn: sicilian) }
        games.append(game(result: "1-0", pgn: "1. d4 d5 2. c4 e6 3. Nc3 Nf6"))
        games.append(game(side: .black, result: "0-1", pgn: "1. e4 e6 2. d4 d5"))
        let regions = Repertoire.records(games: games, side: .white)
        let found = regions.first { $0.name == "Sicilian Defense" }
        XCTAssertEqual(found?.games, 3)
        XCTAssertEqual(found?.family, .kingPawn)
        XCTAssertEqual(found?.struggles, true)
        XCTAssertEqual(regions.first { $0.name == "Queen's Gambit Declined" }?.wins, 1)
        XCTAssertEqual(regions.first { $0.name == "French Defense" }?.games, 0, "that one was played with Black")
        XCTAssertEqual(Repertoire.records(games: games, side: .black).first { $0.name == "French Defense" }?.wins, 1)
        XCTAssertEqual(Repertoire.family("Sicilian Defense: Najdorf Variation"), "Sicilian Defense")
    }

    func testTemperamentReadsTheGames() {
        let muzio = "1. e4 e5 2. f4 exf4 3. Nf3 g5 4. Bc4 g4 5. Nc3 gxf3 6. Qxf3 Nc6 7. Qxf4 Qf6 8. Qxf6 Nxf6 9. Bxf7+ Kxf7 10. d3 Bb4 11. Bg5 Bxc3+ 12. bxc3 d6 13. Bxf6 Kxf6 1-0"
        let quiet = "1. d4 d5 2. c4 e6 3. Nc3 Nf6 4. Bg5 Be7 5. e3 h6 6. Bh4 b6 7. Nf3 Bb7 8. Be2 Nbd7 9. Rc1 c5 10. a3 a6 1/2-1/2"
        func games(_ pgn: String, _ n: Int, _ time: TimeClass = .rapid) -> [ImportedGame] {
            (0..<n).map { ImportedGame(id: "g\($0)", source: .pgn, white: "me", black: "them", mySide: .white, result: "1-0", termination: .other, timeClass: time, date: .now, pgn: pgn) }
        }
        XCTAssertEqual(Temperament(games: games(muzio, 3)).figure, .squire, "too few games to say")
        let knight = Temperament(games: games(muzio, 10))
        XCTAssertEqual(knight.counts.games, 10, "every game parses")
        XCTAssertEqual(knight.figure, .knight)
        XCTAssertFalse(knight.evidence.isEmpty)
        XCTAssertEqual(Temperament(games: games(quiet, 10, .bullet)).figure, .messenger)
    }

    func testSundayGamesAreLegalAndTheirMomentsAreTheMovesPlayed() throws {
        XCTAssertFalse(SundayGames.all.isEmpty)
        for game in SundayGames.all {
            let pgn = try XCTUnwrap(PGN.parse(game.moves).first, game.id)
            let replay = try GameReplay(pgn)
            for moment in game.moments {
                XCTAssertEqual(pgn.moves[moment.ply].san, moment.san, "\(game.id) move \(moment.move)")
                XCTAssertEqual(moment.ply % 2 == 0 ? Side.white : .black, game.solver, "\(game.id): you guess for one side")
                XCTAssertTrue(replay.positions[moment.ply].isLegal(replay.moves[moment.ply]))
            }
            XCTAssertFalse(game.intro.ca.isEmpty || game.intro.es.isEmpty || game.intro.en.isEmpty)
        }
        let monday = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 11, day: 2))!
        let next = monday.addingTimeInterval(7 * 86400)
        XCTAssertNotEqual(SundayGames.current(date: monday).id, SundayGames.current(date: next).id)
    }

    func testBlindfoldSaysThePositionInWords() throws {
        let position = try XCTUnwrap(Position(fen: "7k/8/6K1/8/8/8/8/R7 w - - 0 1"))
        let words = Blindfold.describe(position)
        XCTAssertTrue(words.contains("rei g6"), words)
        XCTAssertTrue(words.contains("torre a1"), words)
        XCTAssertTrue(words.contains("rei h8"), words)
        let mate = try XCTUnwrap(position.move(uci: "a1a8"))
        XCTAssertTrue(Blindfold.say(mate, on: position).contains("a8"))
        XCTAssertTrue(Blindfold.say(mate, on: position).contains("mat"))
    }

    func testHumanishMoveErrsMoreAtLowRatings() throws {
        let good = try XCTUnwrap(Move(uci: "e2e4")), bad = try XCTUnwrap(Move(uci: "a2a3"))
        let lines = [EngineLine(multipv: 1, depth: 1, score: .cp(100), pv: [good], nodes: 1), EngineLine(multipv: 2, depth: 1, score: .cp(0), pv: [bad], nodes: 1)]
        func worseShare(_ rating: Int) -> Int { (0..<100).filter { HumanishMove.choose(lines, rating: rating, roll: Double($0) / 100) == bad }.count }
        XCTAssertGreaterThan(worseShare(800), worseShare(2400))
        XCTAssertGreaterThan(worseShare(800), 15)
        XCTAssertLessThan(worseShare(2400), 5)
        XCTAssertNil(HumanishMove.choose([], rating: 1500))
    }

    // MARK: Reading a board

    private func render(fen: String, light: UIColor, dark: UIColor, size: CGFloat = 800, flipped: Bool = false, margin: CGFloat = 60) -> CGImage {
        let position = Position(fen: fen + " w - - 0 1")!
        let unit = size / 8
        let total = CGSize(width: size + margin * 2, height: size + margin * 5)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: total, format: format).image { ctx in
            UIColor(white: 0.1, alpha: 1).setFill()
            ctx.fill(CGRect(origin: .zero, size: total))
            for row in 0..<8 { for column in 0..<8 {
                ((row + column) % 2 == 0 ? light : dark).setFill()
                let rect = CGRect(x: margin + CGFloat(column) * unit, y: margin * 2 + CGFloat(row) * unit, width: unit, height: unit)
                ctx.fill(rect)
                let square = flipped ? row * 8 + (7 - column) : (7 - row) * 8 + column
                if let piece = position.piece(at: square) {
                    let letter = ["p", "n", "b", "r", "q", "k"][Int(piece.kind.rawValue)]
                    PieceImage.load((piece.side == .white ? "w" : "b") + letter).draw(in: rect.insetBy(dx: unit * 0.04, dy: unit * 0.04))
                }
            } }
        }.cgImage!
    }

    func testReadsABoardItKnows() throws {
        let fen = "r1bqkb1r/pppp1ppp/2n2n2/4p2Q/2B1P3/8/PPPP1PPP/RNB1K1NR"
        let want = try XCTUnwrap(Position(fen: fen + " w KQkq - 0 1"))
        let kinds: [(PieceKind, String)] = [(.pawn, "p"), (.knight, "n"), (.bishop, "b"), (.rook, "r"), (.queen, "q"), (.king, "k")]
        let extra = kinds.compactMap { kind, letter in PieceImage.load("w" + letter).cgImage.map { (kind, $0) } }
        let templates = BoardReader.templates(extra: extra)
        XCTAssertFalse(templates.isEmpty)

        let colours: [(UIColor, UIColor)] = [
            (UIColor(red: 0.93, green: 0.90, blue: 0.84, alpha: 1), UIColor(red: 0.17, green: 0.44, blue: 0.37, alpha: 1)),
            (UIColor(red: 0.94, green: 0.85, blue: 0.71, alpha: 1), UIColor(red: 0.71, green: 0.53, blue: 0.39, alpha: 1)),
        ]
        for (light, dark) in colours {
            let reading = try XCTUnwrap(BoardReader.read(render(fen: fen, light: light, dark: dark), templates: templates))
            let right = (0..<64).filter { reading.pieces[$0] == want.piece(at: $0) }.count
            // A floor, not a target: our enamel is the hardest set for it, with gold on black and highlights on white.
            // Real screenshots do better, 64/64 on Lichess and 61/64 on chess.com when measured. The editor catches the rest.
            XCTAssertGreaterThanOrEqual(right, 58, "\(right)/64")
            let colours = (0..<64).filter { reading.pieces[$0]?.side == want.piece(at: $0)?.side }.count
            XCTAssertGreaterThanOrEqual(colours, 58, "\(colours)/64")
        }
        let flipped = try XCTUnwrap(BoardReader.read(render(fen: fen, light: colours[1].0, dark: colours[1].1, flipped: true), templates: templates))
        XCTAssertEqual(flipped.pieces[8]?.side, .white, "White's men back on White's edge")
        XCTAssertEqual(BoardReader.fen(flipped.pieces, sideToMove: .white).split(separator: " ")[1], "w")
    }

    func testNoBoardIsNoReading() {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 400, height: 800)).image { ctx in
            UIColor.systemTeal.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 400, height: 800))
        }.cgImage!
        XCTAssertNil(BoardReader.read(image))
    }

    func testFENFromPiecesKeepsCastlingOnlyAtHome() throws {
        var pieces = [Piece?](repeating: nil, count: 64)
        pieces[4] = Piece(kind: .king, side: .white); pieces[7] = Piece(kind: .rook, side: .white)
        pieces[60] = Piece(kind: .king, side: .black)
        let fen = BoardReader.fen(pieces, sideToMove: .black)
        XCTAssertEqual(fen, "4k3/8/8/8/8/8/8/4K2R b K - 0 1")
        XCTAssertNotNil(Position(fen: fen))
    }

    @MainActor func testEveryMeshLoadsAndTheStoneBreaksInPieces() {
        for name in PieceKind.allCases.map(\.artCode) + ["x"] {
            XCTAssertGreaterThan(GemGPU.shared.mesh(name)?.count ?? 0, 1_000, name)
        }
        XCTAssertEqual(GemGPU.shared.mesh("x-shards")?.centres.count, 26, "the shader takes 26 pieces")
    }
}
