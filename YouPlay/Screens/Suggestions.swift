import Foundation

/// How Discover picks its videos, apart from loading them. Some videos act as seeds: what YouTube suggests next
/// to them is on their subject, so the suggestions that come up first, and under more seeds, rank higher.
enum Suggestions {
	/// One seed's suggestions, as many pages as were loaded.
	struct Seed: Sendable {
		let video: Video
		var related: [Video] = []
		var continuation: String?
		var isLoaded = false

		var canLoadMore: Bool {
			!isLoaded || continuation != nil
		}
	}

	static let seedCount = 12
	private static let recentWindow: TimeInterval = 30 * 24 * 3600
	private static let seedsPerChannel = 2
	private static let videosPerChannel = 2
	/// Suggestions from channels not followed for each standout of a followed one.
	private static let suggestionsPerStandout = 3
	/// Enough to say something about taste: more than half of the video, or five minutes of it.
	private static let watchedEnough: Double = 5 * 60

	/// Each followed channel's video of the last month that did best against the channel's usual views, if any
	/// did better than usual. In random order, with the ones that stand out most more likely to come first.
	static func standouts(_ videosByChannel: [String: [Video]], watched: Set<String>) -> [Video] {
		let best = videosByChannel.values.compactMap { videos -> (video: Video, ratio: Double)? in
			guard let median = median(videos.compactMap(viewCount)), median > 0 else { return nil }
			return videos
				.filter { !$0.isLive && $0.scheduledAt == nil && !watched.contains($0.id) && isRecent($0.publishedAt) }
				.compactMap { video in viewCount(video).map { (video, Double($0) / median) } }
				.filter { $0.ratio > 1 }
				.max { $0.ratio < $1.ratio }
		}
		return weightedShuffle(best) { $0.ratio }.map(\.video)
	}

	/// Half from the history and half from the standouts, taking more of one when the other runs short.
	/// Seeds not used before come first, so that each refresh starts from somewhere else.
	static func seeds(history: [HistoryEntry], standouts: [Video], avoiding used: Set<String>) -> [Video] {
		let watched = unusedFirst(historySeeds(history), used)
		let followed = unusedFirst(standouts, used)
		let fromHistory = watched.prefix(max(seedCount / 2, seedCount - followed.count))
		let fromFollowed = followed.prefix(seedCount - fromHistory.count)
		// Alternated, since seeds take turns in the list.
		return interleaved(Array(fromHistory), Array(fromFollowed))
	}

	/// The next `count` videos of the list after `shown`: three suggestions, then a standout, and so on.
	/// Seeds take turns, each with its best suggestion left, so that no subject takes over the list.
	static func next(
		_ count: Int,
		after shown: [Video],
		seeds: [Seed],
		standouts: [Video],
		watched: Set<String>,
		followed: Set<String>
	) -> [Video] {
		let shownIDs = Set(shown.map(\.id))
		let excluded = watched.union(shownIDs).union(seeds.map(\.video.id))
		var queues = rankedQueues(seeds, excluding: excluded, followed: followed)
		var remainingStandouts = standouts.filter { !shownIDs.contains($0.id) && !watched.contains($0.id) }[...]
		var channelCounts = Dictionary(shown.map { ($0.channelID, 1) }, uniquingKeysWith: +)
		// The seed whose turn it is: the one after the last suggestion shown.
		var turn = shown.filter { !followed.contains($0.channelID) }.count

		func nextSuggestion() -> Video? {
			for attempt in queues.indices {
				let index = (turn + attempt) % queues.count
				while let video = queues[index].first {
					queues[index].removeFirst()
					guard channelCounts[video.channelID, default: 0] < videosPerChannel else { continue }
					turn = index + 1
					return video
				}
			}
			return nil
		}

		var batch: [Video] = []
		while batch.count < count {
			let isStandoutSlot = (shown.count + batch.count + 1) % (suggestionsPerStandout + 1) == 0
			let standout = isStandoutSlot ? remainingStandouts.popFirst() : nil
			guard let video = standout ?? nextSuggestion() else { break }
			channelCounts[video.channelID, default: 0] += 1
			batch.append(video)
		}
		return batch
	}

