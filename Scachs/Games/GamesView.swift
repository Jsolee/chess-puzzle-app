import SwiftUI

struct GamesView: View {
    private var library: GameLibrary { .shared }
    @Bindable private var share = ShareCenter.shared
    @State private var showStats = false
    @State private var statsPage = StatsView.Page.summary
    @State private var filter = Filter.all
    private enum Filter: Hashable { case all, won, lost }
    @Environment(\.scenePhase) private var scenePhase
    /// Decided once, not from the live text: otherwise the first typed letter swaps out the field being typed in.
    @State private var started = !GameLibrary.shared.chessComUsername.isEmpty || !GameLibrary.shared.lichessUsername.isEmpty

    var body: some View {
        NavigationStack {
            Group {
                if library.games.isEmpty && !started { emptyState } else { list }
            }
            .fieldBackground()
            .headlineBar("Partides")
            .navigationDestination(for: ImportedGame.self) { ReviewView(game: $0) }
            .sheet(isPresented: $share.addingGame) { AddGameSheet() }
            .navigationDestination(isPresented: $showStats) { StatsView(page: statsPage).pushed() }
            #if DEBUG
            .onAppear {
                if ScreenshotScene.is("atlas") { statsPage = .openings; showStats = true }
                if ScreenshotScene.is("stats") { showStats = true }
            }
            #endif
            .sheet(isPresented: $share.editingAccounts, onDismiss: { Task { await bring() } }) { AccountsSheet() }
            .task { await bring() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { Task { await bring() } }
            }
            .onChange(of: library.games.isEmpty) { _, empty in if !empty { started = true } }
        }
    }

    /// The latest games first, and then, if it hasn't all come yet, everything before them.
    private func bring() async {
        await library.refreshIfStale()
        // On its own task: leaving the tab or opening a game mustn't cut it off.
        Task { await library.importHistory() }
    }

    private var emptyState: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Crystal(stone: .sapphire, state: .started).frame(height: 150).frame(maxWidth: .infinity)
                Text("Porta aquí les teves partides de chess.com o de Lichess. Stockfish les analitza al teu iPhone, sense connexió.")
                    .font(Theme.text(18)).foregroundStyle(Theme.tin.opacity(0.88)).fixedSize(horizontal: false, vertical: true)
                AccountFields().padding(.top, 10)
                Button { started = true; Task { await library.refresh(); Task { await library.importHistory() } } } label: {
                    Text("Porta les partides")
                }
                .buttonStyle(.plaque)
                .disabled(!library.hasAccounts)
                .padding(.top, 6)
                Button { share.addingGame = true } label: {
                    Text("O enganxa un PGN o un enllaç").font(Theme.text(17, .semibold)).foregroundStyle(Theme.gold).frame(minHeight: 44)
                }
            }
            .padding(20)
        }
    }

    private var list: some View {
        List {
            AnalysisStreakCard()
                .listRowBackground(Color.clear).listRowSeparator(.hidden).listRowInsets(.init(top: 8, leading: 14, bottom: 0, trailing: 14))
            Button { statsPage = .summary; showStats = true } label: {
                HStack(spacing: 12) {
                    Image(uiImage: PieceImage.load("icon-openings")).resizable().scaledToFit().frame(width: 46, height: 46).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Les teves estadístiques").font(Theme.text(15, .semibold)).foregroundStyle(Theme.tin)
                        Text("\(library.games.count) partides: puntuació, obertures i més").font(Theme.text(13)).foregroundStyle(Theme.muted).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    Spacer()
                    Manicule()
                }
                .panel(padding: 10).contentShape(Rectangle())
            }
            .buttonStyle(.card)
            .listRowBackground(Color.clear).listRowSeparator(.hidden).listRowInsets(.init(top: 8, leading: 14, bottom: 0, trailing: 14))
            if let coming = library.importing {
                HStack(spacing: 10) {
                    ProgressView().tint(Theme.gold)
                    Text(coming.source == .chessCom ? "Portant tot l'historial de chess.com: \(coming.games) partides" : "Portant tot l'historial de Lichess: \(coming.games) partides")
                        .font(Theme.text(14)).foregroundStyle(Theme.quiet)
                }
                .listRowBackground(Color.clear).listRowSeparator(.hidden)
            } else if let error = library.historyError {
                Button { Task { await library.importHistory() } } label: {
                    Text(verbatim: "\(error.errorDescription ?? "") · \(String(localized: "Torna-ho a provar"))").font(Theme.text(14)).foregroundStyle(Theme.gold).frame(minHeight: 44)
                }
                .listRowBackground(Color.clear).listRowSeparator(.hidden)
            }
            SectionPicker(items: [("Totes", Filter.all), ("Guanyades", .won), ("Perdudes", .lost)], selection: $filter)
                .listRowBackground(Color.clear).listRowSeparator(.hidden).listRowInsets(.init(top: 12, leading: 14, bottom: 4, trailing: 14))
            if !library.refreshErrors.isEmpty {
                // Says which account failed and opens the place to fix it, instead of a loose red line.
                Button { share.editingAccounts = true } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "exclamationmark.circle").foregroundStyle(Theme.warn)
                        Text(verbatim: library.refreshErrors.map { "\($0.key == .chessCom ? "chess.com" : "Lichess"): \($0.value.errorDescription ?? "")" }.sorted().joined(separator: " · "))
                            .foregroundStyle(Theme.tin).lineLimit(2)
                        Spacer(minLength: 8)
                        Text("Revisa-ho").foregroundStyle(Theme.gold)
                    }
                    .font(Theme.text(15)).frame(minHeight: 44).contentShape(Rectangle())
                    .panel(Theme.warn.opacity(0.14), padding: 10)
                }
                .buttonStyle(.card)
                .listRowBackground(Color.clear).listRowSeparator(.hidden).listRowInsets(.init(top: 4, leading: 14, bottom: 4, trailing: 14))
            }
            ForEach(library.games.filter { filter == .all || GameRow.won($0) == (filter == .won) }) { game in
                NavigationLink(value: game) { GameRow(game: game) }
                    .listRowBackground(Color.clear.glassCard(tint: GameRow.won(game) == true ? Theme.good : GameRow.won(game) == false ? Theme.warn : .white)
                        .padding(.vertical, 4).padding(.horizontal, 14))
                    .listRowSeparator(.hidden)
                    .listRowInsets(.init(top: 4, leading: 24, bottom: 4, trailing: 24))
                    .swipeActions { Button("Esborra", role: .destructive) { library.delete(game) } }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .refreshable { await library.refresh() }
        .overlay {
            if library.isRefreshing && library.games.isEmpty { ProgressView().tint(Theme.gold) }
            else if library.games.isEmpty && library.refreshErrors.isEmpty {
                Text("Encara no hi ha partides. Afegeix-ne amb el botó +.").font(Theme.text(16)).foregroundStyle(Theme.quiet).multilineTextAlignment(.center).padding(32)
            }
        }
    }
}

