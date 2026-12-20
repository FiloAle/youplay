import Foundation
import Observation

/// The followed channels' videos, newest first, with no end. Every channel is fetched at once and the feed changes
/// in one go, so it never reshuffles while it fills up.
///
/// A video only shows once every channel has reached its date: a channel that uploads a lot covers less time
/// with each page, and a video further down could still be missing from it. Scrolling down reveals what's already
/// loaded, and loads the next page only of the channels that haven't gone back far enough.
@MainActor
@Observable
final class HomeFeedModel {
	private(set) var videos: [Video] = []
	/// From the start, so the empty state doesn't show before the first load.
	private(set) var isLoading = true
	private(set) var isLoadingMore = false
	private(set) var hasMore = false

	private static let pageSize = 30
	private static let minimumReloadInterval: TimeInterval = 60
	/// Each round brings every late channel one page further. The limit only guards against a tab that never ends.
	private nonisolated static let maxRounds = 10

	private var feeds: [String: ChannelFeed] = [:]
	private var shownChannelIDs: [String] = []
	private var visibleCount = pageSize
	private var loadedAt: Date?
	/// A load replaces everything: whatever was running before it has nothing left to apply its result to.
	private var latestLoad = 0

	/// All the followed channels, or those of a category. It starts again from the newest.
	func show(_ channelIDs: [String]) {
		guard channelIDs != shownChannelIDs else { return }
		shownChannelIDs = channelIDs
		visibleCount = Self.pageSize
		publish()
	}

	/// When the app comes back, unless it was just loaded.
	func reloadIfStale(_ subscriptions: SubscriptionStore) async {
		guard !isLoading, Date.now.timeIntervalSince(loadedAt ?? .distantPast) > Self.minimumReloadInterval else { return }
		await load(subscriptions)
	}

	/// The channels' pages come with their names, avatars and subscribers, which keep the followed ones up to date.
	/// As many videos as were showing come back, so the list doesn't shrink under the finger.
	func load(_ subscriptions: SubscriptionStore) async {
		let channelIDs = subscriptions.channels.map(\.id)
		loadedAt = .now
		isLoading = true
		latestLoad += 1
		let load = latestLoad

		var fetched = await ChannelFeed.load(channelIDs: channelIDs)
		guard load == latestLoad else { return }
		subscriptions.updateDetails(fetched.values.compactMap(\.channel))
		// A channel that fails keeps what it had.
		for id in channelIDs where fetched[id] == nil {
			fetched[id] = feeds[id]
		}

		let filled = await Self.filled(fetched.filter { shownChannelIDs.contains($0.key) }, to: visibleCount)
		guard load == latestLoad else { return }
		feeds = fetched.merging(filled) { $1 }
		isLoading = false
		publish()
	}

	/// Every followed channel's videos as loaded so far, whatever the category shown.
	var videosByChannel: [String: [Video]] {
		feeds.mapValues(\.videos)
	}

	func loadMore() {
		guard !isLoading, !isLoadingMore, hasMore else { return }
		visibleCount += Self.pageSize
		isLoadingMore = true
		let load = latestLoad
		let shown = feeds.filter { shownChannelIDs.contains($0.key) }

		Task {
			let filled = await Self.filled(shown, to: visibleCount)
			isLoadingMore = false
			guard load == latestLoad else { return }
			feeds.merge(filled) { $1 }
			publish()
		}
	}

	private func publish() {
		// In the order of the channels, so videos that tie (like the ones that are live) don't swap at every load.
		let shown = shownChannelIDs.compactMap { feeds[$0] }
		let completeSince = shown.map(\.completeSince).max() ?? .distantPast
		let certain = InnerTubeParser.merged(shown.flatMap(\.videos)).filter { $0.sortDate >= completeSince }
		videos = Array(certain.prefix(visibleCount))
		hasMore = certain.count > visibleCount || shown.contains { $0.hasMorePages }
	}

	/// Loads further pages until `count` videos are certain: the channels that haven't reached the date of the
	/// `count`-th video load their next page, all at once, until none is behind.
	private nonisolated static func filled(_ feeds: [String: ChannelFeed], to count: Int) async -> [String: ChannelFeed] {
		var feeds = feeds
		for _ in 0..<maxRounds {
			let all = InnerTubeParser.merged(feeds.values.flatMap(\.videos))
			let target = all.count >= count ? all[count - 1].sortDate : .distantPast
			let late = feeds.filter { $0.value.needsMore(reaching: target) }
			guard !late.isEmpty else { break }

			await withTaskGroup(of: (String, ChannelFeed).self) { group in
				for (id, feed) in late {
					group.addTask { (id, await feed.loadingMore(reaching: target)) }
				}
				for await (id, feed) in group {
					feeds[id] = feed
				}
			}
		}
		return feeds
	}
}
