import Foundation

/// The twelve who keep the caves: one figure of each mineral, from the softest stone to the hardest.
/// The harder the stone (Mohs) and the higher the piece, the harder the game.
struct Guardian: Identifiable, Equatable {
    let mineral: Mineral
    let piece: PieceKind
    /// 1 to 12.
    let level: Int
    /// Positions searched, lines considered, how wide the choice among them is (in expected points),
    /// how often it plays without looking, and how often it sees a mate in one.
    let nodes: Int, lines: Int
    let softness: Double, slip: Double, sight: Double

    var id: String { mineral.rawValue }
    var figure: Figure { Figure(piece: piece, mineral: mineral) }
    var name: String { figure.title }
    var next: Guardian? { level < Self.all.count ? Self.all[level] : nil }

    /// What it is like across the board, in a line.
    var manner: String {
        switch level {
        case 1: String(localized: "Avança peons sense mirar enrere. Es deixa peces.")
        case 2: String(localized: "Menja tot el que pot, encara que li surti car.")
        case 3: String(localized: "Salta amb els cavalls i de vegades s'hi perd.")
        case 4: String(localized: "Pacient. Espera la forquilla.")
        case 5: String(localized: "Obre diagonals i hi apunta.")
        case 6: String(localized: "Joc net: surt, enroca i no s'arrisca.")
        case 7: String(localized: "Canvia peces i t'espera al final.")
        case 8: String(localized: "Pren les columnes obertes i no les deixa.")
        case 9: String(localized: "Treu la dama aviat i va a per tu.")
        case 10: String(localized: "Si veu el teu rei, sacrifica.")
        case 11: String(localized: "No regala res.")
        default: String(localized: "Juga a fons. Porta la teva millor partida.")
        }
    }

    static func == (a: Guardian, b: Guardian) -> Bool { a.mineral == b.mineral }

    static let all: [Guardian] = {
        // Softest to hardest, two of each piece.
        let stones: [(Mineral, PieceKind)] = [
            (.lapis, .pawn), (.obsidian, .pawn), (.opal, .knight), (.jade, .knight), (.citrine, .bishop), (.rose, .bishop),
            (.amethyst, .rook), (.emerald, .rook), (.aquamarine, .queen), (.topaz, .queen), (.sapphire, .king), (.ruby, .king),
        ]
        let strength: [(Int, Int, Double, Double, Double)] = [
            (2_000, 12, 0.24, 0.30, 0.35), (3_000, 12, 0.19, 0.23, 0.50), (4_000, 10, 0.14, 0.17, 0.65), (6_000, 10, 0.105, 0.12, 0.80),
            (8_000, 8, 0.080, 0.080, 0.90), (12_000, 6, 0.058, 0.050, 0.95), (20_000, 5, 0.042, 0.030, 1), (35_000, 4, 0.029, 0.016, 1),
            (60_000, 4, 0.019, 0.008, 1), (130_000, 3, 0.011, 0.002, 1), (300_000, 2, 0.005, 0, 1), (900_000, 1, 0.001, 0, 1),
        ]
        return zip(stones, strength).enumerated().map { i, pair in
            let ((mineral, piece), (nodes, lines, softness, slip, sight)) = pair
            return Guardian(mineral: mineral, piece: piece, level: i + 1, nodes: nodes, lines: lines, softness: softness, slip: slip, sight: sight)
        }
    }()

    static func with(_ id: String) -> Guardian? { all.first { $0.id == id } }

    // MARK: Choosing a move

    /// `lines` is what the engine found; `previous` the move just played against it.
    func choose(in position: Position, lines found: [EngineLine], previous: Move?, using rng: inout some RandomNumberGenerator) -> Move? {
        let legal = position.legalMoves().filter { $0.promotion == nil || $0.promotion == .queen }
        guard !legal.isEmpty else { return nil }
        func chance(_ p: Double) -> Bool { Double.random(in: 0..<1, using: &rng) < p }

        if let mate = legal.first(where: { position.applying($0).isCheckmate }), chance(sight) { return mate }

        if chance(slip) {
            // Even without looking, most people take back what has just been taken.
            if let previous, let back = legal.filter({ $0.to == previous.to }).min(by: { worth(position, $0.from) < worth(position, $1.from) }), chance(0.65) {
                return back
            }
            // A mistake that takes a move to punish is human; leaving the queen to a pawn is not, past the first two.
            let sane = level <= 2 ? legal : legal.filter { !hangs($0, in: position) }
            let from = sane.isEmpty ? legal : sane
            let weights = from.map { 1 + (position.piece(at: $0.to) != nil ? 1.6 : 0) + taste($0, in: position) * 20 }
            return Self.pick(from, weights: weights, using: &rng)
        }

        let usable = found.compactMap { line in line.pv.first.map { (move: $0, score: line.score) } }.filter { position.isLegal($0.move) }
        guard let top = usable.first else { return Self.pick(legal, weights: legal.map { _ in 1 }, using: &rng) }
        // A mate it can see all the way is not left to chance by the stronger ones.
        if case .mate(let n) = top.score, n > 0, level >= 7 { return top.move }
        let best = ExpectedPoints.of(top.score, rating: nil)
        let weights = usable.map { exp((ExpectedPoints.of($0.score, rating: nil) - best + taste($0.move, in: position)) / softness) }
        return Self.pick(usable.map(\.move), weights: weights, using: &rng)
    }

