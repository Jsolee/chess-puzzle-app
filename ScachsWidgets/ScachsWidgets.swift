import WidgetKit
import SwiftUI
import AppIntents
import ActivityKit

private let field = Color(red: 0.063, green: 0.055, blue: 0.141)
private let tin = Color(red: 0.949, green: 0.945, blue: 0.980)
/// The accent, a pale violet.
private let gold = Color(red: 0.788, green: 0.757, blue: 1.0)
private let lightTile = Color(red: 0.561, green: 0.604, blue: 0.769)
private let darkTile = Color(red: 0.259, green: 0.290, blue: 0.455)

private func display(_ size: CGFloat) -> Font { .system(size: size, weight: .bold) }

private func dayNumber(_ date: Date) -> Int { Calendar(identifier: .gregorian).ordinality(of: .day, in: .era, for: date) ?? 0 }

@main
struct ScachsWidgets: WidgetBundle {
    var body: some Widget {
        GemWidget()
        MateWidget()
        StreakWidget()
        AnalysisLiveActivity()
    }
}

// MARK: Mate in one, played on the Home Screen

/// What's been tapped today, between the taps. Widgets keep nothing in memory.
struct MateProgress: Codable {
    var day = 0
    var selected: Int?
    var wrong: Int?
    var solved = false

    private static var file: URL? { SharedContainer.url?.appending(path: "widget-progress.json") }
    static func load(day: Int) -> MateProgress {
        let stored = file.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(MateProgress.self, from: $0) }
        if let stored, stored.day == day { return stored }
        return MateProgress(day: day)
    }
    func save() { if let file = Self.file, let data = try? JSONEncoder().encode(self) { try? data.write(to: file, options: .atomic) } }
}

private func squareName(_ s: Int) -> String { "\(["a", "b", "c", "d", "e", "f", "g", "h"][s % 8])\(s / 8 + 1)" }

private func squares(fromFEN fen: String) -> [String?] {
    var out = [String?](repeating: nil, count: 64)
    let ranks = (fen.split(separator: " ").first ?? "").split(separator: "/")
    for (r, rank) in ranks.enumerated() {
        var file = 0
        for ch in rank {
            if let n = ch.wholeNumberValue { file += n; continue }
            guard file < 8 else { break }
            out[(7 - r) * 8 + file] = (ch.isUppercase ? "w" : "b") + ch.lowercased()
            file += 1
        }
    }
    return out
}

struct TapSquareIntent: AppIntent {
    static let title: LocalizedStringResource = "Toca una casella"
    static let isDiscoverable = false

    @Parameter(title: "Casella") var square: Int

    init() {}
    init(square: Int) { self.square = square }

    func perform() async throws -> some IntentResult {
        let day = dayNumber(Date())
        guard let puzzle = WidgetData.load()?.puzzles.first(where: { $0.day == day }) else { return .result() }
        var progress = MateProgress.load(day: day)
        guard !progress.solved else { return .result() }
        progress.wrong = nil
        let white = puzzle.fen.split(separator: " ").dropFirst().first == "w"
        let isMine = squares(fromFEN: puzzle.fen)[square].map { $0.hasPrefix(white ? "w" : "b") } ?? false
        if let from = progress.selected, !isMine {
            if puzzle.best.hasPrefix(squareName(from) + squareName(square)) {
                progress.solved = true
            } else {
                progress.wrong = square
            }
            progress.selected = nil
        } else {
            progress.selected = isMine ? square : nil
        }
        progress.save()
        return .result()
    }
}

struct MateEntry: TimelineEntry {
    var date: Date
    var puzzle: WidgetData.MatePuzzle?
    var progress: MateProgress
}

struct MateProvider: TimelineProvider {
    func entry(at date: Date) -> MateEntry {
        let day = dayNumber(date)
        return MateEntry(date: date, puzzle: WidgetData.load()?.puzzles.first { $0.day == day }, progress: MateProgress.load(day: day))
    }
    func placeholder(in context: Context) -> MateEntry { MateEntry(date: Date(), progress: MateProgress()) }
    func getSnapshot(in context: Context, completion: @escaping (MateEntry) -> Void) { completion(entry(at: Date())) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<MateEntry>) -> Void) {
        let midnight = Calendar.current.nextDate(after: Date(), matching: DateComponents(hour: 0), matchingPolicy: .nextTime) ?? Date().addingTimeInterval(86400)
        completion(Timeline(entries: [entry(at: Date())], policy: .after(midnight)))
    }
}

