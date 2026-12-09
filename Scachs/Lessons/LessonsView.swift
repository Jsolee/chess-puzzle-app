import SwiftUI

struct LessonsView: View {
    var closable = false
    @Environment(\.dismiss) private var dismiss
    private var progress: Progress { .shared }
    @State private var open: LessonMeta?
    @State private var review: LessonReviews.Due?
    @State private var showRules = false
    @State private var mode = Mode.path
    private enum Mode: Hashable { case path, openings, exercises }
    @State private var entries: [OpeningEntry] = []
    private var library: LessonLibrary { .shared }

    private var pick: Recommender.Pick? {
        Recommender.next(progress: progress, lessons: library.metas, reviewEvidence: GameLibrary.shared.missedTacticEvidence)
    }
    private var due: LessonReviews.Due? { Recommender.spacedDue().first }

    var body: some View {
        let pick = pick
        let next = pick?.lesson.id ?? library.metas.first { !progress.completedLessons.contains($0.id) }?.id
        NavigationStack {
            ScrollViewReader { scroller in
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        SectionPicker(items: [("Camí", Mode.path), ("Obertures", .openings), ("Exercicis", .exercises)], selection: $mode)
                        switch mode {
                        case .openings:
                            OpeningsView(entries: entries, done: progress.completedLessons) { open = $0 }
                        case .exercises:
                            ExercisesView()
                        case .path:
                            if let p = pick { hero(p) }
                            if let d = due, let m = library.metas.first(where: { $0.id == d.lessonID }) { dueRow(m, d) }
                            ForEach(LessonLibrary.sections.filter { $0.id != "openings" }) { section in unit(section, next: next) }
                        }
                    }
                    .padding(.horizontal, 14).padding(.top, 12).padding(.bottom, 40)
                }
                .onAppear {
                    #if DEBUG
                    if ScreenshotScene.is("openings") { mode = .openings }
                    if ScreenshotScene.is("exercises") { mode = .exercises }
                    if ScreenshotScene.is("lesson") { open = library.metas.first { $0.id == "L06" } }
                    if ScreenshotScene.is("path") { return }
                    #endif
                    if let next, mode == .path { scroller.scrollTo(next, anchor: .center) }
                }
                .task { if entries.isEmpty { entries = OpeningEntry.all } }
            }
            .fieldBackground()
            .headlineBar("Lliçons") {
                if closable { BarButton(systemImage: "xmark", label: "Tanca") { dismiss() } }
            } trailing: { EmptyView() }
            .fullScreenCover(item: $open) { LessonRunnerView(meta: $0) }
            .fullScreenCover(item: $review) { d in
                if let m = library.metas.first(where: { $0.id == d.lessonID }) { LessonRunnerView(meta: m, reexposure: d) }
            }
            .fullScreenCover(isPresented: $showRules) { GoldenRulesView() }
        }
    }

    private func hero(_ p: Recommender.Pick) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Medallion(image: Image(systemName: "book.fill"), color: Theme.warn)
            VStack(alignment: .leading, spacing: 3) {
                Text(p.weak ? "Aquí se t'escapen" : "Següent al teu camí").font(Theme.text(13, .semibold)).foregroundStyle(Theme.muted)
                Text(verbatim: p.lesson.title).font(Theme.title(18)).foregroundStyle(Theme.tin).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                Text("\(p.lesson.minutes) min").font(Theme.text(14)).foregroundStyle(Theme.muted)
            }
            Spacer(minLength: 8)
            Button { open = p.lesson } label: { Text("Comença") }.buttonStyle(.plaque(compact: true))
        }
        .panel()
    }

    private func dueRow(_ m: LessonMeta, _ d: LessonReviews.Due) -> some View {
        Button { review = d } label: {
            HStack(spacing: 12) {
                Medallion(image: Image(systemName: "arrow.clockwise"), color: Color(hex: 0x6FA8DC))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Per recordar-ho").font(Theme.text(13)).foregroundStyle(Theme.muted)
                    Text(verbatim: m.title).font(Theme.text(16, .semibold)).foregroundStyle(Theme.tin)
                }
                Spacer()
                Text("2 puzzles").font(Theme.text(14, .semibold)).foregroundStyle(Theme.gold)
                Manicule()
            }
            .panel(padding: 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func unit(_ section: LessonLibrary.Section, next: String?) -> some View {
        let metas = section.lessonIDs.compactMap { id in library.metas.first { $0.id == id } }
        let done = metas.filter { progress.completedLessons.contains($0.id) }.count
        let first = LessonLibrary.sections.prefix { $0.id != section.id }.reduce(0) { $0 + $1.lessonIDs.count } + 1
        return VStack(alignment: .leading, spacing: 6) {
            SectionTitle(verbatim: section.name.text, detail: Text("\(done) de \(metas.count)"))
            if section.id == "rules" {
                Button { showRules = true } label: {
                    HStack(spacing: 12) {
                        Medallion(image: Image(systemName: "text.book.closed.fill"), color: Theme.gold)
                        Text("Llegeix-les").font(Theme.text(16, .semibold)).foregroundStyle(Theme.tin)
                        Spacer()
                        Manicule()
                    }
                    .panel(padding: 10)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Trail(metas: metas, first: first, done: progress.completedLessons, next: next) { open = $0 }
        }
    }
}

/// A unit's lessons as stops on a winding path: a cut stone once done, lit white for the next one, glass ahead.
private struct Trail: View {
    let metas: [LessonMeta]
    let first: Int
    let done: Set<String>
    let next: String?
    let open: (LessonMeta) -> Void
    private let row: CGFloat = 96
    private let node: CGFloat = 60

    var body: some View {
        GeometryReader { g in
            let w = g.size.width
            let points = metas.indices.map { i in
                CGPoint(x: w / 2 + CGFloat(sin(Double(first + i) * 1.1)) * min(w * 0.24, 92), y: row * (CGFloat(i) + 0.5))
            }
            ZStack(alignment: .topLeading) {
                // A thread of light as far as you've come, faint beyond it.
                thread(points, walked: true).stroke(Theme.good, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .shadow(color: Theme.good.opacity(0.8), radius: 6)
                thread(points, walked: false).stroke(Color.white.opacity(0.13), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                ForEach(metas.indices, id: \.self) { i in
                    let p = points[i], right = p.x <= w / 2
                    let labelWidth = right ? w - p.x - node / 2 - 14 : p.x - node / 2 - 14
                    stop(metas[i], number: first + i)
                        .position(p)
                    label(metas[i], alignment: right ? .leading : .trailing)
                        .frame(width: max(labelWidth, 60), alignment: right ? .leading : .trailing)
                        .position(x: right ? p.x + node / 2 + 14 + labelWidth / 2 : labelWidth / 2, y: p.y)
                        .allowsHitTesting(false)
                }
            }
        }
        .frame(height: row * CGFloat(metas.count))
    }

    private func thread(_ points: [CGPoint], walked: Bool) -> Path {
        Path { p in
            for i in points.indices.dropFirst() {
                let reached = done.contains(metas[i - 1].id) && (done.contains(metas[i].id) || metas[i].id == next)
                guard reached == walked else { continue }
                let a = points[i - 1], b = points[i]
                p.move(to: a)
                p.addCurve(to: b, control1: CGPoint(x: a.x, y: a.y + row * 0.5), control2: CGPoint(x: b.x, y: b.y - row * 0.5))
            }
        }
    }

    private func stop(_ m: LessonMeta, number: Int) -> some View {
        let isDone = done.contains(m.id), isNext = m.id == next
        return Button { open(m) } label: {
            ZStack {
                if isDone {
                    LessonStone(size: node)
                } else {
                    Circle().fill(isNext ? AnyShapeStyle(Color.white) : AnyShapeStyle(Theme.panel))
                        .overlay(Circle().strokeBorder(.white.opacity(isNext ? 0 : 0.2), lineWidth: 1))
                        .frame(width: node * 0.86, height: node * 0.86)
                    if isNext { TurningRing().frame(width: node + 10, height: node + 10) }
                    Text(verbatim: "\(number)").font(Theme.text(19, .semibold)).foregroundStyle(isNext ? Theme.ink : Theme.muted)
                }
            }
            .frame(width: node + 14, height: node + 14).contentShape(Circle())
        }
        .buttonStyle(.plain)
        .id(m.id)
        .scrollTransition(.interactive, axis: .vertical) { content, phase in
            content.scaleEffect(phase.isIdentity ? 1 : 0.82).opacity(phase.isIdentity ? 1 : 0.5)
        }
        .accessibilityLabel(Text(verbatim: m.title))
        .accessibilityValue(isDone ? Text("Feta") : isNext ? Text("Següent") : Text(""))
    }

    private func label(_ m: LessonMeta, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            Text(verbatim: m.title).font(Theme.text(16, m.id == next ? .semibold : .medium))
                .foregroundStyle(m.id == next ? Theme.gold : done.contains(m.id) ? Theme.quiet : Theme.tin)
                .multilineTextAlignment(alignment == .leading ? .leading : .trailing).lineLimit(2)
            Text("\(m.minutes) min").font(Theme.text(13)).foregroundStyle(Theme.quiet)
        }
        .accessibilityHidden(true)
    }
}

/// A ring of light going round the stop that comes next.
private struct TurningRing: View {
    @State private var turned = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Circle()
            .stroke(AngularGradient(colors: [.white.opacity(0), .white.opacity(0.15), .white], center: .center), lineWidth: 2.5)
            .rotationEffect(.degrees(turned ? 360 : 0))
            .shadow(color: .white.opacity(0.6), radius: 7)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.linear(duration: 3).repeatForever(autoreverses: false)) { turned = true }
            }
    }
}

/// A learnt lesson: a green cut stone with its tick.
struct LessonStone: View {
    var size: CGFloat = 60
    var body: some View {
        ZStack {
            Image(uiImage: PieceImage.load("stone-best")).resizable().interpolation(.high)
            Image(systemName: "checkmark").font(.system(size: size * 0.34, weight: .bold)).foregroundStyle(.white)
                .shadow(color: .black.opacity(0.5), radius: size * 0.03)
        }
        .frame(width: size, height: size)
        .shadow(color: Theme.good.opacity(0.7), radius: size * 0.18)
        .accessibilityHidden(true)
    }
}

extension LessonReviews.Due: Identifiable { var id: String { lessonID + "\(exposure)" } }
