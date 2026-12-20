import Foundation

/// Videos with the title they were uploaded with. InnerTube translates titles into the language it's asked for
/// (Italian here, and any other language would translate the Italian ones), and no list carries the original.
/// oEmbed does, one video at a time, without the bot check: those requests are tiny and go out all at once.
///
/// The RSS feed tells which channels need none: when its titles (the latest 15) match what InnerTube lists,
/// the channel isn't translated. They can't stand in for oEmbed's, though: the feed can be behind a renamed
/// video or one whose title YouTube is testing, so a channel with any difference goes through oEmbed.
actor OriginalTitles {
	static let shared = OriginalTitles()

	private var titles: [String: String] = [:]
	/// Videos oEmbed has no title for, like private and members-only ones: asking again wouldn't change that.
	private var unavailable: Set<String> = []
	private var untranslatedChannels: Set<String> = []

	/// What the RSS feed says about a channel, given the videos InnerTube listed for it.
	func learn(fromFeed feed: [Video], listed: [Video]) {
		let listedTitles = Dictionary(listed.map { ($0.id, $0.title) }) { first, _ in first }
		let compared = feed.compactMap { video in listedTitles[video.id].map { $0 == video.title } }
		guard let channelID = feed.first?.channelID, !compared.isEmpty else { return }
		if compared.allSatisfy(\.self) {
			untranslatedChannels.insert(channelID)
		} else {
			untranslatedChannels.remove(channelID)
		}
	}

	/// The same videos, each with its original title. One that can't be looked up keeps the title it had.
	func applied(to videos: [Video]) async -> [Video] {
		let missing = Set(videos.filter { !untranslatedChannels.contains($0.channelID) }.map(\.id))
			.subtracting(titles.keys)
			.subtracting(unavailable)
		if !missing.isEmpty {
			await withTaskGroup(of: (String, Result<String?, Error>).self) { group in
				for id in missing {
					group.addTask { (id, await Result { try await Self.lookUp(id) }) }
				}
				// A request that fails is tried again next time.
				for await (id, result) in group {
					switch result {
					case .success(let title?): titles[id] = title
					case .success(nil): unavailable.insert(id)
					case .failure: break
					}
				}
			}
		}
		return videos.map { video in
			guard let title = titles[video.id], title != video.title else { return video }
			var video = video
			video.title = title
			return video
		}
	}

	func applied(to page: VideoPage) async -> VideoPage {
		VideoPage(videos: await applied(to: page.videos), continuation: page.continuation)
	}

	func applied(to page: SearchPage) async -> SearchPage {
		let videos = page.items.compactMap { item -> Video? in
			if case .video(let video) = item { video } else { nil }
		}
		let originals = Dictionary(await applied(to: videos).map { ($0.id, $0) }) { first, _ in first }
		return SearchPage(
			items: page.items.map { item in
				if case .video(let video) = item, let original = originals[video.id] { .video(original) } else { item }
			},
			continuation: page.continuation
		)
	}

	private static func lookUp(_ videoID: String) async throws -> String? {
		var components = URLComponents(string: "https://www.youtube.com/oembed")!
		components.queryItems = [
			URLQueryItem(name: "url", value: "https://www.youtube.com/watch?v=\(videoID)"),
			URLQueryItem(name: "format", value: "json"),
		]
		var request = URLRequest(url: components.url!)
		request.timeoutInterval = InnerTubeClient.timeout

		let (data, response) = try await URLSession.shared.data(for: request)
		switch (response as? HTTPURLResponse)?.statusCode {
		case 200: return try JSONValue(data: data)["title"]?.string
		case 401, 403, 404: return nil
		case let status: throw InnerTubeError.http(status ?? 0)
		}
	}
}
