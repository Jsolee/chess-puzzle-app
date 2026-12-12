import SwiftUI

/// A mission done, in a line over whatever you are doing, so the reward isn't found out on Avui a day later.
private struct MissionToast: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Every screen that has a background carries one of these, and a cover sits over the screen below: only one buzzes.
    private static var told: Set<UUID> = []

    func body(content: Content) -> some View {
        let toast = Progress.shared.announcements.first
        content
            .overlay(alignment: .top) {
                if let toast {
                    Banner(toast: toast)
                        .padding(.horizontal, 14).padding(.top, 6)
                        .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
                }
            }
            .animation(Motion.state, value: toast?.id)
            .task(id: toast?.id) {
                guard let toast else { return }
                if Self.told.insert(toast.id).inserted { Haptics.slot() }
                #if DEBUG
                if ScreenshotScene.is("toast") { return }
                #endif
                try? await Task.sleep(for: .seconds(3.6))
                Progress.shared.dismiss(toast.id)
            }
    }

    private struct Banner: View {
        let toast: Progress.Announcement
        @State private var pop = false

        var body: some View {
            let figure = toast.reward
            let subject: Subject = figure.wonder?.isMonthly == false ? .raw(figure.wonder!) : .figure(figure)
            let title = toast.mission == nil ? String(localized: "Setmana feta") : String(localized: "Missió feta")
            let line = toast.mission?.title ?? String(localized: "Una troballa nova t'espera")
            let reward = figure.wonder?.isMonthly == false ? String(localized: "Una troballa per tallar") : figure.title
            Button { Progress.shared.dismiss(toast.id) } label: {
                HStack(spacing: 12) {
                    Image(uiImage: GemView.image(subject)).resizable().frame(width: 46, height: 46)
                        .shadow(color: figure.light.opacity(0.7), radius: 8).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: title).font(Theme.text(16, .semibold)).foregroundStyle(Theme.tin)
                        Text(verbatim: line).font(Theme.text(13)).foregroundStyle(Theme.muted).lineLimit(1).minimumScaleFactor(0.8)
                        Text(verbatim: reward).font(Theme.text(13, .semibold)).foregroundStyle(figure.light).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 24)).foregroundStyle(Theme.good)
                        .symbolEffect(.bounce, value: pop).accessibilityHidden(true)
                }
                .padding(10)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .glassCard(tint: figure.light, radius: 22)
                .shadow(color: figure.light.opacity(0.28), radius: 18, y: 6)
            }
            .buttonStyle(.card)
            .accessibilityElement(children: .combine)
            .onAppear {
                pop.toggle()
                AccessibilityNotification.Announcement("\(title). \(line)").post()
            }
        }
    }
}

extension View {
    func missionToasts() -> some View { modifier(MissionToast()) }
}
