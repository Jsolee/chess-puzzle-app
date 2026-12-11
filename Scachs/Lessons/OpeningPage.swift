import SwiftUI

/// A named line of the book with its moves (Resources/opening_lines.tsv, from tools/build_openings.py).
struct OpeningLine: Identifiable, Hashable, Sendable {
    let eco: String
    let name: String
    let moves: [String]
    var id: String { moves.joined(separator: " ") }
    var family: String { Repertoire.family(name) }

    static let all: [OpeningLine] = {
        guard let url = Bundle.main.url(forResource: "opening_lines", withExtension: "tsv"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return text.split(separator: "\n").compactMap { row in
            let f = row.split(separator: "\t")
            return f.count == 3 ? OpeningLine(eco: String(f[0]), name: String(f[1]), moves: f[2].split(separator: " ").map(String.init)) : nil
        }
    }()

    /// The line that names this: the shortest one called exactly so, or the family's.
    static func named(_ name: String) -> OpeningLine? {
        all.filter { $0.name == name }.min { $0.moves.count < $1.moves.count }
            ?? all.filter { $0.family == Repertoire.family(name) }.min { $0.moves.count < $1.moves.count }
    }

    /// The name of the position after these moves, or of the last named one on the way.
    static func name(after moves: [String]) -> OpeningLine? {
        all.filter { $0.moves.count <= moves.count && moves.starts(with: $0.moves) }.max { $0.moves.count < $1.moves.count }
    }

    /// What the book plays next, the move with most theory behind it first, and what each leads to.
    static func continuations(after moves: [String]) -> [(move: String, name: String, lines: Int)] {
        var found: [String: (shortest: OpeningLine, lines: Int)] = [:]
        for line in all where line.moves.count > moves.count && line.moves.starts(with: moves) {
            let next = line.moves[moves.count]
            let sofar = found[next]
            let shortest = sofar.map { $0.shortest.moves.count <= line.moves.count ? $0.shortest : line } ?? line
            found[next] = (shortest, (sofar?.lines ?? 0) + 1)
        }
        return found.map { (move: $0.key, name: $0.value.shortest.name, lines: $0.value.lines) }.sorted { ($0.lines, $1.move) > ($1.lines, $0.move) }
    }
}

/// Which opening to show.
struct OpeningRef: Identifiable, Hashable {
    let name: String
    /// The colour you had, where it comes from one of your games.
    var side: Side?
    var id: String { name }
}

/// Any opening of the book, on a board: its moves one by one, what can be played from each position, its variations,
/// how it has gone for you, and its lesson if it has one.
struct OpeningPage: View {
    let opening: OpeningRef
    @State private var line: [String] = []
    @State private var ply = 0
    @State private var board = BoardModel()
    @State private var lesson: LessonMeta?
    @State private var learning: LessonMeta?
    @State private var record: OpeningRecord?

    private var family: String { Repertoire.family(opening.name) }
    private var shown: [String] { Array(line.prefix(ply)) }

