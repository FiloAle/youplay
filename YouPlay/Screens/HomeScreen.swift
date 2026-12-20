import SwiftUI

struct HomeScreen: View {
	@Environment(PlayerModel.self) private var player
	@Environment(SubscriptionStore.self) private var subscriptions
	@Environment(AppRouter.self) private var router
	@State private var feed = HomeFeedModel()
	@State private var category: String?
	@State private var isManagingCategories = false

	var body: some View {
		@Bindable var router = router

		NavigationStack(path: $router.homePath) {
			List {
				if feed.videos.isEmpty && feed.isLoading && !subscriptions.channels.isEmpty {
					ForEach(0..<Metrics.skeletonVideoRows, id: \.self) { _ in VideoRowSkeleton() }
				} else {
					ForEach(feed.videos) { VideoRow(video: $0) }
					if feed.hasMore {
						// Asks again after every page, in case the new videos still don't fill the screen.
						VideoRowSkeleton()
							.task(id: feed.videos.count) { feed.loadMore() }
					}
				}
			}
			.contentList()
			.miniPlayerInset(player)
			.refreshable { await feed.load(subscriptions) }
			.overlay { emptyState }
			.screenTitle("Home", detail: category)
			.toolbar { filterMenu }
			.channelNavigation()
		}
		// A category starts from the top with the title expanded, which only a new stack can do:
		// the system has no way to expand a large title that has collapsed.
		.id(category)
		.sheet(isPresented: $isManagingCategories) { ManageCategoriesSheet() }
		.task(id: subscriptions.channels.map(\.id)) {
			await feed.load(subscriptions)
		}
		.onChange(of: shownChannelIDs, initial: true) { feed.show(shownChannelIDs) }
		// The window is UIKit's, so SwiftUI's scene phase never changes: the app's own notification does.
		.onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
			Task { await feed.reloadIfStale(subscriptions) }
		}
		.onChange(of: subscriptions.categories) {
			if let category, !subscriptions.categories.contains(category) { self.category = nil }
		}
	}

	private var shownChannelIDs: [String] {
		subscriptions.channels.filter { category == nil || $0.category == category }.map(\.id)
	}

	@ViewBuilder
	private var emptyState: some View {
		if subscriptions.channels.isEmpty {
			ContentUnavailableView(
				"La tua home è vuota",
				systemImage: "house",
				description: Text("Segui qualche canale per vederne gli ultimi video qui.")
			)
		} else if feed.videos.isEmpty && !feed.isLoading && !feed.hasMore {
			ContentUnavailableView(
				"Nessun video",
				systemImage: "play.rectangle",
				description: Text("Qui trovi i video dei canali che segui, dal più recente.")
			)
		}
	}

	private var filterMenu: some ToolbarContent {
		ToolbarItem(placement: .topBarTrailing) {
			Menu("Filtra", systemImage: "line.3.horizontal.decrease") {
				Picker("Categoria", selection: $category) {
					Text("Tutte").tag(String?.none)
					ForEach(subscriptions.categories, id: \.self) { Text($0).tag(String?.some($0)) }
				}
				.pickerStyle(.inline)
				Button("Gestisci categorie", systemImage: "folder") { isManagingCategories = true }
			}
		}
	}
}
