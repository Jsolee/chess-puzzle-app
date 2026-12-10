import XCTest
@testable import Scachs

final class PlayTests: XCTestCase {
    private func game(_ moves: String, side: Side = .white, guardian: String = "ruby") -> GuardianGame {
        GuardianGame(guardian: guardian, side: side, moves: moves.split(separator: " ").map(String.init))
    }

    func testTwelveGuardiansRiseInHardnessTwoOfEachPiece() {
        XCTAssertEqual(Guardian.all.map(\.level), Array(1...12))
        XCTAssertEqual(Set(Guardian.all.map(\.mineral)).count, 12)
        XCTAssertEqual(Guardian.all.map(\.mineral.hardness), Guardian.all.map(\.mineral.hardness).sorted())
        XCTAssertEqual(Guardian.all.map(\.piece), PieceKind.allCases.flatMap { [$0, $0] })
        XCTAssertEqual(Guardian.all.map(\.nodes), Guardian.all.map(\.nodes).sorted())
        XCTAssertEqual(Guardian.all.map(\.softness), Guardian.all.map(\.softness).sorted(by: >))
        XCTAssertEqual(Guardian.all.map(\.slip), Guardian.all.map(\.slip).sorted(by: >))
    }

    func testTheGameEndsAsChessSaysItDoes() {
        XCTAssertEqual(game("f2f3 e7e5 g2g4 d8h4").outcome, .checkmate(winner: .black))
        XCTAssertNil(game("e2e4 e7e5").outcome)
        XCTAssertEqual(game("g1f3 g8f6 f3g1 f6g8 g1f3 g8f6 f3g1 f6g8").outcome, .repetition)
        var resigned = game("e2e4 e7e5")
        resigned.resigned = .white
        XCTAssertEqual(resigned.outcome, .resigned(winner: .black))
        // Black giving up in a game for two keeps the names where they were.
        var friends = game("e2e4 e7e5", guardian: "")
        friends.resigned = .black
        XCTAssertEqual(friends.record(you: "Blanques", rival: "Negres", mine: nil)?.white, "Blanques")
        var flagged = game("e2e4 e7e5")
        flagged.flagged = .black
        XCTAssertEqual(flagged.outcome, .timeout(winner: .white))
    }

    func testAnotherGameDoesNotThrowAwayTheOneUnderWay() {
        let before = UserDefaults.standard.data(forKey: "guardianGame")
        defer { UserDefaults.standard.set(before, forKey: "guardianGame") }
        game("e2e4 e7e5", guardian: "ruby").keep()
        game("", guardian: "jade").keep()
        var friends = game("f2f3 e7e5 g2g4 d8h4", guardian: "")
        friends.resigned = .white
        friends.keep()
        XCTAssertEqual(GuardianGame.unfinished?.guardian, "ruby")
        game("", guardian: "ruby").keep()
        XCTAssertNil(GuardianGame.unfinished)
    }

    func testTakingBackReturnsToYourOwnMoveAndCostsAGem() {
        var g = game("e2e4 e7e5 g1f3 b8c6")
        XCTAssertEqual(g.stars, 3)
        g.takeBack()
        XCTAssertEqual(g.moves, ["e2e4", "e7e5"])
        XCTAssertEqual(g.stars, 2)
        g.helps = 4
        XCTAssertEqual(g.stars, 1)
        // With the answer still to come, only yours goes.
        var waiting = game("e2e4 e7e5 g1f3")
        waiting.takeBack()
        XCTAssertEqual(waiting.moves, ["e2e4", "e7e5"])
    }

    func testAFinishedGameGoesToTheLibraryWhole() throws {
        let record = try XCTUnwrap(game("f2f3 e7e5 g2g4 d8h4").record(you: "Tu", rival: "El rei de robí", mine: .white))
        XCTAssertEqual(record.result, "0-1")
        XCTAssertEqual(record.mySide, .white)
        XCTAssertEqual(record.termination, .checkmate)
        let replay = try GameReplay(XCTUnwrap(PGN.parse(record.pgn).first))
        XCTAssertEqual(replay.moves.map(\.uci), ["f2f3", "e7e5", "g2g4", "d8h4"])
        var kept = record
        kept.assignSide(chessCom: "someone", lichess: "else")
        XCTAssertEqual(kept.mySide, .white, "a username change must not take the side away")
    }

    func testCapturesAreCountedIncludingEnPassant() {
        let g = game("e2e4 a7a6 e4e5 d7d5 e5d6")
        XCTAssertEqual(g.captured.byWhite, [.pawn])
        XCTAssertEqual(g.captured.byBlack, [])
    }

    func testAGuardianTakesTheMateItSeesAndDoesNotHandOverItsQueen() throws {
        var rng = SystemRandomNumberGenerator()
        let mate = try XCTUnwrap(Position(fen: "6k1/5ppp/8/8/8/8/5PPP/3R2K1 w - - 0 1"))
        for g in Guardian.all.dropFirst(6) {
            XCTAssertEqual(g.choose(in: mate, lines: [], previous: nil, using: &rng)?.uci, "d1d8", g.name)
        }
        let strong = Guardian.all[5]
        // The queen to d5, where the c6 pawn takes it.
        let p = try XCTUnwrap(Position(fen: "4k3/8/2p5/8/8/8/8/3QK3 w - - 0 1"))
        XCTAssertTrue(strong.hangs(try XCTUnwrap(p.move(uci: "d1d5")), in: p))
        XCTAssertFalse(strong.hangs(try XCTUnwrap(p.move(uci: "d1d4")), in: p))
        for g in Guardian.all {
            let move = try XCTUnwrap(g.choose(in: .start, lines: [], previous: nil, using: &rng))
            XCTAssertTrue(Position.start.isLegal(move))
        }
    }

