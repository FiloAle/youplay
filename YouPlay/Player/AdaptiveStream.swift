import AVFoundation
import UniformTypeIdentifiers

/// An HLS stream made from a video's adaptive formats, for when YouTube's manifest doesn't play.
/// The playlists are written here and handed to AVPlayer through a custom scheme. Segments come straight from YouTube,
/// as byte ranges of each format's file, found in its segment index.
final class AdaptiveStream: NSObject, AVAssetResourceLoaderDelegate, Sendable {
	private static let scheme = "youplay-adaptive"

	private let videos: [AdaptiveFormat]
	/// The original first, then the dubs.
	private let audios: [(format: AdaptiveFormat, track: AudioTrack)]

	/// Fails without both video and audio.
	init?(formats: [AdaptiveFormat]) {
		videos = formats.filter { $0.audioTrack == nil }
		// YouTube has each language in a smaller file too, for slow networks: only the best one is kept.
		let tracks = formats.compactMap { format in format.audioTrack.map { (format: format, track: $0) } }
		audios = Dictionary(grouping: tracks, by: \.track.id)
			.values
			.compactMap { $0.max { $0.format.bitrate < $1.format.bitrate } }
			.sorted { ($0.track.isOriginal ? 0 : 1, $0.track.name) < ($1.track.isOriginal ? 0 : 1, $1.track.name) }
		guard !videos.isEmpty, !audios.isEmpty else { return nil }
	}

	/// Keeps a reference to this stream only weakly, so it needs to be kept alive while the asset plays.
	func makeAsset() -> AVURLAsset {
		let asset = AVURLAsset(url: Self.url("master"))
		asset.resourceLoader.setDelegate(self, queue: .global(qos: .userInitiated))
		return asset
	}

	func resourceLoader(
		_ resourceLoader: AVAssetResourceLoader,
		shouldWaitForLoadingOfRequestedResource loadingRequest: AVAssetResourceLoadingRequest
	) -> Bool {
		guard let url = loadingRequest.request.url, url.scheme == Self.scheme else { return false }
		Task {
			do {
				loadingRequest.respond(withPlaylist: try await playlist(named: url.deletingPathExtension().lastPathComponent))
			} catch {
				loadingRequest.finishLoading(with: error)
			}
		}
		return true
	}

	// MARK: Playlists

	/// Media playlists are named after their index: videos first, then audios.
	private func playlist(named name: String) async throws -> String {
		if name == "master" { return masterPlaylist }
		let formats = videos + audios.map(\.format)
		guard let index = Int(name), formats.indices.contains(index) else { throw URLError(.fileDoesNotExist) }
		return try await mediaPlaylist(of: formats[index])
	}

	private var masterPlaylist: String {
		var lines = ["#EXTM3U", "#EXT-X-VERSION:7", "#EXT-X-INDEPENDENT-SEGMENTS"]
		for (offset, (_, track)) in audios.enumerated() {
			let attributes = [
				"TYPE=AUDIO",
				"GROUP-ID=\"audio\"",
				"NAME=\(Self.quoted(track.name))",
				track.language.map { "LANGUAGE=\(Self.quoted($0))" },
				"DEFAULT=\(offset == 0 ? "YES" : "NO")",
				"AUTOSELECT=YES",
				"URI=\"\(Self.url(videos.count + offset))\"",
			]
			lines.append("#EXT-X-MEDIA:" + attributes.compactMap(\.self).joined(separator: ","))
		}

		let audioBitrate = audios.map(\.format.bitrate).max() ?? 0
		for (index, video) in videos.enumerated() {
			guard case .video(let width, let height, let frameRate) = video.content else { continue }
			let attributes = [
				"BANDWIDTH=\(video.bitrate + audioBitrate)",
				"CODECS=\"\(video.codecs),\(audios[0].format.codecs)\"",
				"RESOLUTION=\(width)x\(height)",
				"FRAME-RATE=\(frameRate)",
				"AUDIO=\"audio\"",
			]
			lines += ["#EXT-X-STREAM-INF:" + attributes.joined(separator: ","), Self.url(index).absoluteString]
		}
		return lines.joined(separator: "\n")
	}

	private func mediaPlaylist(of format: AdaptiveFormat) async throws -> String {
		let segments = try await SegmentIndex.load(for: format).segments
		let url = format.url.absoluteString
		let longest = segments.map(\.duration).max() ?? 1
		var lines = [
			"#EXTM3U",
			"#EXT-X-VERSION:7",
			"#EXT-X-PLAYLIST-TYPE:VOD",
			"#EXT-X-TARGETDURATION:\(Int(longest.rounded(.up)))",
			"#EXT-X-MAP:URI=\"\(url)\",BYTERANGE=\"\(format.initRange.count)@\(format.initRange.lowerBound)\"",
		]
		for segment in segments {
			lines += ["#EXTINF:\(segment.duration),", "#EXT-X-BYTERANGE:\(segment.length)@\(segment.offset)", url]
		}
		lines.append("#EXT-X-ENDLIST")
		return lines.joined(separator: "\n")
	}

	private static func url(_ name: some CustomStringConvertible) -> URL {
		URL(string: "\(scheme)://stream/\(name).m3u8")!
	}

	/// Quotes can't be escaped in a playlist's attribute.
	private static func quoted(_ value: String) -> String {
		"\"\(value.replacingOccurrences(of: "\"", with: "'"))\""
	}
}

private extension AVAssetResourceLoadingRequest {
	func respond(withPlaylist playlist: String) {
		let data = Data(playlist.utf8)
		contentInformationRequest?.contentType = UTType.m3uPlaylist.identifier
		contentInformationRequest?.contentLength = Int64(data.count)
		contentInformationRequest?.isByteRangeAccessSupported = false
		dataRequest?.respond(with: data)
		finishLoading()
	}
}
