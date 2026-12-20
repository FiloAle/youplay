import Foundation

/// Turns InnerTube responses into models. Keys are searched at any depth, since their nesting changes often.
enum InnerTubeParser {
	/// Goes through the sections in order, since their order is YouTube's relevance. Shorts and playlists are skipped.
	static func searchPage(in response: JSONValue) -> SearchPage {
		let sections = response.first("sectionListRenderer")?["contents"]?.array
			?? response.first("appendContinuationItemsAction")?["continuationItems"]?.array
			?? []
		let items = sections
			.flatMap { $0["itemSectionRenderer"]?["contents"]?.array ?? [] }
			.flatMap(searchItems)

		var seen = Set<String>()
		return SearchPage(
			items: items.filter { seen.insert($0.id).inserted },
			continuation: sections.last?["continuationItemRenderer"]?.first("token")?.string
		)
	}

	private static func searchItems(from result: JSONValue) -> [SearchItem] {
		if let renderer = result["channelRenderer"] {
			return channel(fromRenderer: renderer).map { [.channel($0)] } ?? []
		}
		if let renderer = result["videoRenderer"] {
			return video(fromRenderer: renderer).map { [.video($0)] } ?? []
		}
		// A group of videos within the results, like a channel's latest ones.
		if let shelf = result["shelfRenderer"] {
			return shelf.all("videoRenderer").compactMap(video(fromRenderer:)).map { .video($0) }
		}
		return []
	}

	private static func channel(fromRenderer renderer: JSONValue) -> Channel? {
		guard
			let id = renderer["channelId"]?.string,
			let name = renderer["title"]?.text,
			!name.isEmpty
		else { return nil }
		// The subscriber count may be in either field, with the handle in the other.
		let subscribers = [renderer["videoCountText"], renderer["subscriberCountText"]]
			.compactMap { $0?.text }
			.first(where: isSubscriberCount)
		return Channel(
			id: id,
			name: name,
			thumbnail: renderer["thumbnail"]?["thumbnails"]?.largestImageURL?.absoluteString,
			subscribers: subscribers,
			description: renderer["descriptionSnippet"]?.text
		)
	}

	private static func video(fromRenderer renderer: JSONValue) -> Video? {
		let owner = renderer["ownerText"]?["runs"]?.array.first
		guard
			let id = renderer["videoId"]?.string,
			let title = renderer["title"]?.text,
			let channelID = owner?.first("browseId")?.string,
			let channelName = owner?["text"]?.string,
			renderer["navigationEndpoint"]?["reelWatchEndpoint"] == nil
		else { return nil }

		let badges = renderer["badges"]?.array.compactMap { $0.first("label")?.string } ?? []
		if badges.contains(where: isMembersOnly) { return nil }

		let duration = renderer["lengthText"]?.text
		let scheduledAt = scheduledStart(of: renderer)

		return Video(
			id: id,
			title: title,
			channelID: channelID,
			channelName: channelName,
			thumbnailURL: renderer["thumbnail"]?["thumbnails"]?.largestImageURL,
			duration: duration,
			views: (renderer["shortViewCountText"] ?? renderer["viewCountText"])?.text,
			publishedAt: renderer["publishedTimeText"]?.text.flatMap(Format.date(fromRelative:)),
			scheduledAt: scheduledAt,
			// Without a duration or a schedule, it's live right now.
			isLive: duration == nil && scheduledAt == nil
		)
	}

	static func channel(id: String, in response: JSONValue) -> Channel {
		let metadata = response.first("channelMetadataRenderer")
		return Channel(
			id: id,
			name: metadata?["title"]?.string ?? "",
			thumbnail: metadata?["avatar"]?["thumbnails"]?.largestImageURL?.absoluteString,
			subscribers: response.all("metadataParts")
				.flatMap(\.array)
				.compactMap { $0["text"]?.text }
				.first(where: isSubscriberCount),
			description: metadata?["description"]?.string
		)
	}

