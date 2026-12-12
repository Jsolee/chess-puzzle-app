import SwiftUI

/// The week and the month at a glance: how many missions are done and how much of this month's gem you have.
struct MissionsCard: View {
    let open: () -> Void

    var body: some View {
        let progress = Progress.shared, gem = Wonder.month()
        let missions = progress.missions(), done = missions.filter { progress.isPaid($0) }.count
        let mine = progress.monthly()
        Button(action: open) {
            HStack(spacing: 12) {
                Image(uiImage: GemView.image(.figure(Figure(piece: .knight, wonder: gem)))).resizable().frame(width: 52, height: 52)
                    .shadow(color: gem.light.opacity(0.6), radius: 10)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 5) {
                    Text(verbatim: gem.name).font(Theme.text(16, .semibold)).foregroundStyle(Theme.tin).lineLimit(1).minimumScaleFactor(0.8)
                    Text("\(mine.count) de 6 · Missions de la setmana: \(done) de 3").font(Theme.text(13)).foregroundStyle(Theme.muted).lineLimit(1).minimumScaleFactor(0.75)
                    HStack(spacing: 4) {
                        ForEach(missions) { mission in
                            let fraction = progress.isPaid(mission) ? 1 : min(1, Double(progress.value(mission.kind)) / Double(mission.kind.goal))
                            GeometryReader { g in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(.white.opacity(0.12))
                                    Capsule().fill(gem.light).frame(width: g.size.width * fraction)
                                }
                            }
                            .frame(height: 4)
                        }
                    }
                }
                Manicule()
            }
            .panel(padding: 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.card)
        .accessibilityElement(children: .combine)
    }
}

/// This month's gem and this week's three missions.
struct MissionsView: View {
    var body: some View {
        let progress = Progress.shared, gem = Wonder.month(), mine = progress.monthly()
        let missions = progress.missions()
        let days = Mission.daysLeft(in: Date())
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(spacing: 0) {
                    CaveStage(subject: .figure(Figure(piece: .knight, wonder: gem)), moving: true, turnable: true)
                        .padding(.horizontal, -16)
                    VStack(spacing: 4) {
                        Text(verbatim: gem.name).font(Theme.title(28)).foregroundStyle(Theme.tin)
                        Text("La gemma d'aquest mes: no tornarà.").font(Theme.text(14)).foregroundStyle(gem.light)
                    }
                    .padding(.top, -30)
                }
                GemStrip(figures: PieceKind.allCases.map { Figure(piece: $0, wonder: gem) }, owned: mine)
                    .padding(8).glassCard(tint: gem.light, radius: 20)
                VStack(alignment: .leading, spacing: 10) {
                    SectionTitle("Aquesta setmana", detail: days == 1 ? Text("Queda un dia") : Text("Queden \(days) dies"))
                    ForEach(missions) { row($0, gem) }
                    Text("Cada missió feta és una pedra. Les tres, una troballa més.").font(Theme.text(13)).foregroundStyle(Theme.muted)
                }
            }
            .padding([.horizontal, .bottom], 16)
        }
        .ignoresSafeArea(edges: .top)
        .scrollIndicators(.never)
        .background(Theme.field.ignoresSafeArea())
        .presentationDragIndicator(.visible)
    }

    private func row(_ mission: Mission, _ gem: Wonder) -> some View {
        let progress = Progress.shared, done = progress.isPaid(mission)
        let value = done ? mission.kind.goal : min(mission.kind.goal, progress.value(mission.kind))
        return HStack(spacing: 12) {
            Image(uiImage: PieceImage.load(mission.kind.icon)).resizable().scaledToFit().frame(width: 46, height: 46)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: mission.kind.title).font(Theme.text(15, .semibold)).foregroundStyle(Theme.tin).fixedSize(horizontal: false, vertical: true)
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.12))
                        Capsule().fill(gem.light).frame(width: g.size.width * Double(value) / Double(mission.kind.goal))
                    }
                }
                .frame(height: 5).accessibilityHidden(true)
            }
            if done {
                Image(systemName: "checkmark.circle.fill").font(.system(size: 22)).foregroundStyle(Theme.good).accessibilityLabel("Feta")
            } else {
                Text(verbatim: "\(value)/\(mission.kind.goal)").font(Theme.text(13, .semibold)).foregroundStyle(Theme.muted).monospacedDigit()
                    .contentTransition(.numericText()).animation(Motion.state, value: value)
            }
        }
        .panel(padding: 10)
        .accessibilityElement(children: .combine)
    }
}

/// A row of figures, those you have lit and the rest as shadows.
struct GemStrip: View {
    let figures: [Figure]
    let owned: [Figure]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(figures) { figure in
                let mine = owned.contains(figure)
                // The shadow is the classic piece's outline: no need to draw a gem to hide it.
                let art = mine ? figure : Figure(piece: figure.piece, mineral: .opal)
                Image(uiImage: GemView.image(.figure(art))).renderingMode(mine ? .original : .template).resizable().aspectRatio(1, contentMode: .fit)
                    .foregroundStyle(.white.opacity(0.09))
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel(Text(verbatim: figure.title))
                    .accessibilityValue(mine ? Text("La tens") : Text("Encara no"))
            }
        }
    }
}

/// Everything beyond the twelve minerals that you have cut, newest first. It only grows.
struct FindsGrid: View {
    let figures: [Figure]
    let look: (Figure) -> Void
    @State private var all = false

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
            // The latest two rows, so the twelve minerals below stay within reach.
            ForEach(figures.reversed().prefix(all ? figures.count : 8)) { figure in
                Button { look(figure) } label: {
                    Image(uiImage: GemView.image(.figure(figure))).resizable().aspectRatio(1, contentMode: .fit)
                        .padding(4).glassCard(tint: figure.light, radius: 16)
                }
                .buttonStyle(.card)
                .accessibilityLabel(Text(verbatim: figure.title))
            }
        }
        if figures.count > 8 {
            Button { withAnimation(Motion.state) { all.toggle() } } label: { all ? Text("Mostra'n menys") : Text("Mostra-les totes") }
                .font(Theme.text(15, .semibold)).foregroundStyle(Theme.tin).frame(maxWidth: .infinity, minHeight: 44)
        }
    }
}