    var body: some View {
        let here = OpeningLine.name(after: shown)
        VStack(spacing: 0) {
            VStack(spacing: 2) {
                Text(verbatim: OpeningNames.local(here?.name ?? opening.name)).font(Theme.title(20)).foregroundStyle(Theme.tin)
                    .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.7)
                Text(verbatim: here?.eco ?? " ").font(Theme.text(13)).foregroundStyle(Theme.muted)
            }
            // One height for any name, so the board stays put as the name changes.
            .frame(height: 70)
            .padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 4)
            BoardView(board)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 12)
            moves
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let lesson {
                        Button { learning = lesson } label: { Label("Aprèn-la a fons", systemImage: "book.fill") }.buttonStyle(.plaque)
                    }
                    next
                    if let record, record.games > 0 { yours(record) }
                    variations
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
            }
        }
        .fieldBackground()
        .fullScreenCover(item: $learning) { LessonRunnerView(meta: $0).laidOver() }
        .task { await load() }
    }

    private func load() async {
        guard line.isEmpty, let found = OpeningLine.named(opening.name) else { return }
        line = found.moves
        let entry = OpeningEntry.teaching(opening.name, in: OpeningEntry.all)
        // Your colour in the game it came from; else the one the lesson teaches; else whoever moves last to name the family.
        board.orientation = opening.side ?? entry?.side ?? ((OpeningLine.named(family) ?? found).moves.count % 2 == 0 ? .black : .white)
        board.onMove = { play($0.uci) }
        board.interactive = true
        ply = found.moves.count
        show(ply, animated: false)
        let name = family
        lesson = entry?.meta
        // The two pawn games are catch-alls, and their totals say nothing about this one.
        guard !name.hasSuffix("Pawn Game") else { return }
        let games = GameLibrary.shared.games, side = board.orientation
        record = await Task.detached(priority: .userInitiated) { Repertoire.records(games: games, side: side).first { $0.name == name } }.value
    }

    private func position(_ at: Int) -> Position {
        line.prefix(at).reduce(into: Position.start) { p, uci in
            if let m = p.move(uci: uci) { p = p.applying(m) }
        }
    }

    private func show(_ at: Int, animated: Bool = true) {
        board.set(position(at), animated: animated)
        board.lastMove = at > 0 ? position(at - 1).move(uci: line[at - 1]) : nil
    }

    private func go(_ to: Int) {
        let to = min(max(to, 0), line.count)
        guard to != ply else { return }
        if to == ply + 1, let m = board.position.move(uci: line[ply]) { board.play(m) } else { show(to) }
        ply = to
        board.interactive = true
        Haptics.select()
    }

    /// A move from here, from the list or on the board: the line follows it as far as the book goes.
    private func play(_ uci: String) {
        let prefix = shown + [uci]
        if ply < line.count, line[ply] == uci { go(ply + 1); return }
        guard let m = board.position.move(uci: uci), board.position.isLegal(m) else { return }
        board.play(m)
        line = prefix
        ply = prefix.count
        board.interactive = true
        Haptics.select()
    }

    private var moves: some View {
        var position = Position.start, sans: [String] = []
        for uci in line {
            guard let m = position.move(uci: uci) else { break }
            sans.append(position.san(m)); position = position.applying(m)
        }
        return HStack(spacing: 4) {
            step("chevron.left", "Jugada anterior", enabled: ply > 0) { go(ply - 1) }
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 2) {
                        ForEach(sans.indices, id: \.self) { i in
                            Button { go(i + 1) } label: {
                                HStack(spacing: 3) {
                                    if i % 2 == 0 { Text(verbatim: "\(i / 2 + 1).").font(Theme.text(13)).foregroundStyle(Theme.muted) }
                                    SANText(san: sans[i], size: 15).foregroundStyle(i < ply ? Theme.tin : Theme.muted)
                                }
                                .padding(.horizontal, 8).frame(minHeight: 40)
                                .background(Capsule().fill(.white.opacity(i + 1 == ply ? 0.17 : 0)))
                            }
                            .buttonStyle(.plain).id(i + 1)
                        }
                    }
                }
                .onChange(of: ply) { _, p in withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(max(p, 1), anchor: .center) } }
            }
            step("chevron.right", "Jugada següent", enabled: ply < line.count) { go(ply + 1) }
        }
        .padding(.horizontal, 8).padding(.top, 6)
    }

    private func step(_ icon: String, _ label: LocalizedStringKey, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 18, weight: .semibold)).foregroundStyle(enabled ? Theme.tin : Theme.muted.opacity(0.5))
                .frame(width: 44, height: 44)
        }
        .disabled(!enabled)
        .accessibilityLabel(label)
    }

    @ViewBuilder private var next: some View {
        let found = Array(OpeningLine.continuations(after: shown).prefix(6))
        if !found.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                SectionTitle("Des d'aquí")
                VStack(spacing: 0) {
                    ForEach(found, id: \.move) { c in
                        Button { play(c.move) } label: {
                            HStack(spacing: 10) {
                                if let m = board.position.move(uci: c.move) {
                                    SANText(san: board.position.san(m), size: 17).foregroundStyle(Theme.gold).frame(width: 58, alignment: .leading)
                                }
                                Text(verbatim: OpeningNames.local(c.name)).font(Theme.text(14)).foregroundStyle(Theme.tin).lineLimit(2).multilineTextAlignment(.leading)
                                Spacer(minLength: 4)
                                Manicule()
                            }
                            .frame(minHeight: 48).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 14).glassCard()
            }
        }
    }

    private func yours(_ record: OpeningRecord) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle("A les teves partides")
            Text("Partides: \(record.games). Guanyades: \(record.wins). Taules: \(record.draws). Perdudes: \(record.losses).")
                .font(Theme.text(15)).foregroundStyle(Theme.tin)
                .frame(maxWidth: .infinity, alignment: .leading).padding(14).glassCard()
        }
    }

    @ViewBuilder private var variations: some View {
        // One row per named variation, by its shortest line.
        let branch = family.hasSuffix("Pawn Game") && opening.name.contains(":") ? String(opening.name.split(separator: ",")[0]) : nil
        let lines = Dictionary(grouping: OpeningLine.all.filter { line in branch.map { line.name.hasPrefix($0) } ?? (line.family == family && line.name.contains(":")) }) {
            branch == nil ? String($0.name.split(separator: ",")[0]) : $0.name
        }
            .compactMap { _, same in same.min { $0.moves.count < $1.moves.count } }
            .sorted { ($0.moves.count, $0.name) < ($1.moves.count, $1.name) }
        if !lines.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                SectionTitle("Variants")
                LazyVStack(spacing: 0) {
                    ForEach(lines) { variation in
                        Button {
                            line = variation.moves
                            ply = variation.moves.count
                            show(ply)
                            board.interactive = true
                        } label: {
                            HStack {
                                Text(verbatim: short(variation.name)).font(Theme.text(15)).foregroundStyle(Theme.tin).multilineTextAlignment(.leading)
                                Spacer(minLength: 8)
                                Text(verbatim: variation.eco).font(Theme.text(12)).foregroundStyle(Theme.muted)
                            }
                            .frame(minHeight: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 14).glassCard()
            }
        }
    }

    /// The variation without the family's name in front.
    private func short(_ name: String) -> String {
        let local = OpeningNames.local(name)
        guard let colon = local.firstIndex(of: ":") else { return local }
        let rest = local[local.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        return rest.prefix(1).uppercased() + rest.dropFirst()
    }
}

/// Every opening of the book, by name.
struct OpeningIndexView: View {
    @State private var search = ""
    @State private var open: OpeningRef?
    @State private var families: [(name: String, main: OpeningLine, lines: Int)] = []

    var body: some View {
        let shown = search.isEmpty ? families
            : families.filter { OpeningNames.local($0.name).localizedStandardContains(search) || $0.name.localizedStandardContains(search) }
        VStack(spacing: 0) {
            TextField("Busca una obertura", text: $search)
                .font(Theme.text(17)).foregroundStyle(Theme.tin).autocorrectionDisabled()
                .padding(.horizontal, 14).frame(minHeight: 48).glassCard(radius: 16)
                .padding(.horizontal, 16).padding(.top, 22).padding(.bottom, 8)
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(shown, id: \.name) { family in
                        Button { open = OpeningRef(name: family.main.name) } label: {
                            HStack(spacing: 12) {
                                MiniBoard(fen: fen(family.main.moves), orientation: family.main.moves.count % 2 == 0 ? .black : .white).frame(width: 56, height: 56)
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(verbatim: OpeningNames.local(family.name)).font(Theme.text(16, .semibold)).foregroundStyle(Theme.tin).multilineTextAlignment(.leading)
                                    Text(verbatim: family.main.eco).font(Theme.text(13)).foregroundStyle(Theme.muted)
                                }
                                Spacer(minLength: 4)
                                Manicule()
                            }
                            .padding(.vertical, 8).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
            }
        }
        .fieldBackground()
        .sheet(item: $open) { OpeningPage(opening: $0).presentationDragIndicator(.visible) }
        .task {
            families = Dictionary(grouping: OpeningLine.all, by: \.family).compactMap { name, lines in
                lines.min { $0.moves.count < $1.moves.count }.map { (name: name, main: $0, lines: lines.count) }
            }
            .sorted { ($0.lines, $1.name) > ($1.lines, $0.name) }
        }
    }

    private func fen(_ moves: [String]) -> String {
        moves.reduce(into: Position.start) { p, uci in
            if let m = p.move(uci: uci) { p = p.applying(m) }
        }.fen
    }
}