/// What a row shows of a game besides its headers: where it ended and what was opened. Read once, off the main thread.
@MainActor private enum Glance {
    struct Value { let fen: String; let opening: String? }
    static var cache: [String: Value] = [:]

    static func read(_ game: ImportedGame) async -> Value {
        if let hit = cache[game.id] { return hit }
        let pgn = game.pgn
        let value = await Task.detached(priority: .utility) { () -> Value in
            guard let g = PGN.parse(pgn).first else { return Value(fen: Position.start.fen, opening: nil) }
            let start = g.startFEN.flatMap(Position.init(fen:)) ?? .start
            let end = g.moves.reduce(start) { $0.applying($1.move) }
            let name = Openings.shared.name(start: start, moves: g.moves.map(\.move))?.name
            return Value(fen: end.fen, opening: name.map { OpeningNames.local(Repertoire.family($0)) })
        }.value
        cache[game.id] = value
        return value
    }
}

/// One line per game: where it ended, who, how it ended and how well.
struct GameRow: View {
    let game: ImportedGame
    private var side: Side { game.mySide ?? .white }
    private var opponent: String { side == .white ? game.black : game.white }
    private var opponentRating: Int? { side == .white ? game.blackRating : game.whiteRating }
    private var outcome: (label: LocalizedStringKey, color: Color) {
        switch (game.result, side) {
        case ("1-0", .white), ("0-1", .black): return ("Guanyada", Theme.good)
        case ("1/2-1/2", _): return ("Taules", Theme.muted)
        case ("*", _): return ("Sense acabar", Theme.muted)
        default: return ("Perduda", Theme.warn)
        }
    }
    /// Won, lost, or neither (a draw or unfinished game is in neither filter).
    static func won(_ game: ImportedGame) -> Bool? {
        switch (game.result, game.mySide ?? .white) {
        case ("1-0", .white), ("0-1", .black): return true
        case ("1-0", .black), ("0-1", .white): return false
        default: return nil
        }
    }
    private var siteAccuracy: Double? { side == .white ? game.whiteAccuracy : game.blackAccuracy }
    @State private var glance: Glance.Value?

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Group {
                if let glance { MiniBoard(fen: glance.fen, orientation: side) } else { Theme.fieldDeep }
            }
            .frame(width: 56, height: 56)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(verbatim: opponent).font(Theme.text(17, .semibold)).foregroundStyle(Theme.tin).lineLimit(1)
                    if let r = opponentRating { Text(verbatim: "\(r)").font(Theme.text(14)).foregroundStyle(Theme.muted) }
                }
                HStack(spacing: 7) {
                    Text(outcome.label).font(Theme.text(13, .semibold)).foregroundStyle(outcome.color)
                    Group {
                        if let opening = glance?.opening { Text(verbatim: opening) } else { Text(game.timeClass.displayName) }
                    }
                    .font(Theme.text(14)).foregroundStyle(Theme.muted)
                }
                .lineLimit(1)
            }
            Spacer()
            // Bright once this app has read the game; the site's own figure, if any, stays quiet until then.
            VStack(alignment: .center, spacing: 3) {
                if let accuracy = game.myAccuracy ?? siteAccuracy {
                    Text(verbatim: accuracy.formatted(.number.precision(.fractionLength(0)))).font(Theme.title(17))
                        .foregroundStyle(game.reviewed ? Theme.tin : Theme.muted)
                        .frame(width: 42, height: 42)
                        .background {
                            Circle().stroke(.white.opacity(0.10), lineWidth: 4)
                            Circle().trim(from: 0, to: accuracy / 100)
                                .stroke(game.reviewed ? outcome.color : Theme.muted.opacity(0.6), style: StrokeStyle(lineWidth: 4, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                        }
                        .accessibilityLabel(game.reviewed ? "Analitzada. Precisió \(accuracy.formatted(.number.precision(.fractionLength(1))))" : "Precisió \(accuracy.formatted(.number.precision(.fractionLength(1))))")
                }
                Text(game.date, format: .dateTime.day().month(.abbreviated)).font(Theme.text(13)).foregroundStyle(Theme.muted)
            }
            .fixedSize()
        }
        .padding(.vertical, 2)
        .task(id: game.id) { glance = await Glance.read(game) }
    }
}

