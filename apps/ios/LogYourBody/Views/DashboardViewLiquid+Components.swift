import SwiftUI

// MARK: - Timeline Scrubber Component

struct DashboardTimelineScrubber: View {
    let bodyMetrics: [BodyMetrics]
    @Binding var selectedIndex: Int
    @Binding var timelineMode: TimelineMode

    var body: some View {
        Group {
            if !bodyMetrics.isEmpty {
                ProgressTimelineView(
                    bodyMetrics: bodyMetrics,
                    selectedIndex: $selectedIndex,
                    mode: $timelineMode
                )
                .frame(height: 80)
                .accessibilityIdentifier("dashboard_timeline_scrubber")
            }
        }
    }
}

// MARK: - Launch Timeline

/// Paid Timeline surface locked to photo-scrub v1.1.1.
///
/// One fused photo + recessed slider. Exactly FFMI, Weight, and Body Fat.
/// Share is the only chrome action. Body Score stays off this surface.
struct LaunchTimelineSurface: View {
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let metric: BodyMetrics
    let bodyMetrics: [BodyMetrics]
    @Binding var selectedIndex: Int
    let dateText: String
    let weightValue: String
    let weightCaption: String
    let bodyFatValue: String
    let bodyFatCaption: String
    let ffmiValue: String
    let ffmiCaption: String
    let onTapWeight: () -> Void
    let onTapBodyFat: () -> Void
    let onTapFFMI: () -> Void
    let onShare: (() -> Void)?
    var onAddPhoto: (() -> Void)?

    private let metricTitles = TimelinePhotoScrubLock.visibleMetricTitles

    var body: some View {
        GeometryReader { geometry in
            let stageHeight = min(420, max(280, geometry.size.height * 0.58))

            let content = VStack(alignment: .leading, spacing: 0) {
                fusedPhotoStage
                    .frame(height: stageHeight)

                metricStrip
                    .padding(.top, 16)
            }
            .padding(.horizontal, JovieTokens.compactInset)
            .padding(.top, 4)
            .padding(.bottom, 12)

            ZStack(alignment: .topLeading) {
                launchAccessibilityMarker(id: "launch_timeline_surface", label: "Timeline")

                // At accessibility text sizes the stacked metric cells outgrow the screen; scroll instead of clipping.
                if dynamicTypeSize.isAccessibilitySize {
                    ScrollView(.vertical) {
                        content.frame(width: geometry.size.width, alignment: .top)
                    }
                    .accessibilityIdentifier("launch_timeline_accessibility_scroll")
                } else {
                    content.frame(width: geometry.size.width, height: geometry.size.height, alignment: .top)
                }
            }
        }
    }

    private func launchAccessibilityMarker(id: String, label: String) -> some View {
        Color.clear
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityIdentifier(id)
            .allowsHitTesting(false)
    }

