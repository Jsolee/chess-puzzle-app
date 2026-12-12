import SwiftUI

@main
struct ScachsApp: App {
    @AppStorage("welcomed") private var welcomed = false
    @State private var launching = true
    /// Held back until the logo is on screen: building the first screen blocks the main thread, which its animation doesn't need.
    @State private var mounted = false

    init() {
        AutoReview.shared.registerBackgroundTask()
        // Sheets keep the system bar; this gives it the same night ground and title as ours.
        let bar = UINavigationBarAppearance()
        bar.configureWithOpaqueBackground()
        bar.backgroundColor = UIColor(Theme.field)
        bar.shadowColor = .clear
        bar.titleTextAttributes = [.font: UIFont.systemFont(ofSize: 17, weight: .semibold), .foregroundColor: UIColor(Theme.tin)]
        UINavigationBar.appearance().standardAppearance = bar
        UINavigationBar.appearance().scrollEdgeAppearance = bar
        UINavigationBar.appearance().compactAppearance = bar
    }

    var body: some Scene {
        WindowGroup {
            ZStack {
                if mounted {
                    if welcomed { RootView() } else { WelcomeView { withAnimation(.easeOut(duration: 0.35)) { welcomed = true } } }
                }
                if launching {
                    LaunchView { withAnimation(.easeOut(duration: 0.4)) { launching = false } }
                        .transition(.opacity).zIndex(1)
                }
            }
            .background(Theme.field)
            .scrollIndicators(.never)
            .preferredColorScheme(.dark)
            .tint(Theme.gold)
            .toggleStyle(WireToggleStyle())
            // Here and not further in: a link can be what opens the app for the first time.
            .onOpenURL { if let code = Invites.code(from: $0) { ShareCenter.shared.invitation = code } }
            .task {
                try? await Task.sleep(for: .milliseconds(100))
                mounted = true
            }
        }
    }
}

private struct SharedPosition: Identifiable {
    let fen: String
    var id: String { fen }
    var pieces: [Piece?] {
        guard let position = Position(fen: fen) else { return Array(repeating: nil, count: 64) }
        return (0..<64).map { position.piece(at: $0) }
    }
}

struct RootView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Bindable private var share = ShareCenter.shared
    @State private var tab = 0
    @State private var barHidden = false
    @AppStorage("toured") private var toured = false
    var body: some View {
        // The system bar is glass on iOS 26 and can't be made flat, so it's hidden and ours sits in its place.
        TabView(selection: $tab) {
            Tab("Avui", systemImage: "house.fill", value: 0) { tabContent(NavigationStack { TodayView(openTab: { tab = $0 }).safeAreaPadding(.bottom, ScachsTabBar.height) }) }
            Tab("Entrena", systemImage: "bolt.fill", value: 1) { tabContent(NavigationStack { TrainView().safeAreaPadding(.bottom, ScachsTabBar.height) }) }
            Tab("Partides", systemImage: "flag.checkered", value: 2) { tabContent(GamesView()) }
        }
        .overlay(alignment: .bottom) {
            if !barHidden { ScachsTabBar(tab: $tab).transition(.move(edge: .bottom)) }
        }
        .missionToasts()
        .onChange(of: tab) { Haptics.select() }
        .onPreferenceChange(TabBarHidden.self) { hidden in withAnimation(.easeOut(duration: 0.2)) { barHidden = hidden } }
        // The board is a UIKit view, so the overlay alone doesn't keep its touches from it.
        .allowsHitTesting(toured)
        .overlay {
            if !toured {
                TourOverlay(tab: $tab) { withAnimation(.easeOut(duration: 0.25)) { toured = true; tab = 0 } }.transition(.opacity)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { AutoReview.shared.scheduleOvernight() }
            if phase == .active {
                InboxReader.drain()
                Task { await Invites.catchUp() }
            }
        }
        .sheet(isPresented: $share.profile) { ProfileView().presentationDragIndicator(.visible) }
        .fullScreenCover(item: $share.game) { game in
            NavigationStack { ReviewView(game: game) }
        }
        .fullScreenCover(item: $share.picture) { CaptureView(image: $0.image) }
        .fullScreenCover(item: Binding(get: { share.fen.map(SharedPosition.init) }, set: { share.fen = $0?.fen })) { PositionEditor(pieces: $0.pieces) }
        .alert(item: $share.failure) { Alert(title: Text(verbatim: $0.message)) }
        .task { Sound.start(); InboxReader.drain(); await Invites.catchUp() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { WidgetSnapshot.write(); Reminder.schedule() }
        }
        .alert("Un amic t'ha convidat", isPresented: Binding(get: { share.invitation != nil }, set: { if !$0 { share.invitation = nil } }), presenting: share.invitation) { code in
            Button("Fes servir el codi \(code)") {
                Task {
                    var message = String(localized: "Codi acceptat. El peó de quars rosa és teu.")
                    do { try await Invites.redeem(code) } catch { message = (error as? Invites.Failure ?? .offline).message }
                    share.failure = ShareCenter.Failure(message: message)
                }
            }
            Button("Més tard", role: .cancel) {}
        } message: { _ in
            Text("El peó de quars rosa serà de tots dos.")
        }
        #if DEBUG
        .onAppear {
            switch ScreenshotScene.value {
            case "train", "path", "openings", "lesson", "chart", "puzzles", "guardian", "duel", "rush", "rushdoors", "coordinates", "drill": tab = 1
            case "review", "walk", "unlock": share.game = GameLibrary.shared.games.first(where: \.reviewed)
            case "games", "atlas", "stats": tab = 2
            case "profile": share.profile = true
            default: break
            }
        }
        #endif
    }
}