	static func videoPage(in response: JSONValue, channel: Channel) -> VideoPage {
		// Only the grid: a channel with no live tab answers with its home, which holds other things.
		guard let items = response.first("richGridRenderer") ?? response.first("appendContinuationItemsAction") else {
			return VideoPage(videos: [], continuation: nil)
		}
		return VideoPage(
			videos: items.all("videoWithContextRenderer").compactMap { video(from: $0, channel: channel) },
			continuation: items.all("continuationItemRenderer").last?.first("token")?.string
		)
	}

	/// The suggestions next to a video, from the desktop site, which unlike the mobile one dates them.
	/// Only videos: playlists, Shorts and what hasn't started are left out.
	static func relatedPage(in response: JSONValue) -> VideoPage {
		let items = response.first("secondaryResults")?.first("results")?.array
			?? response.first("appendContinuationItemsAction")?["continuationItems"]?.array
			?? []
		return VideoPage(
			videos: items.compactMap { $0["lockupViewModel"] }.compactMap(video(fromLockup:)),
			continuation: items.last?["continuationItemRenderer"]?.first("token")?.string
		)
	}

	/// The channel is in the first row of the metadata, then come the views and the date, abbreviated ("4 gg fa").
	private static func video(fromLockup lockup: JSONValue) -> Video? {
		guard
			lockup["contentType"]?.string == "LOCKUP_CONTENT_TYPE_VIDEO",
			lockup.first("reelWatchEndpoint") == nil,
			let id = lockup["contentId"]?.string,
			let metadata = lockup["metadata"]?["lockupMetadataViewModel"],
			let title = metadata["title"]?.text,
			// Missing when the video has more than one channel, like a music mix.
			let channelID = metadata["image"]?.first("browseId")?.string
		else { return nil }

		let rows = metadata.first("metadataRows")?.array.map { row in
			row["metadataParts"]?.array.compactMap { $0["text"]?.text } ?? []
		} ?? []
		let parts = rows.dropFirst().flatMap(\.self)
		let badges = lockup.all("thumbnailBadgeViewModel").compactMap { $0["text"]?.string }
			+ lockup.all("badgeViewModel").compactMap { $0["badgeText"]?.string }
		if (badges + parts).contains(where: isMembersOnly) { return nil }

		let duration = badges.first { $0.contains(":") }
		let isLive = badges.contains { ["diretta", "live"].contains(where: $0.lowercased().contains) }
		// Neither a duration nor live: it hasn't started yet.
		guard duration != nil || isLive else { return nil }

		return Video(
			id: id,
			title: title,
			channelID: channelID,
			channelName: rows.first?.first ?? "",
			thumbnailURL: lockup["contentImage"]?["thumbnailViewModel"]?["image"]?["sources"]?.largestImageURL,
			duration: duration,
			views: parts.first { Format.viewCount($0) != nil && Format.date(fromRelative: $0) == nil }.map(Format.views(fromShort:)),
			publishedAt: parts.lazy.compactMap(Format.date(fromRelative:)).first,
			isLive: isLive
		)
	}

	/// Live ones first, then the newest by start or publication. Relative dates are the same for many videos
	/// ("2 settimane fa"), and those keep the order they came in, which is YouTube's.
	static func merged(_ videos: some Sequence<Video>) -> [Video] {
		var seen = Set<String>()
		return videos
			.filter { seen.insert($0.id).inserted }
			.enumerated()
			.sorted { ($0.element.sortDate, $1.offset) > ($1.element.sortDate, $0.offset) }
			.map(\.element)
	}

	static func stream(in response: JSONValue) -> VideoStream? {
		let streaming = response["streamingData"]
		let manifest = streaming?["hlsManifestUrl"]?.string.flatMap(URL.init(string:))
		let formats = streaming?["adaptiveFormats"]?.array.compactMap(adaptiveFormat) ?? []
		guard manifest != nil || !formats.isEmpty else { return nil }
		return VideoStream(
			manifest: manifest,
			formats: formats,
			description: response["videoDetails"]?["shortDescription"]?.string ?? ""
		)
	}

