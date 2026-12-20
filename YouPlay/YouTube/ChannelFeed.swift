import Foundation

/// A channel's videos and live streams, from the two tabs of the mobile site, which have durations and say
/// what's live. Their dates are relative ("2 giorni fa"), so the RSS feed, fetched at the same time, makes the
/// latest ones exact. When the tabs fail, the RSS feed alone still has the latest uploads.
struct ChannelFeed: Sendable {
	/// A tab as YouTube lists it, newest first, and with the dates worked out.
	private struct Tab: Sendable {
		let listed: [Video]
		let dated: [Video]
		let continuation: String?

		/// Live and upcoming videos say nothing about how far back a tab goes.
		var oldestDate: Date {
			dated.lazy.filter { !$0.isLive && $0.scheduledAt == nil }.compactMap(\.publishedAt).min() ?? .distantFuture
		}
	}

	/// The channel as YouTube has it now: missing when only the RSS feed answered.
	let channel: Channel?
	let videos: [Video]
	private let tabs: [Tab]
	private let exactDates: [String: Date]

	/// Every video since this date is there: a tab with more pages only vouches for what it has reached.
	var completeSince: Date {
		tabs.filter { $0.continuation != nil }.map(\.oldestDate).max() ?? .distantPast
	}

	var hasMorePages: Bool {
		tabs.contains { $0.continuation != nil }
	}

	/// The videos tab and the live tab, with the RSS feed's exact dates.
	private init(channel: Channel?, pages: [VideoPage], exactDates: [String: Date]) {
		self.channel = channel
		self.exactDates = exactDates
		tabs = pages.map { page in
			Tab(listed: page.videos, dated: Self.dated(page.videos, by: exactDates), continuation: page.continuation)
		}
		videos = InnerTubeParser.merged(tabs.flatMap(\.dated))
	}

	func needsMore(reaching date: Date) -> Bool {
		tabs.contains { $0.continuation != nil && $0.oldestDate > date }
	}

	static func load(channelID: String) async throws -> ChannelFeed {
		async let feed = try? RSSFeedClient.videos(channelID: channelID)
		async let page = InnerTubeClient.shared.channelPage(id: channelID)
		do {
			let page = try await page
			let feed = await feed ?? []
			let dates = Dictionary(feed.compactMap { video in video.publishedAt.map { (video.id, $0) } }) { first, _ in first }
			await OriginalTitles.shared.learn(fromFeed: feed, listed: page.videos)
			var tabs: [VideoPage] = []
			for tab in page.tabs {
				tabs.append(await OriginalTitles.shared.applied(to: tab))
			}
			return ChannelFeed(channel: page.channel, pages: tabs, exactDates: dates)
		} catch {
			guard let feed = await feed else { throw error }
			let videos = await VideoDetailsCache.shared.applyKnownDurations(to: feed)
			return ChannelFeed(channel: nil, pages: [VideoPage(videos: videos, continuation: nil)], exactDates: [:])
		}
	}

	/// Every channel at once: on HTTP/2 the requests share one connection, so there's no point in queueing them.
	/// Channels that fail are left out.
	static func load(channelIDs: [String]) async -> [String: ChannelFeed] {
		await withTaskGroup(of: (String, ChannelFeed?).self) { group in
			for id in channelIDs {
				group.addTask { (id, try? await load(channelID: id)) }
			}
			var feeds: [String: ChannelFeed] = [:]
			for await (id, feed) in group {
				feeds[id] = feed
			}
			return feeds
		}
	}

	/// The next page of every tab that hasn't reached `date` yet. A tab that fails ends there,
	/// so that it can't hold back the other channels.
	func loadingMore(reaching date: Date) async -> ChannelFeed {
		guard let channel else { return self }
		var pages = tabs.map { VideoPage(videos: $0.listed, continuation: $0.continuation) }
		await withTaskGroup(of: (Int, VideoPage?).self) { group in
			for (index, tab) in tabs.enumerated() {
				guard let token = tab.continuation, tab.oldestDate > date else { continue }
				group.addTask { (index, try? await InnerTubeClient.shared.videos(continuation: token, channel: channel)) }
			}
			for await (index, page) in group {
				pages[index] = VideoPage(videos: pages[index].videos + (page?.videos ?? []), continuation: page?.continuation)
			}
		}
		// The whole tab is dated again: a page can continue a group of equal dates that the previous one ended with.
		return ChannelFeed(channel: channel, pages: pages, exactDates: exactDates)
	}