    func testAFirstWinIsWorthTwoPointsAndTheBestRatingStays() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let p = Progress(url: url)
        let day = Date()
        p.trainToday()
        let before = p.points
        XCTAssertTrue(p.recordGame(against: "lapis", won: true, stars: 2, on: day))
        XCTAssertEqual(p.points, before + 2)
        XCTAssertFalse(p.recordGame(against: "lapis", won: true, stars: 1, on: day))
        XCTAssertEqual(p.guardians["lapis"], 2)
        XCTAssertEqual(p.nextGuardian.id, "obsidian")
        XCTAssertFalse(p.recordGame(against: "ruby", won: false, stars: 3, on: day))
        XCTAssertNil(p.guardians["ruby"])
        XCTAssertTrue(p.recordRush("three", score: 7))
        XCTAssertFalse(p.recordRush("three", score: 5))
        XCTAssertEqual(Progress(url: url).rushBest("three"), 7)
    }

    func testOpeningsComeDueOnALadder() {
        let p = Progress(url: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let now = Date(), tomorrow = now.addingTimeInterval(86_400)
        XCTAssertEqual(p.openingToDrill(["a", "b"], on: now), "a")
        p.recordDrill("a", clean: false, on: now)
        XCTAssertEqual(p.openingToDrill(["a", "b"], on: now), "b")
        XCTAssertEqual(p.openingToDrill(["a", "b"], on: tomorrow), "a")
        XCTAssertEqual(OpeningEntry.all.count, 20)
        XCTAssertTrue(OpeningEntry.all.allSatisfy { !$0.moves.isEmpty })
    }

    func testTheRushClimbs() {
        XCTAssertEqual(RushModel.target(0), 600)
        XCTAssertGreaterThan(RushModel.target(20), 1600)
        XCTAssertNotNil(PuzzleStore.shared.find(target: RushModel.target(40), anyOf: nil) { _ in false })
    }

    @MainActor func testAThirdMistakeEndsTheRun() async throws {
        let rush = RushModel()
        rush.start(.survival)
        defer { rush.stop() }
        for _ in 0..<60 where !rush.over {
            try await Task.sleep(for: .milliseconds(750))
            // Moves at random: nearly all of them are mistakes.
            if rush.board.interactive, let move = rush.board.position.legalMoves().randomElement() { rush.board.onMove?(move) }
        }
        XCTAssertTrue(rush.over)
        XCTAssertEqual(rush.strikes, RushModel.strikesAllowed)
        XCTAssertEqual(rush.done.count, rush.score + rush.strikes)
    }

    @MainActor func testTheClockOfTheOneToMoveRuns() async throws {
        let game = PlayModel(minutes: 3, increment: 2, flips: false)
        game.begin()
        defer { game.close() }
        game.board.onMove?(try XCTUnwrap(Position.start.move(uci: "e2e4")))
        try await Task.sleep(for: .milliseconds(700))
        let times = try XCTUnwrap(game.clock)
        XCTAssertEqual(times[0], 182, "two seconds added, none spent")
        XCTAssertLessThan(times[1], 179.7)
        game.resign()
        XCTAssertEqual(game.outcome, .resigned(winner: .white))
    }

    /// The ladder checked over the board. Slow: run with TEST_RUNNER_CALIBRATE=1.
    func testStrongerGuardiansBeatWeakerOnes() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["CALIBRATE"] == "1")
        var rng = SystemRandomNumberGenerator()
        for (low, high) in [(0, 2), (2, 4), (4, 6), (6, 8), (8, 10)] {
            var points = 0.0
            let games = 8
            for i in 0..<games {
                let strong: Side = i % 2 == 0 ? .white : .black
                var g = GuardianGame(guardian: "", side: strong)
                var position = Position.start, previous: Move?
                while g.outcome == nil && g.moves.count < 160 {
                    let who = Guardian.all[position.side == strong ? high : low]
                    let found = try await Engine.shared.analyse(startFEN: position.fen, moves: [], multiPV: who.lines, nodes: who.nodes, movetimeMs: 4_000, searchMoves: nil, onUpdate: nil)
                    guard let move = who.choose(in: position, lines: found, previous: previous, using: &rng) else { break }
                    g.moves.append(move.uci)
                    position = position.applying(move)
                    previous = move
                }
                if let winner = g.outcome?.winner { points += winner == strong ? 1 : 0 }
                else {
                    // Unfinished or drawn: material says who was on top.
                    let balance = (0..<64).compactMap { position.piece(at: $0) }.reduce(0) { $0 + ($1.kind == .king ? 0 : Guardian.value($1.kind) * ($1.side == strong ? 1 : -1)) }
                    points += g.outcome == nil && balance >= 3 ? 1 : g.outcome == nil && balance <= -3 ? 0 : 0.5
                }
            }
            print("CALIBRATE level \(high + 1) against level \(low + 1): \(points) of \(games)")
            XCTAssertGreaterThan(points, Double(games) / 2, "level \(high + 1) should beat level \(low + 1)")
        }
    }
}
