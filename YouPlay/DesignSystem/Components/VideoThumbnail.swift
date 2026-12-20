import SwiftUI

/// A video's 16:9 image with its duration or live badge, and how much of it was watched.
struct VideoThumbnail: View {
	let video: Video
	var isCompact = false

	@Environment(HistoryStore.self) private var history
	@State private var details: VideoDetails?

	var body: some View {
		RemoteImage(url: video.largeThumbnailURL, fallbackURL: video.thumbnailURL)
			.aspectRatio(16 / 9, contentMode: .fit)
			// Inside the image's corners, along its bottom edge.
			.overlay(alignment: .bottom) {
				if let progress = history.entry(for: video.id)?.progress {
					WatchedProgress(value: progress)
				}
			}
			.clipShape(.rect(cornerRadius: isCompact ? Radius.md : Radius.lg, style: .continuous))
			.overlay(alignment: .bottomTrailing) {
				if let badge {
					VideoBadge(text: badge, isLive: isLive, isCompact: isCompact)
						.padding(isCompact ? Spacing.xs : Spacing.sm)
				}
			}
			.task(id: video.id) { await loadDetailsIfNeeded() }
	}

	private var isLive: Bool {
		video.isLive || details?.isLive == true
	}

	private var badge: String? {
		if isLive { return VideoBadge.liveText }
		if let scheduledAt = details?.scheduledAt ?? video.scheduledAt { return Format.upcoming(scheduledAt) }
		return video.duration ?? details?.duration
	}

	/// Waits a moment so that rows scrolled past quickly don't cause any request.
	private func loadDetailsIfNeeded() async {
		guard video.duration == nil, video.scheduledAt == nil, !video.isLive else { return }
		try? await Task.sleep(for: .milliseconds(150))
		guard !Task.isCancelled else { return }
		details = await VideoDetailsCache.shared.details(for: video.id)
	}
}

/// The part of a video that was watched, along the bottom of its image.
private struct WatchedProgress: View {
	let value: Double

	var body: some View {
		Palette.progressTrack
			.frame(height: Metrics.progressTrack)
			.overlay(alignment: .leading) {
				GeometryReader { geometry in
					Palette.accent.frame(width: geometry.size.width * value)
				}
			}
	}
}
