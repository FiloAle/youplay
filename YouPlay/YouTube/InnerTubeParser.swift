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
		let scheduledAt = renderer["upcomingEventData"]?["startTime"]?.string
			.flatMap(TimeInterval.init)
			.map(Date.init(timeIntervalSince1970:))
		// Without a duration or a schedule it's live right now, which channel pages leave out too.
		guard duration != nil || scheduledAt != nil else { return nil }

		return Video(
			id: id,
			title: title,
			channelID: channelID,
			channelName: channelName,
			thumbnailURL: renderer["thumbnail"]?["thumbnails"]?.largestImageURL,
			duration: duration,
			views: (renderer["shortViewCountText"] ?? renderer["viewCountText"])?.text,
			publishedAt: renderer["publishedTimeText"]?.text.flatMap(Format.date(fromRelative:)),
			scheduledAt: scheduledAt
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
		// The first page holds other continuations too (e.g. the "about" panel), so look inside the grid.
		let items = response.first("richGridRenderer") ?? response.first("appendContinuationItemsAction") ?? response
		return VideoPage(
			videos: items.all("lockupViewModel").compactMap { video(from: $0, channel: channel) },
			continuation: items.all("continuationItemRenderer").last?.first("token")?.string
		)
	}

	static func merged(_ videos: [Video]) -> [Video] {
		var seen = Set<String>()
		return videos
			.filter { seen.insert($0.id).inserted }
			.sorted { ($0.scheduledAt ?? $0.publishedAt ?? .distantPast) > ($1.scheduledAt ?? $1.publishedAt ?? .distantPast) }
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

	private static func video(from lockup: JSONValue, channel: Channel) -> Video? {
		guard
			lockup["contentType"]?.string == "LOCKUP_CONTENT_TYPE_VIDEO",
			let id = lockup["contentId"]?.string,
			let metadata = lockup["metadata"]?["lockupMetadataViewModel"],
			let title = metadata["title"]?.text
		else { return nil }

		let parts = metadata.all("metadataParts").flatMap(\.array).compactMap { $0["text"]?.text }
		let badges = lockup.all("thumbnailBadgeViewModel").compactMap { $0["text"]?.string }
			+ lockup.all("badgeViewModel").compactMap { $0["badgeText"]?.string }

		if badges.contains(where: isMembersOnly) || parts.contains(where: isMembersOnly) { return nil }

		let scheduledAt = parts.lazy.compactMap(Format.date(fromScheduled:)).first
		let duration = badges.first { $0.contains(":") }
		// Without a duration or a schedule it's live right now, which channel pages leave out.
		guard duration != nil || scheduledAt != nil else { return nil }

		return Video(
			id: id,
			title: title,
			channelID: channel.id,
			channelName: channel.name,
			thumbnailURL: lockup["contentImage"]?["thumbnailViewModel"]?["image"]?["sources"]?.smallestImageURL,
			duration: duration,
			views: parts.first { $0.contains("visualizzazion") },
			publishedAt: parts.lazy.compactMap(Format.date(fromRelative:)).first,
			scheduledAt: scheduledAt
		)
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