struct MateWidgetView: View {
    let entry: MateEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(entry.progress.solved ? "Mat. Ben trobat." : entry.progress.wrong != nil ? "Aquesta no." : "Mat en 1")
                .font(.system(size: 15, weight: .semibold)).foregroundStyle(entry.progress.solved ? gold : tin)
            if let puzzle = entry.puzzle {
                board(puzzle)
            } else {
                Text("Obre Scachs per veure el mat d'avui.").font(.footnote).foregroundStyle(tin.opacity(0.7))
            }
        }
        .containerBackground(field, for: .widget)
    }

    private func board(_ puzzle: WidgetData.MatePuzzle) -> some View {
        let pieces = squares(fromFEN: puzzle.fen)
        let white = puzzle.fen.split(separator: " ").dropFirst().first == "w"
        return VStack(spacing: 0) {
            ForEach(0..<8, id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(0..<8, id: \.self) { column in
                        let square = white ? (7 - row) * 8 + column : row * 8 + (7 - column)
                        Button(intent: TapSquareIntent(square: square)) {
                            ZStack {
                                tileColor(square)
                                if let name = pieces[square], let url = Bundle.main.url(forResource: "set-crystal-\(name)", withExtension: "png"),
                                   let image = UIImage(contentsOfFile: url.path) {
                                    Image(uiImage: image).resizable().scaledToFit()
                                }
                            }
                            .aspectRatio(1, contentMode: .fit)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func tileColor(_ square: Int) -> Color {
        if entry.progress.selected == square { return gold.opacity(0.85) }
        if entry.progress.wrong == square { return Color(red: 0.937, green: 0.49, blue: 0.424).opacity(0.8) }
        return (square / 8 + square % 8) % 2 == 0 ? darkTile : lightTile
    }
}

struct MateWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "mate", provider: MateProvider()) { MateWidgetView(entry: $0) }
            .configurationDisplayName("Mat en 1")
            .description("Un mat cada dia, per resoldre sense obrir l'app.")
            .supportedFamilies([.systemLarge])
    }
}

// MARK: The stone being cut

/// WidgetKit refuses to draw a widget holding a large picture, so each is shrunk to a width it can take.
private func art(_ name: String, _ ext: String) -> UIImage? {
    guard let url = Bundle.main.url(forResource: name, withExtension: ext), let image = UIImage(contentsOfFile: url.path) else { return nil }
    let k = min(1, 420 / (image.size.width * image.scale))
    return image.preparingThumbnail(of: CGSize(width: image.size.width * image.scale * k, height: image.size.height * image.scale * k)) ?? image
}

struct GemWidgetView: View {
    let entry: StreakEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let gem = entry.data.gem ?? .init(art: "rough-aquamarine", stone: "aquamarine", title: "Scachs", fill: 0, level: 0, left: 1, trainedDay: 0)
        let done = gem.trainedDay == dayNumber(entry.date)
        switch family {
        case .accessoryCircular:
            Gauge(value: gem.fill) { Image(systemName: "diamond.fill") } currentValueLabel: { Image(systemName: done ? "checkmark" : "diamond.fill") }
                .gaugeStyle(.accessoryCircularCapacity)
                .containerBackground(.clear, for: .widget)
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: gem.title).font(.headline).lineLimit(1)
                Gauge(value: gem.fill) { EmptyView() }.gaugeStyle(.accessoryLinearCapacity)
                left(gem).font(.caption)
            }
            .containerBackground(.clear, for: .widget)
        default:
            VStack(spacing: 2) {
                stone(gem).frame(maxWidth: .infinity, maxHeight: .infinity)
                Text(verbatim: gem.title).font(.system(size: 13, weight: .bold)).foregroundStyle(tin).lineLimit(1).minimumScaleFactor(0.7)
                left(gem).font(.system(size: 11)).foregroundStyle(tin.opacity(0.65))
            }
            .containerBackground(for: .widget) {
                ZStack {
                    Color.black
                    if let cave = art("cave-\(gem.stone)", "jpg") { Image(uiImage: cave).resizable().scaledToFill().opacity(0.9) }
                }
            }
        }
    }

    private func left(_ gem: WidgetData.GemSnapshot) -> Text {
        gem.left == -1 ? Text(verbatim: "72 / 72") : gem.left == 0 ? Text("Pedra a punt de tallar") : (gem.left ?? 1) == 1 ? Text("Et falta un punt") : Text("Et falten \(gem.left ?? 1) punts")
    }

    /// Dull stone with the colour risen as far as the days go.
    private func stone(_ gem: WidgetData.GemSnapshot) -> some View {
        Group {
            if let image = art("\(gem.art)-00", "webp") {
                let picture = Image(uiImage: image).resizable().scaledToFit()
                ZStack {
                    picture.saturation(0).opacity(0.4)
                    picture.mask {
                        GeometryReader { g in
                            Rectangle().frame(height: g.size.height * gem.level).frame(maxHeight: .infinity, alignment: .bottom)
                        }
                    }
                }
            }
        }
    }
}