	/// The feed's dates are exact. The others are relative ("1 giorno fa" is anything from 24 to 47 hours ago),
	/// and a tab lists its videos about newest first, so they can't be newer than any date above them.
	private static func dated(_ videos: [Video], by exactDates: [String: Date]) -> [Video] {
		var videos = videos
		// What's live or upcoming goes on top regardless, and the feed dates it when it was created.
		let indices = videos.indices.filter { !videos[$0].isLive && videos[$0].scheduledAt == nil }
		var oldestAbove = Date.distantFuture
		for index in indices {
			if let exact = exactDates[videos[index].id] {
				videos[index].publishedAt = exact
			} else if let relative = videos[index].publishedAt {
				videos[index].publishedAt = min(relative, oldestAbove)
			}
			if let date = videos[index].publishedAt { oldestAbove = min(oldestAbove, date) }
		}

		// A busy channel has dozens of videos on one relative date, and they'd go all above or all below
		// the other channels' videos of that day. They're spread instead, down to the next date in the tab.
		let relative = indices.filter { exactDates[videos[$0].id] == nil && videos[$0].publishedAt != nil }
		var start = 0
		while start < relative.count {
			guard let top = videos[relative[start]].publishedAt else { break }
			var end = start
			while end + 1 < relative.count, relative[end + 1] == relative[end] + 1, videos[relative[end + 1]].publishedAt == top {
				end += 1
			}
			let next = indices.first { $0 > relative[end] }.flatMap { videos[$0].publishedAt }
			if end > start, let next, next < top {
				let step = top.timeIntervalSince(next) / Double(end - start + 1)
				for (offset, index) in relative[start...end].enumerated() {
					videos[index].publishedAt = top.addingTimeInterval(-step * Double(offset))
				}
			}
			start = end + 1
		}
		return videos
	}
}

/// A channel's latest 15 videos, from its RSS feed.
enum RSSFeedClient {
	static func videos(channelID: String) async throws -> [Video] {
		var components = URLComponents(string: "https://www.youtube.com/feeds/videos.xml")!
		components.queryItems = [
			URLQueryItem(name: "channel_id", value: channelID),
			// YouTube's CDN keeps a feed for up to 15 minutes, which hides new videos. A new URL skips it.
			URLQueryItem(name: "_", value: String(Int(Date.now.timeIntervalSince1970))),
		]
		var request = URLRequest(url: components.url!)
		request.cachePolicy = .reloadIgnoringLocalCacheData
		request.timeoutInterval = InnerTubeClient.timeout

		let (data, response) = try await URLSession.shared.data(for: request)
		if let status = (response as? HTTPURLResponse)?.statusCode, status != 200 {
			throw InnerTubeError.http(status)
		}
		let parser = RSSParser(channelID: channelID)
		return parser.parse(data)
	}
}

private final class RSSParser: NSObject, XMLParserDelegate {
	private let channelID: String
	private var videos: [Video] = []
	private var entry: [String: String]?
	private var channelName = ""
	private var text = ""
	private var isShort = false
	private var thumbnail: URL?
	private var views: Int?

	private let dateFormatter = ISO8601DateFormatter()

	init(channelID: String) {
		self.channelID = channelID
	}

	func parse(_ data: Data) -> [Video] {
		let parser = XMLParser(data: data)
		parser.delegate = self
		parser.parse()
		return videos
	}

	func parser(
		_ parser: XMLParser,
		didStartElement name: String,
		namespaceURI: String?,
		qualifiedName: String?,
		attributes: [String: String]
	) {
		text = ""
		switch name {
		case "entry":
			entry = [:]
			isShort = false
			thumbnail = nil
			views = nil
		case "link" where entry != nil:
			isShort = attributes["href"]?.contains("/shorts/") ?? false
		case "media:thumbnail":
			thumbnail = attributes["url"].flatMap(URL.init(string:))
		case "media:statistics":
			views = attributes["views"].flatMap(Int.init)
		default:
			break
		}
	}

	func parser(_ parser: XMLParser, foundCharacters string: String) {
		text += string
	}

	func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
		switch name {
		case "yt:videoId", "title", "published":
			entry?[name] = text
		case "name":
			if channelName.isEmpty { channelName = text }
		case "entry":
			if !isShort, let entry, let id = entry["yt:videoId"], let title = entry["title"] {
				videos.append(Video(
					id: id,
					title: title,
					channelID: channelID,
					channelName: channelName,
					thumbnailURL: thumbnail,
					views: views.map(Format.views),
					publishedAt: entry["published"].flatMap(dateFormatter.date(from:))
				))
			}
			entry = nil
		default:
			break
		}
	}
}
