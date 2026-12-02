//
// HomeV2Surface+MetricAxis.swift
// LogYourBody
//
// Slice 1 metric-axis scrubber + HUD strip. Keeps HomeV2Surface within size-500.
//

import SwiftUI

extension HomeV2Surface {
    var timelineScrubber: some View {
        let order = metricAxisScrubOrder
        let orderedMetrics = order?.compactMap { timeline.metric(for: $0) }
        let dates = orderedMetrics?.map(\.date) ?? timeline.chronologicalDates
        let selected: Int = {
            if let order, let index = order.firstIndex(of: selectedID) { return index }
            return timeline.chronologicalPosition(for: selectedID)
        }()
        return HomeV2PhotoTimelineRuler(
            dates: dates,
            selected: selected,
            onSelect: { position in
                if let order, order.indices.contains(position) {
                    userSelection.wrappedValue = order[position]
                } else if let next = timeline.id(atChronologicalPosition: position) {
                    userSelection.wrappedValue = next
                }
            },
            photoURLs: orderedMetrics?.map(\.photoUrl) ?? timeline.metrics.reversed().map(\.photoUrl),
            showsMonthLabels: order == nil,
            allowsVerticalScrolling: true,
            accessibilityId: "home_v2_timeline_scrubber",
            accessibilityName: order == nil ? "Body timeline" : "Metric timeline"
        )
        .padding(.top, HomeV2Tokens.Space.tight)
    }

    @ViewBuilder
    var metricSummaryStrip: some View {
        if metricAxisEnabled {
            HomeV2MetricAxisHUD(
                activeAxis: activeTimelineAxis,
                ffmiValue: ffmiValue ?? "—",
                weightValue: weightValue,
                weightDetail: weightValue == "—" ? "Not logged" : weightUnit,
                bodyFatValue: bodyFatValue,
                ffmiEstimated: ffmiEstimated,
                weightEstimated: weightEstimated,
                bodyFatEstimated: bodyFatEstimated,
                statusCopy: metricAxisStatusCopy,
                onSelect: onSelectMetricAxis
            )
        } else if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: HomeV2Tokens.Space.compact) {
                ffmiSummary
                weightSummary
            }
        } else {
            HStack(alignment: .top, spacing: HomeV2Tokens.Space.margin) {
                ffmiSummary
                weightSummary
            }
        }
    }
}
