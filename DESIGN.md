# YouPlay design system

Goal: clean, clear, modern, minimal. It should feel like an app made by Apple.

## Rules

1. **Colors come only from `Palette`.** No hex values, `Color.white`, `Color.gray` or `.opacity()` tints in screens or components.
2. **The palette is semantic and built on system colors.** Light mode, dark mode and Increase Contrast then work without extra code.
3. **Text comes only from `Typography`,** which is built on Dynamic Type styles. No fixed font sizes.
4. **Spacing, corners and motion come only from `Spacing`, `Radius` and `Motion`.**
5. **Use the system control first.** `List`, `NavigationStack`, `TabView`, `.searchable`, `ContentUnavailableView`, `Menu`, `Slider`, `AVRoutePickerView` and Liquid Glass come before anything custom. The video player is the exception: AVKit's full screen can't turn only the video in a portrait app, so the player has its own controls and full screen (see `PlayerControls` and `FullScreenViewController`).
6. **A UI pattern used twice becomes a component** in `DesignSystem/Components`.

## Color roles

| Token | Use | System color |
|---|---|---|
| `accent` | App tint: icons in toolbars and menus, buttons, selected tab, live badge | `systemRed` (the current YouPlay red) |
| `background` | Screens, expanded player | `systemBackground` |
| `surface` | Boxes on top of the background | `secondarySystemBackground` |
| `placeholder` | Images and content still loading | `tertiarySystemFill` |
| `textPrimary` | Titles, main text | `label` |
| `textSecondary` | Metadata, descriptions | `secondaryLabel` |
| `videoBackground` | Behind video, in both themes | black |
| `badgeBackground`, `badgeText` | Text and icons on top of images and video, in both themes | black 70%, white |
| `videoScrim` | Dims the video under its controls | black 35% |
| `progressTrack` | The part of the progress bar still to play | white 35% |
| `shadow` | Under the floating mini player | black 30% |

## Spacing rhythm

The closer two things are related, the closer they sit. Each level is visibly larger than the one below it.

| Gap | Between | Token |
|---|---|---|
| 2 pt | Lines of the same metadata | `xxs` |
| 4 pt | A title and its metadata | `xs` |
| 12 pt | A section title and its first row | `xs` + row inset |
| 8 pt | Parts of a video card | `sm` |
| 16 pt | Blocks of a header, adjacent channel rows, screen margins | `lg`, or `contentRow` twice |
| 24 pt | Adjacent video cards | `VideoRow`, `md` twice |
| 32+ pt | Sections | `SectionTitle`, `xl` + row inset |

Every list uses `contentList()`, and every row `contentRow()` or `SectionTitle`, so these gaps can't drift between screens. There are no separators: lists are held together by spacing.

## Components

| Component | Purpose |
|---|---|
| `RemoteImage` | Cached, downsampled image that fills its frame |
| `VideoThumbnail` | A video's 16:9 image with duration or live badge, and the part watched along its bottom edge, full size or compact |
| `VideoBadge` | Duration, schedule or live label on top of a video or its image |
| `Avatar` | Round channel image |
| `VideoRow` | Video in any list as a full-width card, with queue and channel actions. Dimmed to `Metrics.watchedOpacity` once watched, except in the history, which also adds "Rimuovi dalla cronologia" |
| `ChannelRow` | Channel in any list |
| `SectionTitle` | Opens a group of rows, on every screen |
| `screenTitle` | Large title of a main screen, with an optional gray detail on the same line |
| `ExpandableText` | Long text in a box, collapsed to three lines |
| `MoreMenuLabel`, `FirstLineMenu` | The "…" that opens a menu of secondary actions, alone or aligned to a title's first line |
| `VideoControlButton` | Icon in a Liquid Glass circle, readable on top of any video; prominent for play and pause |
| `VideoRowSkeleton`, `ChannelRowSkeleton`, `SectionTitleSkeleton`, `ExpandableTextSkeleton`, `SkeletonLine` | Placeholders shaped like the content they stand for, built from the same fonts and frames |
| `ToastView` | Short confirmation at the top of the screen, clear of the tab bar and the mini player |
| `CategoryMenu` | Picks a followed channel's category |

## Interaction rules

- One primary action per row: tapping a video plays it. Everything else is in its "…" menu, which long press also opens.
- Content that's loading shows skeletons shaped like it, so nothing moves when it arrives. Empty and error states use `ContentUnavailableView`. `ProgressView` is only for actions and video buffering.
- Destructive actions use the `.destructive` role, and are always reachable by swipe or menu, never as a standing button.
- Only animate transform and opacity during the player transition, so it never triggers layout.