    /// What this one likes, as a small bonus in expected points.
    func taste(_ m: Move, in position: Position) -> Double {
        guard let mover = position.piece(at: m.from) else { return 0 }
        let taken = position.piece(at: m.to)
        let castles = mover.kind == .king && abs(m.to % 8 - m.from % 8) == 2
        var bonus = 0.0
        if position.fullmoveNumber <= 4, Self.openings[piece]?.contains(m.uci) == true { bonus += 0.08 }
        switch piece {
        case .pawn: bonus += level == 2 ? (taken != nil ? 0.07 : 0) : (mover.kind == .pawn ? 0.04 : 0)
        case .knight: bonus += mover.kind == .knight ? 0.035 : 0
        case .bishop: bonus += mover.kind == .bishop ? 0.025 : (castles && level == 6 ? 0.06 : 0)
        case .rook: bonus += taken.map { Self.value($0.kind) >= Self.value(mover.kind) ? 0.03 : 0 } ?? (mover.kind == .rook ? 0.012 : 0)
        case .queen: bonus += (mover.kind == .queen ? 0.02 : 0) + (position.applying(m).inCheck ? 0.03 : 0)
        case .king: bonus += castles ? 0.03 : 0
        }
        return bonus
    }

    /// Puts a piece where it is simply lost: taken by something cheaper, or with nothing to answer for it.
    func hangs(_ m: Move, in position: Position) -> Bool {
        let mine = worth(position, m.from), got = worth(position, m.to)
        guard mine > 1 else { return false }
        let after = position.applying(m)
        let takers = after.attackers(of: m.to, by: after.side)
        guard let cheapest = takers.map({ worth(after, $0) }).min() else { return false }
        if mine - got >= 2 && cheapest < mine { return true }
        return mine - got >= 2 && after.attackers(of: m.to, by: position.side).isEmpty
    }

    private static let openings: [PieceKind: Set<String>] = [
        .pawn: ["a2a4", "h2h4", "e2e4", "d2d4", "h7h5", "a7a5", "e7e5", "d7d5"],
        .knight: ["g1f3", "b1c3", "g8f6", "b8c6"],
        .bishop: ["e2e4", "g2g3", "b2b3", "f1c4", "f1g2", "e7e5", "g7g6", "f8g7", "f8c5"],
        .rook: ["d2d4", "c2c3", "c7c6", "e7e6", "d7d5"],
        .queen: ["e2e4", "d1h5", "d1f3", "e7e5", "d8h4", "d8f6"],
        .king: ["e2e4", "d2d4", "c2c4", "g1f3", "e7e5", "c7c5", "d7d5", "g8f6"],
    ]

    private func worth(_ position: Position, _ s: Square) -> Int { position.piece(at: s).map { Self.value($0.kind) } ?? 0 }
    static func value(_ kind: PieceKind) -> Int { [1, 3, 3, 5, 9, 100][Int(kind.rawValue)] }

    private static func pick(_ moves: [Move], weights: [Double], using rng: inout some RandomNumberGenerator) -> Move? {
        var left = Double.random(in: 0..<max(weights.reduce(0, +), .leastNonzeroMagnitude), using: &rng)
        for (move, weight) in zip(moves, weights) {
            left -= weight
            if left < 0 { return move }
        }
        return moves.last
    }

    /// Asks the engine and answers as this guardian would. Nil if the position is over, or the engine could not
    /// think (out of memory, say): a guardian never moves blind in its place.
    func reply(to position: Position, previous: Move?) async -> Move? {
        guard let found = try? await Engine.shared.analyse(startFEN: position.fen, moves: [], multiPV: lines, nodes: Engine.budget(nodes),
                                                           movetimeMs: 4_000, searchMoves: nil, onUpdate: nil), !found.isEmpty else { return nil }
        var rng = SystemRandomNumberGenerator()
        return choose(in: position, lines: found, previous: previous, using: &rng)
    }
}

extension String {
    /// A guardian's name begins with its article: inside a sentence it loses the capital.
    var midSentence: String { ["El ", "La ", "L'", "The "].contains { hasPrefix($0) } ? prefix(1).lowercased() + dropFirst() : self }
}

/// A game against a guardian, small enough to keep between launches.
struct GuardianGame: Codable, Equatable {
    var guardian: String
    var side: Side
    var moves: [String] = []
    /// Hints asked, moves taken back and the evaluation bar switched on.
    var helps = 0
    /// Who gave up.
    var resigned: Side?
    /// Whose clock ran out.
    var flagged: Side?
    var started = Date()

