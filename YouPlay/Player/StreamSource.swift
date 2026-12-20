import AVFoundation

/// One way to play a video. Some of YouTube's manifests list playlists that don't exist,
/// which only shows once AVPlayer fails, so the separate formats come next.
enum StreamSource {
	case manifest(URL)
	case adaptive(AdaptiveStream)

	func makeAsset() -> AVURLAsset {
		switch self {
		case .manifest(let url): AVURLAsset(url: url)
		case .adaptive(let stream): stream.makeAsset()
		}
	}
}

extension VideoStream {
	/// In the order they're worth trying.
	var sources: [StreamSource] {
		[manifest.map(StreamSource.manifest), AdaptiveStream(formats: formats).map(StreamSource.adaptive)]
			.compactMap(\.self)
	}
}
