import Foundation

/// What the statistics need from a game's moves, read once and kept: thousands of games are too many to replay each time.
struct GameFacts: Codable, Sendable {
    var standard = false
    var plies = 0
    var first: String?
    var opening: String?
    /// For White and Black: captures and checks among their first 15 moves, how many moves that was, and an early castle.
    var sharp = [0, 0], own = [0, 0]
    var castled = [false, false]

    init(pgn text: String, openings: Openings) {
        guard let pgn = PGN.parse(text).first, pgn.hasStandardStart else { return }
        standard = true
        plies = pgn.moves.count
        first = pgn.moves.first?.move.uci
        opening = openings.name(start: .start, moves: pgn.moves.map(\.move))?.name
        for side in 0...1 {
            let mine = pgn.moves.enumerated().filter { $0.offset % 2 == side }.map(\.element.san)
            let opened = mine.prefix(15)
            own[side] = opened.count
            sharp[side] = opened.filter { $0.contains("x") || $0.contains("+") }.count
            castled[side] = mine.prefix(10).contains { $0.hasPrefix("O-O") }
        }
    }
}

final class FactsCache: @unchecked Sendable {
    static let shared = FactsCache()
    private let lock = NSLock()
    private var facts: [String: GameFacts] = [:]
    private var changed = false
    private let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?.appending(path: "Games/facts.json")

    private init() {
        guard let url, let data = try? Data(contentsOf: url), let kept = try? JSONDecoder().decode([String: GameFacts].self, from: data) else { return }
        facts = kept
    }

    func of(_ game: ImportedGame, openings: Openings) -> GameFacts {
        // The length tells apart a game that was fetched again with more in it.
        let key = "\(game.id)#\(game.pgn.utf8.count)"
        if let hit = lock.withLock({ facts[key] }) { return hit }
        let read = GameFacts(pgn: game.pgn, openings: openings)
        lock.withLock { facts[key] = read; changed = true }
        return read
    }

    func keep() {
        let snapshot: [String: GameFacts]? = lock.withLock {
            defer { changed = false }
            return changed ? facts : nil
        }
        guard let url, let snapshot, let data = try? JSONEncoder().encode(snapshot) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }
}