struct AccountFields: View {
    @Bindable private var library = GameLibrary.shared
    var body: some View {
        VStack(spacing: 0) {
            field("Usuari de chess.com", text: $library.chessComUsername, source: .chessCom)
            Rectangle().fill(Theme.hairline).frame(height: 0.5)
            field("Usuari de Lichess", text: $library.lichessUsername, source: .lichess)
        }
    }
    private func field(_ title: LocalizedStringKey, text: Binding<String>, source: GameSource) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                TextField(title, text: text, prompt: Text(title).foregroundStyle(Theme.quiet))
                    .font(Theme.text(18)).foregroundStyle(Theme.tin)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .submitLabel(.done).padding(.vertical, 14)
                if library.isLinked(source) {
                    Image(systemName: "checkmark").foregroundStyle(Theme.gold).accessibilityLabel("Vinculat")
                }
            }
            if let error = library.refreshErrors[source]?.errorDescription {
                Text(verbatim: error).font(Theme.text(15)).foregroundStyle(Color(hex: 0xEF7D6C)).padding(.bottom, 12)
            }
        }
    }
}

struct AccountsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var checking = false
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Només el nom d'usuari, sense contrasenya. Scachs demana a cada servei les teves partides públiques.").font(Theme.text(16)).foregroundStyle(Theme.quiet)
                    AccountFields()
                }.padding(20)
            }
            .fieldBackground()
            .navigationTitle("Comptes").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    if checking { ProgressView().tint(Theme.gold) } else { Button("Fet") { confirm() } }
                }
            }
        }
        .presentationDetents([.medium])
    }

    /// Stays open on a name the site doesn't know, so it can be fixed here. Any other failure can wait for the next refresh.
    private func confirm() {
        checking = true
        Task {
            await GameLibrary.shared.refresh()
            checking = false
            if !GameLibrary.shared.refreshErrors.values.contains(.userNotFound) { dismiss() }
        }
    }
}

struct AddGameSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var error: String?
    @State private var busy = false

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                Text("Enganxa un PGN o l'enllaç d'una partida.").font(Theme.text(17)).foregroundStyle(Theme.tin)
                TextEditor(text: $text)
                    .font(Theme.text(16)).foregroundStyle(Theme.tin).scrollContentBackground(.hidden)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .padding(10).background(Theme.fieldDeep).frame(minHeight: 180)
                if let error { Text(verbatim: error).font(Theme.text(15)).foregroundStyle(Color(hex: 0xEF7D6C)) }
                Button { add() } label: {
                    if busy { ProgressView().tint(Theme.ink) } else { Text("Afegeix") }
                }
                .buttonStyle(.plaque)
                .disabled(text.isEmpty || busy)
                Button("Enganxa del porta-retalls") { text = UIPasteboard.general.string ?? "" }
                    .font(Theme.text(17, .semibold)).frame(minHeight: 44)
                CapturePicker()
                Spacer()
            }
            .padding(20)
            .fieldBackground()
            .navigationTitle("Afegeix una partida").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel·la") { dismiss() } } }
        }
    }

    private func add() {
        busy = true; error = nil
        Task {
            do { _ = try await GameLibrary.shared.add(pasted: text); dismiss() }
            catch let e as ImportError { error = e.errorDescription }
            catch { self.error = String(localized: "No s'ha pogut llegir.") }
            busy = false
        }
    }
}

extension TimeClass {
    var displayName: LocalizedStringKey {
        switch self {
        case .ultraBullet: "ultrabala"
        case .bullet: "bala"
        case .blitz: "blitz"
        case .rapid: "ràpida"
        case .classical: "clàssica"
        case .daily: "per correspondència"
        case .unknown: "partida"
        }
    }
}