    private var fusedPhotoStage: some View {
        ZStack(alignment: .bottom) {
            photoFill

            LinearGradient(
                colors: [
                    theme.colors.background.opacity(0.08),
                    theme.colors.background.opacity(0.22),
                    theme.colors.background.opacity(0.78)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .allowsHitTesting(false)

            VStack(spacing: 0) {
                stageChrome
                    .padding(.horizontal, 12)
                    .padding(.top, 12)

                Spacer(minLength: 0)

                recessedSlider
                    .padding(.horizontal, 12)
                    .padding(.bottom, 12)
            }
        }
        .background(theme.colors.surface, in: RoundedRectangle(cornerRadius: theme.radius.card, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: theme.radius.card, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(
            PhotoTimelineHUDPolicy.hasUsablePhoto(metric)
                ? "Selected progress photo, \(dateText)"
                : "No progress photo for \(dateText)"
        )
        .accessibilityIdentifier("launch_timeline_stage")
    }

    @ViewBuilder
    private var photoFill: some View {
        if let photoURL = metric.photoUrl, !photoURL.isEmpty {
            CachedAsyncImage(urlString: photoURL) { image in
                image
                    .resizable()
                    .scaledToFill()
            } placeholder: {
                stagePlaceholder
            }
        } else {
            stagePlaceholder
        }
    }

    private var stageChrome: some View {
        DashboardChromeGlass.cluster(spacing: 12) {
            HStack(spacing: 12) {
                Text(dateText)
                    .scaledSystemFont(size: 13, weight: .semibold, relativeTo: .footnote)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .lineLimit(1)
                    .dashboardChromeGlass(in: Capsule(style: .continuous), cornerRadius: 999)

                Spacer(minLength: 0)

                if let onShare {
                    Button(action: onShare) {
                        Image(systemName: "square.and.arrow.up")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(
                                width: TimelinePhotoScrubLock.visibleControlPointSize,
                                height: TimelinePhotoScrubLock.visibleControlPointSize
                            )
                            .dashboardChromeGlass(in: Circle(), cornerRadius: 16)
                    }
                    .frame(width: JovieTokens.minimumHitTarget, height: JovieTokens.minimumHitTarget)
                    .contentShape(Circle())
                    .buttonStyle(.plain)
                    .accessibilityLabel(TimelinePhotoScrubLock.shareActionTitle)
                    .accessibilityHint("Opens sharing options for this day")
                    .accessibilityIdentifier("body_score_hero_share_button")
                }
            }
        }
    }

    private var recessedSlider: some View {
        DashboardTimelineScrubber(
            bodyMetrics: bodyMetrics,
            selectedIndex: $selectedIndex,
            timelineMode: .constant(.photo)
        )
        .frame(height: 64)
        .padding(.horizontal, 8)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(theme.colors.background.opacity(0.35))
        )
        .accessibilityIdentifier("launch_timeline_scrubber")
    }

    private var stagePlaceholder: some View {
        ZStack {
            theme.colors.surface
            if !PhotoTimelineHUDPolicy.hasUsablePhoto(metric) {
                HomeV2BodyStage()
            }
            // The copy invites adding a photo, so the placeholder opens the attach sheet for this day.
            if let onAddPhoto {
                Button(action: onAddPhoto) {
                    stagePlaceholderLabel
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Add progress photo for \(dateText)")
                .accessibilityHint("Opens the photo picker for this day")
                .accessibilityIdentifier("launch_timeline_add_photo")
                .padding(.bottom, 72)
            } else {
                stagePlaceholderLabel
                    .padding(.bottom, 72)
            }
        }
    }

    private var stagePlaceholderLabel: some View {
        VStack(spacing: 8) {
            Image(systemName: "camera.metering.center.weighted")
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(theme.colors.textSecondary)

            Text("No progress photo")
                .scaledSystemFont(size: 13, weight: .semibold, relativeTo: .footnote)
                .foregroundStyle(theme.colors.text)

            Text("Add one to this day")
                .scaledSystemFont(size: 11, weight: .medium, relativeTo: .caption2)
                .foregroundStyle(theme.colors.textSecondary)
        }
        .frame(minWidth: JovieTokens.minimumHitTarget, minHeight: JovieTokens.minimumHitTarget)
        .contentShape(Rectangle())
    }

    // Equal-height row: the tallest cell (a wrapped caption) sets the height for all three.
    // Accessibility text sizes can't fit three columns, so the cells stack.
    private var metricStrip: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 8))

        return layout {
            LaunchTimelineMetricCell(
                title: metricTitles[0],
                value: ffmiValue,
                caption: ffmiCaption,
                accent: theme.colors.accentTeal,
                action: onTapFFMI
            )

            LaunchTimelineMetricCell(
                title: metricTitles[1],
                value: weightValue,
                caption: weightCaption,
                accent: theme.colors.accentViolet,
                action: onTapWeight
            )

            LaunchTimelineMetricCell(
                title: metricTitles[2],
                value: bodyFatValue,
                caption: bodyFatCaption,
                accent: theme.colors.accentPink,
                action: onTapBodyFat
            )
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct LaunchTimelineMetricCell: View {
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    // Same point sizes as the approved design at the default text size; they scale only with Dynamic Type.
    @ScaledMetric(relativeTo: .caption2) private var labelSize: CGFloat = 11
    @ScaledMetric(relativeTo: .title3) private var valueSize: CGFloat = 20

    let title: String
    let value: String
    let caption: String
    let accent: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                Capsule()
                    .fill(accent)
                    .frame(width: 22, height: 2)

                DSMetricLabel(
                    text: title,
                    size: .system(size: labelSize),
                    weight: .bold,
                    color: theme.colors.textSecondary
                )
                .lineLimit(1)

                DSMetricValue(
                    value: value,
                    unit: nil,
                    size: .system(size: valueSize, weight: .semibold, design: .rounded),
                    color: theme.colors.text
                )
                .lineLimit(1)
                .minimumScaleFactor(0.6)

                // Captions like "↓ −0.2 last 30d · Athletic" wrap instead of truncating in a 1/3-width cell.
                DSMetricLabel(
                    text: caption,
                    size: .system(size: labelSize),
                    weight: .medium,
                    color: theme.colors.textSecondary
                )
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                .minimumScaleFactor(0.72)
                .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, minHeight: 68, maxHeight: .infinity, alignment: .topLeading)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .dashboardContentSurface(cornerRadius: 12, border: theme.colors.border)
            .contentShape(Rectangle())
        }
        .frame(minHeight: JovieTokens.minimumHitTarget)
        .buttonStyle(.plain)
        .accessibilityLabel("\(title) \(value), \(caption)")
    }
}
