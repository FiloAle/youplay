import AVFoundation
import MediaPlayer
import UIKit

/// Lock screen and Control Center: what's playing and the remote commands.
@MainActor
final class NowPlayingController {
	private static let refreshInterval = CMTime(seconds: 5, preferredTimescale: 1)

	/// What the player does when the system asks: these go through the player model, which knows about live streams.
	struct Actions {
		let togglePlayback: @MainActor () -> Void
		let play: @MainActor () -> Void
		let pause: @MainActor () -> Void
		let next: @MainActor () -> Void
		let skip: @MainActor (Double) -> Void
		/// Seconds from the start of the clock's timeline.
		let seek: @MainActor (Double) -> Void
	}

	private nonisolated static let skipInterval = 10.0

	private let player: AVPlayer
	private let clock: PlaybackClock
	private var video: Video?
	private var artwork: MPMediaItemArtwork?
	private var artworkTask: Task<Void, Never>?
	private var timeObserver: Any?

	init(player: AVPlayer, clock: PlaybackClock, actions: Actions) {
		self.player = player
		self.clock = clock
		Self.configureCommands(actions)

		// Covers duration and seeks: between refreshes the system extrapolates from the rate.
		timeObserver = player.addPeriodicTimeObserver(forInterval: Self.refreshInterval, queue: .main) { [weak self] _ in
			MainActor.assumeIsolated { self?.update() }
		}
	}

	func show(_ video: Video) {
		self.video = video
		artwork = nil
		update()

		artworkTask?.cancel()
		guard let url = video.largeThumbnailURL ?? video.thumbnailURL else { return }
		artworkTask = Task {
			// The 16:9 one: the feeds' thumbnail is 4:3, with black bands built into the image.
			guard let image = await ImageLoader.shared.image(for: url, fallback: video.thumbnailURL), !Task.isCancelled else { return }
			artwork = Self.makeArtwork(image)
			update()
		}
	}

	/// Live streams show as live while watched live, and as a track of the part that can be watched again
	/// further back, so that the system's bar moves within it.
	func update() {
		guard let video else { return }
		var info: [String: Any] = [
			MPMediaItemPropertyTitle: video.title,
			MPMediaItemPropertyArtist: video.channelName,
			MPNowPlayingInfoPropertyPlaybackRate: player.rate,
			MPNowPlayingInfoPropertyDefaultPlaybackRate: player.defaultRate,
			MPNowPlayingInfoPropertyIsLiveStream: clock.isAtLiveEdge,
		]
		if !clock.isAtLiveEdge, let timeline = clock.timeline {
			info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = timeline.position
			info[MPMediaItemPropertyPlaybackDuration] = timeline.length
		}
		if let artwork { info[MPMediaItemPropertyArtwork] = artwork }
		MPNowPlayingInfoCenter.default().nowPlayingInfo = info
	}

	func clear() {
		video = nil
		artworkTask?.cancel()
		MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
	}

	// The handlers below run off the main actor, so they must not inherit its isolation.

	private nonisolated static func makeArtwork(_ image: UIImage) -> MPMediaItemArtwork {
		MPMediaItemArtwork(boundsSize: image.size) { _ in image }
	}

	private nonisolated static func configureCommands(_ actions: Actions) {
		let center = MPRemoteCommandCenter.shared()

		center.playCommand.addTarget { _ in
			Task { @MainActor in actions.play() }
			return .success
		}
		center.pauseCommand.addTarget { _ in
			Task { @MainActor in actions.pause() }
			return .success
		}
		center.togglePlayPauseCommand.addTarget { _ in
			Task { @MainActor in actions.togglePlayback() }
			return .success
		}
		center.nextTrackCommand.addTarget { _ in
			Task { @MainActor in actions.next() }
			return .success
		}

		center.skipForwardCommand.preferredIntervals = [NSNumber(value: skipInterval)]
		center.skipForwardCommand.addTarget { _ in
			Task { @MainActor in actions.skip(skipInterval) }
			return .success
		}
		center.skipBackwardCommand.preferredIntervals = [NSNumber(value: skipInterval)]
		center.skipBackwardCommand.addTarget { _ in
			Task { @MainActor in actions.skip(-skipInterval) }
			return .success
		}
		center.changePlaybackPositionCommand.addTarget { event in
			guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
			let position = event.positionTime
			Task { @MainActor in actions.seek(position) }
			return .success
		}
	}
}
