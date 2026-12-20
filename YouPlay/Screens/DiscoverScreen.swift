import SwiftUI

/// Videos from channels not followed, on the subjects of the ones watched lately and of the followed channels,
/// with the followed channels' standouts among them.
struct DiscoverScreen: View {
	@Environment(PlayerModel.self) private var player
	@Environment(SubscriptionStore.self) private var subscriptions
	@Environment(HistoryStore.self) private var history
	@Environment(HomeFeedModel.self) private var home
	@Environment(AppRouter.self) private var router
	@State private var discover = DiscoverModel()

	var body: some View {
		@Bindable var router = router

		NavigationStack(path: $router.discoverPath) {
			List {
				if discover.videos.isEmpty && !discover.hasLoaded {
					ForEach(0..<Metrics.skeletonVideoRows, id: \.self) { _ in VideoRowSkeleton() }
				} else {
					ForEach(discover.videos) { VideoRow(video: $0) }
					if discover.hasMore {
						// Asks again after every page, in case the new videos still don't fill the screen.
						VideoRowSkeleton()
							.task(id: discover.videos.count) { discover.loadMore(sources) }
					}
				}
			}
			.contentList()
			.miniPlayerInset(player)
			.refreshable { await discover.load(sources) }
			.overlay { emptyState }
			.screenTitle("Scopri")
			.channelNavigation()
		}
		// The followed channels' standouts come from the home's feed: the first load waits for it.
		.task(id: home.isLoading) {
			guard !home.isLoading else { return }
			await discover.loadIfStale(sources)
		}
		// Coming back to the tab after a while.
		.onAppear {
			guard !home.isLoading else { return }
			Task { await discover.loadIfStale(sources) }
		}
	}

	private var sources: DiscoverModel.Sources {
		DiscoverModel.Sources(
			history: history.recent,
			videosByChannel: home.videosByChannel,
			followed: Set(subscriptions.channels.map(\.id)),
			watched: Set(history.entries.keys)
		)
	}

	@ViewBuilder
	private var emptyState: some View {
		if discover.hasLoaded && discover.videos.isEmpty && !discover.isLoading {
			if discover.hasNothingToStartFrom {
				ContentUnavailableView(
					"Niente da scoprire, per ora",
					systemImage: "square.grid.2x2",
					description: Text("Segui qualche canale o guarda qualche video: i suggerimenti partono da lì.")
				)
			} else {
				ContentUnavailableView(
					"Nessun suggerimento",
					systemImage: "wifi.exclamationmark",
					description: Text("Trascina verso il basso per riprovare.")
				)
			}
		}
	}
}