struct GemWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "gem", provider: StreakProvider()) { GemWidgetView(entry: $0) }
            .configurationDisplayName("La teva gemma")
            .description("La pedra que estàs tallant i els dies que li falten.")
            .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryRectangular])
    }
}

// MARK: Streak

struct StreakEntry: TimelineEntry {
    var date: Date
    var data: WidgetData
}

struct StreakProvider: TimelineProvider {
    func placeholder(in context: Context) -> StreakEntry { StreakEntry(date: Date(), data: WidgetData()) }
    func getSnapshot(in context: Context, completion: @escaping (StreakEntry) -> Void) { completion(StreakEntry(date: Date(), data: WidgetData.load() ?? WidgetData())) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<StreakEntry>) -> Void) {
        let midnight = Calendar.current.nextDate(after: Date(), matching: DateComponents(hour: 0), matchingPolicy: .nextTime) ?? Date().addingTimeInterval(86400)
        completion(Timeline(entries: [StreakEntry(date: Date(), data: WidgetData.load() ?? WidgetData())], policy: .after(midnight)))
    }
}

struct StreakWidgetView: View {
    let entry: StreakEntry

    var body: some View {
        let today = dayNumber(entry.date)
        VStack(alignment: .leading, spacing: 4) {
            Image(systemName: "diamond.fill").font(.system(size: 22)).foregroundStyle(gold)
            Spacer(minLength: 0)
            if entry.data.showStreak {
                Text(verbatim: "\(entry.data.streak)").font(display(48)).foregroundStyle(gold)
                HStack(spacing: 2) {
                    ForEach((today - 6)...today, id: \.self) { day in
                        Rectangle().fill(entry.data.dailyDays.contains(day) ? gold : day == today ? tin.opacity(0.55) : tin.opacity(0.14)).frame(width: 12, height: 12)
                    }
                }
            } else {
                Text("Puzzle del dia").font(.system(size: 15, weight: .semibold)).foregroundStyle(gold)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .containerBackground(field, for: .widget)
    }
}

struct StreakWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "streak", provider: StreakProvider()) { StreakWidgetView(entry: $0) }
            .configurationDisplayName("Puzzle del dia")
            .description("La teva ratxa i els últims set dies.")
            .supportedFamilies([.systemSmall])
    }
}

// MARK: Live Activity

struct AnalysisLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: AnalysisAttributes.self) { context in
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Analitzant contra \(context.attributes.opponent)").font(.system(size: 16, weight: .medium)).foregroundStyle(tin).lineLimit(1)
                    Spacer()
                    Text(verbatim: "\(Int(context.state.progress * 100)) %").font(.system(size: 16, weight: .medium)).foregroundStyle(gold)
                }
                ProgressView(value: context.state.progress).tint(gold)
            }
            .padding(16)
            .activityBackgroundTint(field)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { Image(systemName: "diamond.fill").font(.system(size: 22)).foregroundStyle(gold) }
                DynamicIslandExpandedRegion(.trailing) { Text(verbatim: "\(Int(context.state.progress * 100)) %").foregroundStyle(gold) }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Analitzant contra \(context.attributes.opponent)").foregroundStyle(tin).lineLimit(1)
                        ProgressView(value: context.state.progress).tint(gold)
                    }
                }
            } compactLeading: {
                Image(systemName: "diamond.fill").foregroundStyle(gold)
            } compactTrailing: {
                Text(verbatim: "\(Int(context.state.progress * 100))%").foregroundStyle(gold)
            } minimal: {
                Image(systemName: "diamond.fill").foregroundStyle(gold)
            }
        }
    }
}