extension RootView {
    /// Each tab keeps clear of our bar, which floats over the hidden system one.
    func tabContent<V: View>(_ content: V) -> some View {
        content.toolbarVisibility(.hidden, for: .tabBar).safeAreaPadding(.bottom, barHidden ? 0 : ScachsTabBar.height)
    }
}

/// Set by a pushed screen that brings its own tools, like the review, to take the tab bar away while it's open.
struct TabBarHidden: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

/// Three places in a small pill of Liquid Glass, only where you are named, and beside it what you'd otherwise reach
/// to the top of the screen for: your profile, or adding games.
private struct ScachsTabBar: View {
    static let height: CGFloat = 66
    @Binding var tab: Int
    @Namespace private var pill
    private let items: [(LocalizedStringKey, String)] = [("Avui", "house.fill"), ("Entrena", "bolt.fill"), ("Partides", "flag.checkered")]

    var body: some View {
        HStack(spacing: 4) {
            ForEach(items.indices, id: \.self) { i in
                let on = tab == i
                Button { tab = i } label: {
                    HStack(spacing: 8) {
                        Image(systemName: items[i].1).font(.system(size: 18, weight: .semibold))
                        if on { Text(items[i].0).font(Theme.text(15, .semibold)).lineLimit(1).fixedSize() }
                    }
                    .foregroundStyle(on ? Theme.ink : Theme.muted)
                    .padding(.horizontal, on ? 18 : 0)
                    .frame(minWidth: 62).frame(height: 46)
                    .background { if on { Capsule().fill(Color.white).matchedGeometryEffect(id: "on", in: pill) } }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(items[i].0))
                .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
            }
        }
        .padding(5)
        .glassEffect(.regular, in: Capsule())
        .overlay(alignment: .trailing) { action.offset(x: 66) }
        .padding(.trailing, 66)
        .padding(.top, 8)
        .frame(maxWidth: .infinity)
        .animation(Motion.state, value: tab)
    }

    @ViewBuilder private var action: some View {
        let share = ShareCenter.shared
        if tab == 2 {
            Menu {
                Button("Afegeix una partida", systemImage: "plus") { share.addingGame = true }
                Button("Comptes", systemImage: "person.2") { share.editingAccounts = true }
            } label: { round("plus") }
            .accessibilityLabel("Afegeix una partida")
        } else {
            Button { share.profile = true } label: { round("person.fill") }.buttonStyle(.plain).accessibilityLabel("Tu")
        }
    }

    private func round(_ icon: String) -> some View {
        Image(systemName: icon).font(.system(size: 19, weight: .semibold)).foregroundStyle(Theme.tin)
            .frame(width: 56, height: 56).glassEffect(.regular.interactive(), in: Circle()).contentShape(Circle())
    }
}

/// A game under way leaves only the edge, which is deliberate: a stray drag mustn't end it.
@MainActor enum SwipeBack {
    static var edgeOnly = false
}

extension View {
    func swipeBackFromEdgeOnly() -> some View {
        onAppear { SwipeBack.edgeOnly = true }.onDisappear { SwipeBack.edgeOnly = false }
    }
}

/// Screens that hide the system bar for their own still go back with a swipe, from the edge or from anywhere.
extension UINavigationController: @retroactive UIGestureRecognizerDelegate {
    override open func viewDidLoad() {
        super.viewDidLoad()
        interactivePopGestureRecognizer?.delegate = self
        interactiveContentPopGestureRecognizer?.delegate = self
    }
    public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard viewControllers.count > 1 else { return false }
        // From the middle of the screen only a clearly rightward drag counts, so scrolling stays scrolling.
        if gestureRecognizer === interactiveContentPopGestureRecognizer, let pan = gestureRecognizer as? UIPanGestureRecognizer {
            let v = pan.velocity(in: view)
            guard !SwipeBack.edgeOnly, v.x > 0, v.x > abs(v.y) * 1.5 else { return false }
            // A row scrolled along keeps the drag, to scroll back.
            var under = view.hitTest(pan.location(in: view), with: nil)
            while let next = under {
                if let row = next as? UIScrollView, row.contentSize.width > row.bounds.width + 1, row.contentOffset.x > 1 - row.adjustedContentInset.left { return false }
                under = next.superview
            }
            return true
        }
        return true
    }
}
