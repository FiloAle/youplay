import AVFoundation
import UIKit

/// Puts what plays in the history. A video counts once it has played for 30 seconds (a tap by mistake doesn't),
/// which also brings one watched before back to the top. The position of a video in the history is kept every few
/// seconds and whenever playback stops, so it can resume from there.
@MainActor
final class HistoryRecorder {
	private static let threshold: Double = 30
	private static let saveInterval: Double = 10
	/// Longer jumps between two ticks are seeks, not playback.
	private static let maximumStep: Double = 3

	private let history: HistoryStore
	private let player: AVPlayer
	private let clock: PlaybackClock

	private var video: Video?
	private var played: Double = 0
	private var lastTime: Double?
	/// Until then the player holds the previous video, or nothing, or hasn't reached the point to resume from:
	/// its time isn't this video's position.
	private var hasStarted = false
	/// This viewing has been added to the history.
	private var isCounted = false
	private var lastSave = Date.distantPast
	/// Played to the end: what follows (the player going back to the start) isn't a new position.
	private var hasFinished = false
	private var timeObserver: Any?
	private var backgroundObserver: NSObjectProtocol?

	init(history: HistoryStore, player: AVPlayer, clock: PlaybackClock) {
		self.history = history
		self.player = player
		self.clock = clock

		timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 1, preferredTimescale: 600), queue: .main) {
			[weak self] _ in
			MainActor.assumeIsolated { self?.tick() }
		}
		backgroundObserver = NotificationCenter.default.addObserver(
			forName: UIApplication.didEnterBackgroundNotification,
			object: nil,
			queue: .main
		) { [weak self] _ in
			MainActor.assumeIsolated { self?.save() }
		}
	}

	/// Where the video was left, if it's in the history and wasn't finished.
	func resumeTime(for video: Video) -> Double? {
		history.entry(for: video.id)?.resumeTime
	}

	/// The previous video keeps the point where it was left.
	func start(_ video: Video) {
		save()
		self.video = video
		played = 0
		lastTime = nil
		hasStarted = false
		isCounted = false
		hasFinished = false
	}

	func stop() {
		save()
		video = nil
	}

	func finish() {
		guard let video, hasStarted, clock.duration > 0 else { return }
		history.updatePosition(of: video.id, to: clock.duration, length: clock.duration)
		hasFinished = true
	}

	/// Keeps the current position, if the video is in the history.
	func save() {
		guard let video, hasStarted, !hasFinished else { return }
		history.updatePosition(of: video.id, to: position, length: length)
		lastSave = .now
	}

	private var position: Double? {
		clock.isLive ? nil : player.currentTime().seconds
	}

	private var length: Double? {
		clock.isLive || clock.duration <= 0 ? nil : clock.duration
	}

	private func tick() {
		guard let video, player.rate > 0 else {
			lastTime = nil
			return
		}
		hasStarted = true
		let time = player.currentTime().seconds
		// What plays while the history is paused doesn't count towards it once it's resumed.
		if !history.isPaused, let lastTime, case let step = time - lastTime, step > 0, step <= Self.maximumStep {
			played += step
		}
		lastTime = time
		// Started again after the end.
		if hasFinished, let length, time < length - Self.maximumStep { hasFinished = false }

		if !isCounted, played >= Self.threshold {
			history.record(video, position: position, length: length)
			isCounted = true
			lastSave = .now
		} else if Date.now.timeIntervalSince(lastSave) >= Self.saveInterval {
			save()
		}
	}
}