	/// Each suggestion goes to the seed where it came up highest, and each seed's suggestions are sorted
	/// by their score: the higher they came up, under the more seeds, and the newer, the better.
	private static func rankedQueues(_ seeds: [Seed], excluding excluded: Set<String>, followed: Set<String>) -> [[Video]] {
		var scores: [String: Double] = [:]
		var homes: [String: (seed: Int, weight: Double, video: Video)] = [:]
		for (seedIndex, seed) in seeds.enumerated() {
			for (position, video) in seed.related.enumerated() {
				guard !excluded.contains(video.id), !followed.contains(video.channelID), video.scheduledAt == nil else { continue }
				// The first suggestions are on the subject; further down come popular videos of any subject.
				let weight = 1 / (1 + Double(position) / 3)
				scores[video.id, default: 0] += weight
				if weight > homes[video.id]?.weight ?? 0 {
					homes[video.id] = (seedIndex, weight, video)
				}
			}
		}

		func score(_ video: Video) -> Double {
			let ageInDays = video.publishedAt.map { Date.now.timeIntervalSince($0) / 86_400 }
			return (scores[video.id] ?? 0) * (1 + (ageInDays.map { exp(-$0 / 30) } ?? 0))
		}

		var queues = Array(repeating: [Video](), count: seeds.count)
		for home in homes.values {
			queues[home.seed].append(home.video)
		}
		return queues.map { queue in queue.sorted { (score($0), $0.id) > (score($1), $1.id) } }
	}

	/// Watched lately and enough of it, more likely the more recent, and at most two per channel.
	private static func historySeeds(_ history: [HistoryEntry]) -> [Video] {
		let candidates = history.filter { entry in
			isRecent(entry.watchedAt) && ((entry.progress ?? 0) > 0.5 || (entry.position ?? 0) >= watchedEnough)
		}
		var perChannel: [String: Int] = [:]
		return weightedShuffle(candidates) { exp(-Date.now.timeIntervalSince($0.watchedAt) / (7 * 86_400)) }
			.map(\.video)
			.filter { video in
				perChannel[video.channelID, default: 0] += 1
				return perChannel[video.channelID, default: 0] <= seedsPerChannel
			}
	}

	private static func isRecent(_ date: Date?) -> Bool {
		date.map { Date.now.timeIntervalSince($0) < recentWindow } ?? false
	}

	private static func viewCount(_ video: Video) -> Int? {
		video.views.flatMap(Format.viewCount)
	}

	private static func median(_ values: [Int]) -> Double? {
		guard !values.isEmpty else { return nil }
		let sorted = values.sorted()
		let middle = sorted.count / 2
		return sorted.count.isMultiple(of: 2) ? Double(sorted[middle - 1] + sorted[middle]) / 2 : Double(sorted[middle])
	}

	/// A random order in which heavier items tend to come first (Efraimidis–Spirakis).
	private static func weightedShuffle<T>(_ items: [T], weight: (T) -> Double) -> [T] {
		items
			.map { item in (item, -log(Double.random(in: .ulpOfOne..<1)) / max(weight(item), .ulpOfOne)) }
			.sorted { $0.1 < $1.1 }
			.map(\.0)
	}

	private static func unusedFirst(_ videos: [Video], _ used: Set<String>) -> [Video] {
		videos.filter { !used.contains($0.id) } + videos.filter { used.contains($0.id) }
	}

	private static func interleaved<T>(_ first: [T], _ second: [T]) -> [T] {
		(0..<max(first.count, second.count)).flatMap { index in
			[first.indices.contains(index) ? first[index] : nil, second.indices.contains(index) ? second[index] : nil]
				.compactMap(\.self)
		}
	}
}
