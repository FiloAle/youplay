import SwiftUI

/// Placeholders shaped like the content they stand for, while it loads. Each one is built from the same
/// fonts and frames as the real view, so nothing moves when the content arrives.

/// One line of text in `font`, as tall as the real line and `fraction` of the available width,
/// from the leading edge or, for text aligned to the end of a row, from the trailing one.
struct SkeletonLine: View {
	let font: Font
	var fraction: CGFloat = 1
	var alignment = Alignment.leading

	var body: some View {
		Text(verbatim: " ")
			.font(font)
			.frame(maxWidth: .infinity)
			.hidden()
			.overlay(alignment: .leading) {
				GeometryReader { proxy in
					// Taller than a capital letter and shorter than the line, like text set in that font.
					Capsule()
						.fill(Palette.placeholder)
						.frame(width: proxy.size.width * fraction, height: proxy.size.height * 0.62)
						.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
				}
			}
	}
}

/// Matches `VideoRow`, as a list row.
struct VideoRowSkeleton: View {
	var body: some View {
		VStack(alignment: .leading, spacing: Spacing.sm) {
			RoundedRectangle(cornerRadius: Radius.lg, style: .continuous)
				.fill(Palette.placeholder)
				.aspectRatio(16 / 9, contentMode: .fit)
			VStack(alignment: .leading, spacing: 0) {
				SkeletonLine(font: Typography.cardTitle, fraction: 0.92)
				SkeletonLine(font: Typography.cardTitle, fraction: 0.55)
			}
			.padding(.trailing, Metrics.moreMenuWidth + Spacing.xs)
			// The channel's name, and the date at the end of the row.
			HStack(spacing: Spacing.sm) {
				SkeletonLine(font: Typography.metadata, fraction: 0.55)
				SkeletonLine(font: Typography.metadata, fraction: 0.4, alignment: .trailing)
			}
		}
		.skeleton()
		.contentRow(top: Spacing.md, bottom: Spacing.md)
	}
}

/// Matches `ChannelRow` in a list.
struct ChannelRowSkeleton: View {
	var body: some View {
		HStack(spacing: Spacing.md) {
			Circle()
				.fill(Palette.placeholder)
				.frame(width: Metrics.avatar, height: Metrics.avatar)
			VStack(alignment: .leading, spacing: Spacing.xxs) {
				SkeletonLine(font: Typography.rowTitle, fraction: 0.5)
				SkeletonLine(font: Typography.metadata, fraction: 0.3)
			}
		}
		.skeleton()
		.contentRow()
	}
}

/// A section title, for a group of rows still loading.
struct SectionTitleSkeleton: View {
	var body: some View {
		SkeletonLine(font: Typography.sectionTitle, fraction: 0.4)
			.skeleton()
			.contentRow(top: Spacing.xl, bottom: Spacing.xs)
	}
}

/// Lines of text in a box, like `ExpandableText` collapsed.
struct ExpandableTextSkeleton: View {
	var body: some View {
		VStack(alignment: .leading, spacing: 0) {
			SkeletonLine(font: Typography.body)
			SkeletonLine(font: Typography.body, fraction: 0.95)
			SkeletonLine(font: Typography.body, fraction: 0.6)
		}
		.padding(Spacing.md)
		.background(Palette.surface, in: .rect(cornerRadius: Radius.lg, style: .continuous))
		.skeleton()
	}
}

extension View {
	/// Marks a placeholder: it gently pulses, unless Reduce Motion is on, and VoiceOver reads it as loading.
	func skeleton() -> some View {
		modifier(SkeletonEffect())
	}
}

private struct SkeletonEffect: ViewModifier {
	@Environment(\.accessibilityReduceMotion) private var reduceMotion

	func body(content: Content) -> some View {
		Group {
			if reduceMotion {
				content
			} else {
				content.phaseAnimator([1, Metrics.skeletonDimmedOpacity]) { view, opacity in
					view.opacity(opacity)
				} animation: { _ in
					Motion.skeletonPulse
				}
			}
		}
		.allowsHitTesting(false)
		.accessibilityElement(children: .ignore)
		.accessibilityLabel("Caricamento")
	}
}
