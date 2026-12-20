import SwiftUI

/// Everything below the video in the full-page player.
struct PlayerDetails: View {
	let video: Video

	@Environment(PlayerModel.self) private var player
	@Environment(SubscriptionStore.self) private var subscriptions
	@Environment(AppRouter.self) private var router
	@State private var related: [Video] = []
	@State private var isLoadingRelated = true
	/// What `related` was loaded for. Full screen takes the page off screen, and its tasks run again on the way
	/// back: the videos already there stay, rather than being fetched again.
	@State private var relatedKey: RelatedKey?
	@State private var fetchedChannel: Channel?

	private static let maxRelatedVideos = 30

	var body: some View {
		// A stack rather than a List, so that expanding the description animates smoothly.
		ContentStack {
			// One block, so that the rows below the description move with it as it expands.
			VStack(alignment: .leading, spacing: Spacing.lg) {
				titleBlock
				description
				channelButton
			}
			.contentRow(top: Spacing.lg)

			if !related.isEmpty {
				SectionTitle(title: "Altro da \(relatedCategory ?? channel.name)")
				// Within a single channel, repeating its name on every row adds nothing.
				ForEach(related) { VideoRow(video: $0, showsChannel: relatedCategory != nil) }
			} else if isLoadingRelated {
				SectionTitleSkeleton()
				ForEach(0..<Metrics.skeletonRelatedRows, id: \.self) { _ in VideoRowSkeleton() }
			}
		}
		.contentMargins(.bottom, Spacing.xl, for: .scrollContent)
		.id(video.id)
		.task(id: video.channelID) { await loadChannel() }
		.task(id: currentRelatedKey) { await loadRelated(for: currentRelatedKey) }
	}

	private var titleBlock: some View {
		VStack(alignment: .leading, spacing: Spacing.xs) {
			Text(video.title)
				.font(Typography.title)
				.foregroundStyle(Palette.textPrimary)
			if let metadata {
				Text(metadata)
					.font(Typography.metadata)
					.foregroundStyle(Palette.textSecondary)
			}
		}
		.frame(maxWidth: .infinity, alignment: .leading)
	}

	private var channelButton: some View {
		Button {
			router.open(ChannelRoute(id: video.channelID, name: video.channelName), collapsing: player)
		} label: {
			HStack(spacing: Spacing.sm) {
				ChannelRow(channel: channel, avatarSize: Metrics.smallAvatar)
					.frame(maxWidth: .infinity, alignment: .leading)
				Image(systemName: "chevron.right")
					.font(Typography.metadata)
					.foregroundStyle(Palette.textSecondary)
			}
			.contentShape(.rect)
		}
		.buttonStyle(RowButtonStyle())
	}

	/// While loading it keeps the box's space, so that the rows below don't jump when the text arrives.
	@ViewBuilder
	private var description: some View {
		if let description = player.description {
			if !description.isEmpty {
				ExpandableText(text: description)
			}
		} else {
			ExpandableTextSkeleton()
		}
	}

	private var metadata: String? {
		let parts = [video.views, video.publishedAt.map(Format.relative)].compactMap(\.self)
		return parts.isEmpty ? nil : parts.joined(separator: " • ")
	}

	/// What's known right away is shown first, then the data fetched from YouTube takes over.
	private var channel: Channel {
		subscriptions.channel(id: video.channelID)
			?? fetchedChannel.flatMap { $0.id == video.channelID ? $0 : nil }
			?? Channel(id: video.channelID, name: video.channelName)
	}

	private var relatedCategory: String? {
		subscriptions.channel(id: video.channelID)?.category
	}

	private var relatedChannelIDs: [String] {
		guard let relatedCategory else { return [video.channelID] }
		return subscriptions.channels.filter { $0.category == relatedCategory }.map(\.id)
	}

	private func loadChannel() async {
		if let followed = subscriptions.channel(id: video.channelID), followed.avatarURL != nil { return }
		if let channel = try? await InnerTubeClient.shared.channel(id: video.channelID), !Task.isCancelled {
			fetchedChannel = channel
		}
	}

	private var currentRelatedKey: RelatedKey {
		RelatedKey(videoID: video.id, channelIDs: relatedChannelIDs)
	}

	private func loadRelated(for key: RelatedKey) async {
		guard key != relatedKey else { return }
		related = []
		isLoadingRelated = true
		defer {
			if !Task.isCancelled {
				isLoadingRelated = false
				relatedKey = key
			}
		}
		let feeds = await ChannelFeed.load(channelIDs: key.channelIDs)
		let videos = InnerTubeParser.merged(key.channelIDs.flatMap { feeds[$0]?.videos ?? [] })
		guard !Task.isCancelled else { return }
		related = Array(videos.filter { $0.id != video.id }.prefix(Self.maxRelatedVideos))
	}
}

private struct RelatedKey: Hashable {
	let videoID: String
	let channelIDs: [String]
}
