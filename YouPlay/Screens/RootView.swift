import SwiftUI

struct RootView: View {
	@Environment(PlayerModel.self) private var player
	@Environment(AppRouter.self) private var router
	@Environment(SubscriptionStore.self) private var subscriptions
	@Environment(HomeFeedModel.self) private var home
	@Environment(DiscoverModel.self) private var discover
	@Environment(HistoryStore.self) private var history
	@State private var tabBarInset: CGFloat = 0

	var body: some View {
		@Bindable var player = player
		@Bindable var router = router

		ZStack(alignment: .top) {
			TabView(selection: $router.tab) {
				Tab("Home", systemImage: "house.fill", value: AppTab.home) {
					HomeScreen()
						.onGeometryChange(for: CGFloat.self, of: \.safeAreaInsets.bottom) { tabBarInset = $0 }
				}
				Tab("Scopri", systemImage: "square.grid.2x2.fill", value: AppTab.discover) {
					DiscoverScreen()
				}
				Tab("Libreria", systemImage: "rectangle.stack.fill", value: AppTab.library) {
					LibraryScreen()
				}
				Tab(value: AppTab.search, role: .search) {
					SearchScreen()
				}
			}

			PlayerOverlay(tabBarInset: tabBarInset)
				.ignoresSafeArea(.keyboard)

			if let toast = player.toast {
				// On the toolbar's line, between its buttons and aligned to them: it's the only place that's
				// free on every screen, since the bottom has the tab bar and the mini player.
				ToastView(message: toast)
					.frame(height: Metrics.toolbarHeight)
					.transition(.opacity.combined(with: .scale(scale: 0.9)))
					// Without it, a view being removed from a ZStack animates behind the others.
					.zIndex(1)
					.allowsHitTesting(false)
			}
		}
		// The home's feed is the app's: Discover starts from it too.
		.task(id: subscriptions.channels.map(\.id)) {
			await home.load(subscriptions)
		}
		// Whenever the home's feed is in, so that Discover is ready before it's opened.
		.onChange(of: home.isLoading, initial: true) {
			guard !home.isLoading else { return }
			discover.loadIfStale(DiscoverModel.Sources(history: history, home: home, subscriptions: subscriptions))
		}
		// The window is UIKit's, so SwiftUI's scene phase never changes: the app's own notification does.
		.onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
			Task { await home.reloadIfStale(subscriptions) }
		}
		.animation(Motion.standard, value: player.toast)
		.sensoryFeedback(.success, trigger: player.toast) { _, new in new != nil }
		.alert("Riproduzione non riuscita", isPresented: $player.hasError) {
			Button("OK", role: .cancel) {}
		} message: {
			Text(player.errorMessage ?? "")
		}
	}
}

extension View {
	/// Keeps the end of a list visible above the mini player.
	func miniPlayerInset(_ player: PlayerModel) -> some View {
		contentMargins(.bottom, player.current == nil ? 0 : PlayerGeometry.miniVideoHeight + Spacing.md, for: .scrollContent)
	}
}
