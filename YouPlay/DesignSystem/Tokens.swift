import SwiftUI

/// The only source of colors in the app. See DESIGN.md.
enum Palette {
	static let accent = Color(uiColor: .systemRed)
	static let background = Color(uiColor: .systemBackground)
	static let surface = Color(uiColor: .secondarySystemBackground)
	static let placeholder = Color(uiColor: .tertiarySystemFill)
	static let textPrimary = Color(uiColor: .label)
	static let textSecondary = Color(uiColor: .secondaryLabel)

	// Drawn on top of video and images, so they stay the same in both themes.
	static let videoBackground = Color.black
	static let badgeBackground = Color.black.opacity(0.7)
	static let badgeText = Color.white
	/// Dims the video under its controls.
	static let videoScrim = Color.black.opacity(0.35)
	/// The part of the progress bar still to play.
	static let progressTrack = Color.white.opacity(0.35)
	static let shadow = Color.black.opacity(0.3)
}

enum Typography {
	static let screenTitle = Font.largeTitle.bold()
	static let screenTitleDetail = Font.largeTitle
	/// The screen's title in the bar, once the large one has scrolled away.
	static let inlineTitle = Font.headline
	static let channelName = Font.title2.bold()
	static let title = Font.title3.weight(.semibold)
	static let sectionTitle = Font.headline
	static let cardTitle = Font.callout.weight(.semibold)
	static let rowTitle = Font.subheadline.weight(.semibold)
	static let body = Font.subheadline
	static let metadata = Font.footnote
	static let badge = Font.caption.weight(.semibold).monospacedDigit()
	static let videoControl = Font.footnote.weight(.semibold)
	static let smallVideoControl = Font.caption.weight(.semibold)
	static let prominentVideoControl = Font.title2.weight(.semibold)
	static let secondaryVideoControl = Font.title3.weight(.semibold)
	static let largeVideoControl = Font.title3.weight(.semibold)
	static let largeSecondaryVideoControl = Font.title.weight(.semibold)
	static let skipFeedback = Font.title3.weight(.semibold).monospacedDigit()
	static let largeProminentVideoControl = Font.largeTitle.weight(.semibold)
}

enum Spacing {
	static let xxs: CGFloat = 2
	static let xs: CGFloat = 4
	static let sm: CGFloat = 8
	static let md: CGFloat = 12
	static let lg: CGFloat = 16
	static let xl: CGFloat = 24
}

enum Metrics {
	static let moreMenuWidth: CGFloat = 32
	static let compactThumbnailWidth: CGFloat = 112
	static let avatar: CGFloat = 44
	static let smallAvatar: CGFloat = 36
	static let channelAvatar: CGFloat = 80
	static let minimumTouchTarget: CGFloat = 44
	/// Height of the navigation bar and of its buttons.
	static let toolbarHeight: CGFloat = 44
	static let videoControl: CGFloat = 34
	/// In the mini player, where the video is small.
	static let smallVideoControl: CGFloat = 28
	static let secondaryVideoControl: CGFloat = 44
	static let prominentVideoControl: CGFloat = 60
	/// In full screen, where the video is much bigger.
	static let largeVideoControl: CGFloat = 52
	static let largeSecondaryVideoControl: CGFloat = 64
	static let largeProminentVideoControl: CGFloat = 84
	static let progressTrack: CGFloat = 3
	static let progressThumb: CGFloat = 12
	/// How far a finger moves on the progress bar before it counts as a drag.
	static let scrubMinimumDistance: CGFloat = 8
	static let disabledOpacity = 0.4
	static let skeletonDimmedOpacity = 0.5
	/// A video already watched, in any list but the history.
	static let watchedOpacity = 0.7
	/// Enough placeholder rows to fill a screen.
	static let skeletonVideoRows = 4
	static let skeletonRelatedRows = 2
	static let shadowRadius: CGFloat = 12
}

enum Radius {
	static let sm: CGFloat = 6
	static let md: CGFloat = 10
	static let lg: CGFloat = 14
}

enum Motion {
	static let standard = Animation.smooth(duration: 0.25)

	/// Of a bar's title coming in or out, as iOS 27 moves its own.
	static let barTitle = Animation.smooth(duration: 0.45)

	/// Of the player's transitions: expanding, collapsing, full screen.
	static let transitionDuration: TimeInterval = 0.38

	/// The full screen controls stay still while the video turns, so they're only seen once it's there:
	/// they fade out as it leaves and in as it lands.
	static let fullScreenControlsFade: TimeInterval = 0.12

	/// Critically damped: the player settles without bouncing and keeps the speed of the finger.
	static func player(velocity: CGFloat = 0) -> Animation {
		.interpolatingSpring(duration: transitionDuration, bounce: 0, initialVelocity: velocity)
	}

	/// How long "+10" stays on the video after a double tap.
	static let skipFeedbackDuration: Duration = .milliseconds(700)

	/// Placeholders fading in and out while content loads.
	static let skeletonPulse = Animation.easeInOut(duration: 0.9)

	/// How long the video's controls stay on screen while it plays.
	static let controlsTimeout: Duration = .seconds(3)
}
