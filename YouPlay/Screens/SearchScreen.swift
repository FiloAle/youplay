import SwiftUI

struct SearchScreen: View {
	@Environment(PlayerModel.self) private var player
	@Environment(AppRouter.self) private var router
	@State private var query = ""
	@State private var search = SearchModel()
	@FocusState private var isSearchFocused: Bool
	@State private var isScrolled = false
	@State private var isTitleScrolledAway = false

	var body: some View {
		@Bindable var router = router

		NavigationStack(path: $router.searchPath) {
			List {
				if search.results.isEmpty && search.isSearching {
					// Searches usually find a channel first, then its latest videos.
					ChannelRowSkeleton()
					SectionTitleSkeleton()
					ForEach(0..<Metrics.skeletonVideoRows, id: \.self) { _ in VideoRowSkeleton() }
				}
				if let channel = search.results.topChannel {
					channelRow(channel)
					if !search.results.latestVideos.isEmpty {
						SectionTitle(title: "Ultimi video")
						ForEach(search.results.latestVideos) { VideoRow(video: $0, showsChannel: false) }
					}
					if !search.results.others.isEmpty {
						SectionTitle(title: "Altri risultati")
					}
				}

				ForEach(search.results.others) { item in
					Group {
						switch item {
						case .channel(let channel): channelRow(channel)
						case .video(let video): VideoRow(video: video)
						}
					}
					.onAppear { if item.id == search.results.others.last?.id { search.loadMore() } }
				}

				if search.isLoadingMore {
					VideoRowSkeleton()
				}
			}
			// New results start from the top.
			.id(search.searchedQuery)
			.contentList()
			.scrollDismissesKeyboard(.immediately)
			// As iOS 27 does by itself on the other screens: here it would leave the field floating over the results while searching.
			// And only once something is under it: while searching, iOS 27 would show it at the top too.
			.scrollEdgeEffectStyle(.hard, for: .top)
			.scrollEdgeEffectHidden(!isScrolled, for: .top)
			.miniPlayerInset(player)
			.overlay { emptyState }
			.screenTitle("Cerca")
			// While searching, iOS 27 doesn't bring the title into the bar once the large one scrolls away, as it does
			// otherwise: it shows here, in its place. Only then, or it would show twice.
			.onScrollGeometryChange(for: Bool.self) { $0.scrolledDistance > 0 } action: { isScrolled = $1 }
			.onScrollGeometryChange(for: Bool.self) { geometry in
				geometry.scrolledDistance > UIFont.preferredFont(forTextStyle: .largeTitle).lineHeight
			} action: { _, isAway in
				isTitleScrolledAway = isAway
			}
			.toolbar {
				ToolbarItem(placement: .principal) {
					Text("Cerca")
						.font(Typography.inlineTitle)
						.foregroundStyle(Palette.textPrimary)
						.opacity(isTitleScrolledAway ? 1 : 0)
						.animation(Motion.standard, value: isTitleScrolledAway)
				}
			}
			.channelNavigation()
			.searchable(text: $query, prompt: "Canali e video")
			.searchFocused($isSearchFocused)
			// Keeps the screen's title on screen while searching.
			.searchPresentationToolbarBehavior(.avoidHidingContent)
			.task(id: query) { await search.search(query) }
			// A video that starts playing covers the results, so the keyboard has nothing left to type into.
			.onChange(of: player.current?.id) { isSearchFocused = false }
		}
	}

	private func channelRow(_ channel: Channel) -> some View {
		NavigationLink(value: ChannelRoute(id: channel.id, name: channel.name)) {
			ChannelRow(channel: channel)
		}
		.contentRow()
	}

	@ViewBuilder
	private var emptyState: some View {
		if search.results.isEmpty && !search.isSearching {
			if let errorMessage = search.errorMessage {
				ContentUnavailableView("Ricerca non riuscita", systemImage: "wifi.exclamationmark", description: Text(errorMessage))
			} else if search.searchedQuery.isEmpty {
				ContentUnavailableView(
					"Cerca canali e video",
					systemImage: "magnifyingglass",
					description: Text("Trova un video da guardare o un canale da seguire.")
				)
			} else {
				ContentUnavailableView.search(text: search.searchedQuery)
			}
		}
	}
}

@MainActor
@Observable
final class SearchModel {
	private(set) var results = SearchResults()
	private(set) var searchedQuery = ""
	private(set) var isSearching = false
	private(set) var isLoadingMore = false
	private(set) var errorMessage: String?

	private static let debounce = Duration.milliseconds(500)

	private var loadMoreTask: Task<Void, Never>?

	/// Meant for a `task(id:)`, which cancels it as soon as the text changes.
	func search(_ query: String) async {
		let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !text.isEmpty else {
			// A search or a page cut short by the cleared text never gets to say it's done.
			loadMoreTask?.cancel()
			isSearching = false
			isLoadingMore = false
			results = SearchResults()
			searchedQuery = ""
			errorMessage = nil
			return
		}
		try? await Task.sleep(for: Self.debounce)
		guard !Task.isCancelled else { return }

		isSearching = true
		defer { if !Task.isCancelled { isSearching = false } }
		do {
			let found = try await InnerTubeClient.shared.search(text)
			guard !Task.isCancelled else { return }
			loadMoreTask?.cancel()
			isLoadingMore = false
			results = found
			searchedQuery = text
			errorMessage = nil
		} catch {
			guard !Task.isCancelled else { return }
			results = SearchResults()
			errorMessage = error.localizedDescription
		}
	}

	func loadMore() {
		guard !isLoadingMore, let continuation = results.continuation else { return }
		isLoadingMore = true
		loadMoreTask = Task {
			let page = try? await InnerTubeClient.shared.searchPage(continuation: continuation)
			guard !Task.isCancelled else { return }
			if let page { results.append(page) }
			isLoadingMore = false
		}
	}
}

private extension ScrollGeometry {
	/// From the top, where the content rests under the bars.
	var scrolledDistance: CGFloat {
		contentOffset.y + contentInsets.top
	}
}
