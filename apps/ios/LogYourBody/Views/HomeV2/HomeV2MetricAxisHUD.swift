//
// HomeV2MetricAxisHUD.swift
// LogYourBody
//
// Slice 1: gated FFMI / Weight / BF axis taps + estimated companion notes.
// Extends Home V2; does not replace progress navigation when the gate is off.
//

import SwiftUI

/// HUD strip for metric-axis scrub. Tap a metric to reorder the filmstrip by
/// recorded values; tap again to return to time. Companions without a recorded
/// value show a small estimated icon.
struct HomeV2MetricAxisHUD: View {
    let activeAxis: TimelineAxis
    let ffmiValue: String
    let weightValue: String
    let weightDetail: String
    let bodyFatValue: String
    let ffmiEstimated: Bool
    let weightEstimated: Bool
    let bodyFatEstimated: Bool
    let statusCopy: String?
    let onSelect: (TimelineMetricKind) -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: HomeV2Tokens.Space.tight) {
            Group {
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: HomeV2Tokens.Space.compact) {
                        cells
                    }
                } else {
                    HStack(alignment: .top, spacing: HomeV2Tokens.Space.margin) {
                        cells
                    }
                }
            }

            if let statusCopy {
                Text(statusCopy)
                    .scaledSystemFont(size: HomeV2Tokens.TypeSize.caption, relativeTo: .footnote)
                    .foregroundStyle(HomeV2Tokens.Colors.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("home_v2_metric_axis_status")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home_v2_metric_axis_hud")
    }

    @ViewBuilder
    private var cells: some View {
        cell(
            kind: .ffmi,
            value: ffmiValue,
            detail: ffmiEstimated
                ? "Estimated from weight, body fat and height"
                : "Derived from weight, body fat and height",
            estimated: ffmiEstimated
        )
        cell(
            kind: .weight,
            value: weightValue,
            detail: weightDetail,
            estimated: weightEstimated
        )
        cell(
            kind: .bodyFat,
            value: bodyFatValue,
            detail: bodyFatEstimated ? "Estimated" : "Recorded",
            estimated: bodyFatEstimated
        )
    }

    private func cell(
        kind: TimelineMetricKind,
        value: String,
        detail: String,
        estimated: Bool
    ) -> some View {
        let selected = activeAxis.metricKind == kind
        return Button {
            onSelect(kind)
        } label: {
            VStack(alignment: .leading, spacing: HomeV2Tokens.Space.tight) {
                HStack(spacing: 4) {
                    Text(kind.title)
                        .scaledSystemFont(size: HomeV2Tokens.TypeSize.secondary, relativeTo: .subheadline)
                        .foregroundStyle(
                            selected ? HomeV2Tokens.Colors.ink : HomeV2Tokens.Colors.secondary
                        )
                    if estimated {
                        Image(systemName: UnifiedTimelinePolicy.estimatedIconName)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(HomeV2Tokens.Colors.secondary)
                            .accessibilityLabel(UnifiedTimelinePolicy.estimatedAccessibilityNote)
                            .accessibilityIdentifier(
                                "home_v2_metric_axis_\(kind.accessibilityIdentifier)_estimated"
                            )
                    }
                    if selected {
                        Image(systemName: "line.3.horizontal.decrease")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(HomeV2Tokens.Colors.ink)
                            .accessibilityHidden(true)
                    }
                }
                Text(value)
                    .scaledSystemFont(size: 28, weight: .semibold, relativeTo: .title2)
                    .foregroundStyle(HomeV2Tokens.Colors.ink)
                    .accessibilityIdentifier(
                        "home_v2_metric_axis_\(kind.accessibilityIdentifier)_value"
                    )
                Text(detail)
                    .scaledSystemFont(size: HomeV2Tokens.TypeSize.caption, relativeTo: .footnote)
                    .foregroundStyle(HomeV2Tokens.Colors.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, minHeight: JovieTokens.minimumHitTarget, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityHint(
            selected
                ? "Returns the timeline to chronological order"
                : "Reorders the timeline by recorded \(kind.title.lowercased())"
        )
        .accessibilityIdentifier("home_v2_metric_axis_\(kind.accessibilityIdentifier)")
    }
}
