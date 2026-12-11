import SwiftUI

/// Three things to do each week, Monday to Sunday. Each one done is a stone of the month's gem; all three, a find more.
struct Mission: Identifiable, Equatable, Sendable {
    enum Kind: String, CaseIterable, Sendable {
        case puzzles, daily, guardians, online, analysis, rush, lessons, openings, coordinates

        var goal: Int {
            switch self {
            case .puzzles: 30
            case .daily: 4
            case .guardians: 2
            case .online: 3
            case .analysis: 3
            case .rush: 12
            case .lessons: 2
            case .openings: 5
            case .coordinates: 15
            }
        }
        var icon: String {
            switch self {
            case .puzzles, .daily: "icon-puzzle"
            case .guardians: "icon-players"
            case .online: "icon-trophy"
            case .analysis: "icon-target"
            case .rush: "icon-hourglass"
            case .lessons: "icon-book"
            case .openings: "icon-openings"
            case .coordinates: "icon-board"
            }
        }
        var title: String {
            switch self {
            case .puzzles: String(localized: "Resol \(goal) puzzles")
            case .daily: String(localized: "Fes el puzzle del dia \(goal) dies")
            case .guardians: String(localized: "Guanya \(goal) partides als guardians")
            case .online: String(localized: "Guanya \(goal) partides a chess.com o Lichess")
            case .analysis: String(localized: "Repassa partides \(goal) dies")
            case .rush: String(localized: "Arriba a \(goal) al contrarellotge")
            case .lessons: String(localized: "Fes \(goal) lliçons")
            case .openings: String(localized: "Practica \(goal) obertures de memòria")
            case .coordinates: String(localized: "Arriba a \(goal) a coordenades")
            }
        }
    }

    let kind: Kind
    var id: String { kind.rawValue }

    /// Weeks counted from a Monday, so each starts on one.
    static func week(of date: Date) -> Int { (PuzzleStore.dayNumber(date) - 1) / 7 }
    static func daysLeft(in date: Date) -> Int { 7 - (PuzzleStore.dayNumber(date) - 1) % 7 }

    /// The same three all week for everyone: something with puzzles first, then two others. `online` only with an account linked.
    static func of(week: Int, online: Bool) -> [Mission] {
        let first: Kind = week % 2 == 0 ? .puzzles : .daily
        let rest = Kind.allCases.filter { $0 != .puzzles && $0 != .daily && (online || $0 != .online) }
        let a = (week * 5 + 1) % rest.count
        let b = (a + 1 + week % (rest.count - 1)) % rest.count
        return [Mission(kind: first), Mission(kind: rest[a]), Mission(kind: rest[b])]
    }
}
