import Foundation
import Observation

/// Discover's list, loaded from the seeds `Suggestions` picks. It's worked out once the home's feed is in, at launch,
/// and again only after a while, since the seeds are partly random and the list would change every time.
/// Scrolling down loads more of each seed's suggestions, then new seeds.
@MainActor
@Observable
final class DiscoverModel {
	/// What the list starts from, read from the app's stores whenever it's needed.
	struct Sources {
		let history: [HistoryEntry]
		let videosByChannel: [String: [Video]]
		let followed: Set<String>
		let watched: Set<String>

		@MainActor init(history: HistoryStore, home: HomeFeedModel, subscriptions: SubscriptionStore) {
			self.history = history.recent
			videosByChannel = home.videosByChannel
			followed = Set(subscriptions.channels.map(\.id))
			watched = Set(history.entries.keys)
		}
	}

	private(set) var videos: [Video] = []
	private(set) var isLoading = false
	private(set) var isLoadingMore = false
	private(set) var hasMore = false
	private(set) var hasLoaded = false
	/// Neither followed channels nor a history: nothing to suggest from.
	private(set) var hasNothingToStartFrom = false

	private static let pageSize = 20
	private static let staleInterval: TimeInterval = 30 * 60

	private var seeds: [Suggestions.Seed] = []
	private var standouts: [Video] = []
	/// Every seed used so far, so that a refresh or more seeds start from other videos.
	private var usedSeeds: Set<String> = []
	private var loadedAt: Date?
	/// A load replaces everything: whatever was running before it has nothing left to apply its result to.
	private var latestLoad = 0

	/// In a task of its own, which a view going away can't cancel halfway.
	func loadIfStale(_ sources: Sources) {
		guard !isLoading, Date.now.timeIntervalSince(loadedAt ?? .distantPast) > Self.staleInterval else { return }
		Task { await load(sources) }
	}

	/// New seeds and a new list, which replaces the one showing only once it's ready.
	func load(_ sources: Sources) async {
		loadedAt = .now
		isLoading = true
		latestLoad += 1
		let load = latestLoad

		let standouts = Suggestions.standouts(sources.videosByChannel, watched: sources.watched)
		let picked = Suggestions.seeds(history: sources.history, standouts: standouts, avoiding: usedSeeds)
		let seeds = await Self.loaded(picked.map { Suggestions.Seed(video: $0) })
		guard load == latestLoad else { return }
		usedSeeds.formUnion(picked.map(\.id))
		self.seeds = seeds
		self.standouts = standouts

		let batch = await Self.withOriginalTitles(next(after: [], sources))
		guard load == latestLoad else { return }
		videos = batch
		hasMore = !batch.isEmpty
		hasNothingToStartFrom = picked.isEmpty
		hasLoaded = true
		isLoading = false
	}

	func loadMore(_ sources: Sources) {
		guard !isLoading, !isLoadingMore, hasMore else { return }
		isLoadingMore = true
		let load = latestLoad

		Task {
			defer { isLoadingMore = false }
			var batch = next(after: videos, sources)
			if batch.count < Self.pageSize {
				let grown = await Self.loaded(seedsToGrow(sources))
				guard load == latestLoad else { return }
				seeds = Self.merged(seeds, grown)
				batch = next(after: videos, sources)
			}
			let titled = await Self.withOriginalTitles(batch)
			guard load == latestLoad else { return }
			videos += titled
			hasMore = !titled.isEmpty
		}
	}

	private func next(after shown: [Video], _ sources: Sources) -> [Video] {
		Suggestions.next(
			Self.pageSize,
			after: shown,
			seeds: seeds,
			standouts: standouts,
			watched: sources.watched,
			followed: sources.followed
		)
	}

	/// The next page of every seed that has one, or else new seeds.
	private func seedsToGrow(_ sources: Sources) -> [Suggestions.Seed] {
		let growing = seeds.filter(\.canLoadMore)
		guard growing.isEmpty else { return growing }
		let fresh = Suggestions.seeds(history: sources.history, standouts: standouts, avoiding: usedSeeds)
			.filter { !usedSeeds.contains($0.id) }
		usedSeeds.formUnion(fresh.map(\.id))
		return fresh.map { Suggestions.Seed(video: $0) }
	}

	/// The seeds as they were, with those that loaded more replaced and the new ones at the end.
	private static func merged(_ seeds: [Suggestions.Seed], _ grown: [Suggestions.Seed]) -> [Suggestions.Seed] {
		let grownByID = Dictionary(grown.map { ($0.video.id, $0) }) { first, _ in first }
		let known = Set(seeds.map(\.video.id))
		return seeds.map { grownByID[$0.video.id] ?? $0 } + grown.filter { !known.contains($0.video.id) }
	}

	/// Every seed's first page, or its next one, all at once. A seed whose request fails stops there.
	private nonisolated static func loaded(_ seeds: [Suggestions.Seed]) async -> [Suggestions.Seed] {
		await withTaskGroup(of: (Int, VideoPage?).self) { group in
			for (index, seed) in seeds.enumerated() where seed.canLoadMore {
				group.addTask { (index, try? await nextPage(of: seed)) }
			}
			var seeds = seeds
			for await (index, page) in group {
				seeds[index].related += page?.videos ?? []
				seeds[index].continuation = page?.continuation
				seeds[index].isLoaded = true
			}
			return seeds
		}
	}

	private nonisolated static func nextPage(of seed: Suggestions.Seed) async throws -> VideoPage? {
		if !seed.isLoaded { return try await InnerTubeClient.shared.related(videoID: seed.video.id) }
		guard let continuation = seed.continuation else { return nil }
		return try await InnerTubeClient.shared.related(continuation: continuation)
	}

	/// Only for the videos about to show: the others may never be.
	private nonisolated static func withOriginalTitles(_ videos: [Video]) async -> [Video] {
		await OriginalTitles.shared.applied(to: videos)
	}
}