	/// Only what AVPlayer plays from separate files: H.264 and AAC in MP4. Live streams have no index, so they're left out.
	private static func adaptiveFormat(from format: JSONValue) -> AdaptiveFormat? {
		guard
			let url = format["url"]?.string.flatMap(URL.init(string:)),
			let mimeType = format["mimeType"]?.string,
			let codecs = mimeType.split(separator: "\"").dropFirst().first.map(String.init),
			let bitrate = format["bitrate"]?.number,
			let initRange = byteRange(format["initRange"]),
			let indexRange = byteRange(format["indexRange"])
		else { return nil }

		let content: AdaptiveFormat.Content
		if mimeType.hasPrefix("video/mp4"), codecs.hasPrefix("avc1") {
			guard let width = format["width"]?.number, let height = format["height"]?.number else { return nil }
			content = .video(width: Int(width), height: Int(height), frameRate: Int(format["fps"]?.number ?? 30))
		} else if mimeType.hasPrefix("audio/mp4"), codecs.hasPrefix("mp4a") {
			// Without a track, it's the only audio there is.
			let track = format["audioTrack"]
			let id = track?["id"]?.string ?? "default"
			content = .audio(AudioTrack(
				id: id,
				name: track?["displayName"]?.string ?? "Default",
				language: track == nil ? nil : id.split(separator: ".").first.map(String.init),
				isOriginal: track?["audioIsDefault"]?.bool ?? true
			))
		} else {
			return nil
		}
		return AdaptiveFormat(
			url: url,
			codecs: codecs,
			bitrate: Int(bitrate),
			content: content,
			initRange: initRange,
			indexRange: indexRange
		)
	}

	private static func byteRange(_ range: JSONValue?) -> ClosedRange<Int>? {
		guard
			let start = range?["start"]?.string.flatMap(Int.init),
			let end = range?["end"]?.string.flatMap(Int.init),
			start <= end
		else { return nil }
		return start...end
	}

	static func details(in response: JSONValue) -> VideoDetails {
		let details = response["videoDetails"]
		let seconds = details?["lengthSeconds"]?.string.flatMap(Int.init) ?? 0
		let start = response.first("scheduledStartTime")?.string.flatMap(TimeInterval.init).map(Date.init(timeIntervalSince1970:))
		let isUpcoming = details?["isUpcoming"]?.bool ?? false
		return VideoDetails(
			duration: seconds > 0 ? Format.duration(seconds: seconds) : nil,
			scheduledAt: isUpcoming ? start : nil,
			isLive: details?["isLive"]?.bool ?? false
		)
	}

	/// A video of a channel tab, as the mobile site lists it.
	private static func video(from renderer: JSONValue, channel: Channel) -> Video? {
		guard
			let id = renderer["videoId"]?.string,
			let title = renderer["headline"]?.text
		else { return nil }

		let badges = renderer.all("metadataBadgeRenderer").flatMap { [$0["label"]?.string, $0["style"]?.string].compactMap(\.self) }
		if badges.contains(where: isMembersOnly) { return nil }

		return Video(
			id: id,
			title: title,
			channelID: channel.id,
			channelName: channel.name,
			thumbnailURL: renderer["thumbnail"]?["thumbnails"]?.largestImageURL,
			duration: renderer["lengthText"]?.text,
			views: renderer["shortViewCountText"]?.text,
			publishedAt: renderer["publishedTimeText"]?.text.flatMap(Format.date(fromRelative:)),
			scheduledAt: scheduledStart(of: renderer),
			isLive: renderer.first("thumbnailOverlayTimeStatusRenderer")?["style"]?.string == "LIVE"
		)
	}

	private static func scheduledStart(of renderer: JSONValue) -> Date? {
		renderer["upcomingEventData"]?["startTime"]?.string
			.flatMap(TimeInterval.init)
			.map(Date.init(timeIntervalSince1970:))
	}

	private static func isSubscriberCount(_ text: String) -> Bool {
		let lowercased = text.lowercased()
		return lowercased.contains("iscritt") || lowercased.contains("subscriber")
	}

	private static func isMembersOnly(_ text: String) -> Bool {
		let lowercased = text.lowercased()
		return ["member", "abbonat", "sponsor"].contains(where: lowercased.contains)
	}
}
