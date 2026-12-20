import Foundation

struct Video: Identifiable, Hashable, Sendable {
	let id: String
	let title: String
	let channelID: String
	let channelName: String
	let thumbnailURL: URL?
	var duration: String?
	var views: String?
	var publishedAt: Date?
	var scheduledAt: Date?
	var isLive = false

	/// Where it goes in a list sorted newest first: live ones on top, upcoming ones by their start.
	var sortDate: Date {
		isLive ? .distantFuture : scheduledAt ?? publishedAt ?? .distantPast
	}

	/// 1280 pixels wide, which the feeds don't report. A few old videos don't have it.
	var largeThumbnailURL: URL? {
		URL(string: "https://i.ytimg.com/vi/\(id)/hq720.jpg")
	}
}

/// Field names match the backup format of the Expo app, so existing data keeps working.
struct Channel: Identifiable, Hashable, Codable, Sendable {
	let id: String
	var name: String
	var thumbnail: String?
	var subscribers: String?
	var description: String?
	var category: String?

	var avatarURL: URL? {
		thumbnail.flatMap(URL.init(string:))
	}
}

struct ChannelPage: Sendable {
	let channel: Channel
	/// The first page of the videos tab and of the live tab, each newest first.
	let tabs: [VideoPage]

	var videos: [Video] {
		InnerTubeParser.merged(tabs.flatMap(\.videos))
	}

	var continuations: [String] {
		tabs.compactMap(\.continuation)
	}
}

struct VideoPage: Sendable {
	let videos: [Video]
	let continuation: String?
}

struct VideoStream: Sendable {
	/// YouTube's HLS manifest: every quality, and the only way to play a live stream.
	let manifest: URL?
	/// The same video as separate files, for when the manifest lists playlists that don't exist.
	let formats: [AdaptiveFormat]
	let description: String
}

/// One of a video's adaptive streams: video or audio alone, in a fragmented MP4 indexed by a `sidx` box.
struct AdaptiveFormat: Sendable {
	enum Content: Sendable {
		case video(width: Int, height: Int, frameRate: Int)
		case audio(AudioTrack)
	}

	let url: URL
	let codecs: String
	let bitrate: Int
	let content: Content
	let initRange: ClosedRange<Int>
	let indexRange: ClosedRange<Int>

	var audioTrack: AudioTrack? {
		if case .audio(let track) = content { track } else { nil }
	}
}

/// A video's audio in one language: the original, or a dub.
struct AudioTrack: Sendable {
	let id: String
	let name: String
	let language: String?
	let isOriginal: Bool
}

/// What the RSS feed doesn't say about a video.
struct VideoDetails: Codable, Sendable {
	let duration: String?
	let scheduledAt: Date?
	let isLive: Bool
}