    enum Outcome: Equatable {
        case checkmate(winner: Side), stalemate, repetition, fiftyMoves, insufficientMaterial, resigned(winner: Side), timeout(winner: Side)
        var winner: Side? {
            switch self {
            case .checkmate(let w), .resigned(let w), .timeout(let w): w
            default: nil
            }
        }
    }

    /// Every position from the first, with the moves that led to each.
    var replay: (positions: [Position], moves: [Move]) {
        var positions = [Position.start], played: [Move] = []
        for uci in moves {
            guard let m = positions[positions.count - 1].move(uci: uci) else { break }
            positions.append(positions[positions.count - 1].applying(m))
            played.append(m)
        }
        return (positions, played)
    }

    var outcome: Outcome? {
        if let resigned { return .resigned(winner: resigned.opposite) }
        let positions = replay.positions, now = positions[positions.count - 1]
        // Out of time against a bare king, or one that can't mate, is a draw.
        if let flagged { return Self.canMate(flagged.opposite, in: now) ? .timeout(winner: flagged.opposite) : .insufficientMaterial }
        if now.isCheckmate { return .checkmate(winner: now.side.opposite) }
        if now.isStalemate { return .stalemate }
        if now.hasInsufficientMaterial { return .insufficientMaterial }
        if now.halfmoveClock >= 100 { return .fiftyMoves }
        if positions.filter({ $0.epd == now.epd }).count >= 3 { return .repetition }
        return nil
    }

    /// Takes back your last move, and the answer to it if there was one.
    mutating func takeBack() {
        let positions = replay.positions
        guard let last = positions.indices.dropLast().reversed().first(where: { positions[$0].side == side }) else { return }
        moves.removeLast(moves.count - last)
        helps += 1
        resigned = nil
    }

    private static func canMate(_ side: Side, in position: Position) -> Bool {
        let own = (0..<64).compactMap { position.piece(at: $0) }.filter { $0.side == side && $0.kind != .king }
        return own.count > 1 || own.contains { [.pawn, .rook, .queen].contains($0.kind) }
    }

    /// What a win is worth: three gems alone, two with a little help, one with a lot.
    var stars: Int { helps == 0 ? 3 : helps <= 3 ? 2 : 1 }
    var won: Bool { outcome?.winner == side }

    /// Material taken by each side, most valuable first.
    var captured: (byWhite: [PieceKind], byBlack: [PieceKind]) {
        let (positions, played) = replay
        var white: [PieceKind] = [], black: [PieceKind] = []
        for (i, m) in played.enumerated() {
            let before = positions[i]
            var taken = before.piece(at: m.to)?.kind
            if taken == nil, before.piece(at: m.from)?.kind == .pawn, m.from % 8 != m.to % 8 { taken = .pawn }
            guard let taken else { continue }
            if before.side == .white { white.append(taken) } else { black.append(taken) }
        }
        let order = { (a: PieceKind, b: PieceKind) in Guardian.value(a) > Guardian.value(b) }
        return (white.sorted(by: order), black.sorted(by: order))
    }

    /// The finished game as the library keeps it, so it can be reviewed like any other.
    func record(you: String, rival: String, mine: Side?) -> ImportedGame? {
        guard let outcome, !moves.isEmpty else { return nil }
        let (positions, played) = replay
        let result = outcome.winner.map { $0 == .white ? "1-0" : "0-1" } ?? "1/2-1/2"
        let white = side == .white ? you : rival, black = side == .white ? rival : you
        var text = ""
        for (i, m) in played.enumerated() {
            if i % 2 == 0 { text += "\(i / 2 + 1). " }
            text += positions[i].san(m) + " "
        }
        let day = DateFormatter()
        day.locale = Locale(identifier: "en_US_POSIX")
        day.dateFormat = "yyyy.MM.dd"
        let pgn = """
        [Event "Scachs"]
        [Date "\(day.string(from: started))"]
        [White "\(white)"]
        [Black "\(black)"]
        [Result "\(result)"]

        \(text)\(result)
        """
        let termination: Termination = switch outcome {
        case .checkmate: .checkmate
        case .resigned: .resignation
        case .timeout: .timeout
        case .stalemate: .stalemate
        case .repetition: .repetition
        case .fiftyMoves: .fiftyMoves
        case .insufficientMaterial: .insufficientMaterial
        }
        return ImportedGame(id: "guardian-\(Int(started.timeIntervalSince1970 * 1000))", source: .guardian, white: white, black: black,
                            mySide: mine, result: result, termination: termination, timeClass: .unknown, date: started, pgn: pgn)
    }

    // MARK: The one under way

    private static let key = "guardianGame"
    static var unfinished: GuardianGame? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(GuardianGame.self, from: $0) }
    }
    func keep() {
        // Two on one phone are never kept, and nothing here may throw away a game against someone else.
        guard !guardian.isEmpty else { return }
        if outcome == nil, !moves.isEmpty { UserDefaults.standard.set(try? JSONEncoder().encode(self), forKey: Self.key) }
        else if Self.unfinished?.guardian == guardian { UserDefaults.standard.removeObject(forKey: Self.key) }
    }
}
