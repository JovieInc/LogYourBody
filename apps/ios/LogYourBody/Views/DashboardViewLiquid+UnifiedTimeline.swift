//
// DashboardViewLiquid+UnifiedTimeline.swift
// LogYourBody
//
// Slice 1 metric-axis wiring for Home V2 (gated). Keeps +HomeV2 under size-500.
//

import SwiftUI

extension DashboardViewLiquid {
    /// Slice 1: tap FFMI / Weight / BF to scrub by recorded values (gated).
    func selectHomeV2MetricAxis(_ kind: TimelineMetricKind) {
        guard UnifiedTimelinePolicy.isMetricAxisEnabled() else { return }
        timelinePlayhead.toggleMetricAxis(kind)
        HapticManager.shared.selection()
        if let entryID = timelinePlayhead.playhead?.entryID {
            selectHomeV2TimelineEntry(entryID)
        }
    }

    /// Active metric-axis surface inputs. Gate off returns today timeline only.
    func homeV2MetricAxisContext(
        todayTimeline: HomeV2TimelinePolicy.Snapshot
    ) -> (
        enabled: Bool,
        axis: TimelineAxis,
        scrubOrder: [HomeV2TimelinePolicy.EntryID]?,
        surfaceTimeline: HomeV2TimelinePolicy.Snapshot,
        statusCopy: String?
    ) {
        let enabled = UnifiedTimelinePolicy.isMetricAxisEnabled()
        let axis = timelinePlayhead.axis
        let members = timelinePlayhead.orderedEntryIDs
        let active = enabled && axis.metricKind != nil && !members.isEmpty
        return (
            enabled,
            axis,
            active ? members : nil,
            active ? homeV2Timeline : todayTimeline,
            enabled ? timelinePlayhead.axisStatusCopy : nil
        )
    }

    /// HUD values for metric-axis scrub. Companions without a recorded value may
    /// show interpolated numbers with the estimated icon note.
    func homeV2MetricAxisDisplay(
        for metric: BodyMetrics,
        heightCm: Double?
    ) -> (
        weightValue: String,
        ffmiValue: String?,
        bodyFatValue: String,
        weightEstimated: Bool,
        ffmiEstimated: Bool,
        bodyFatEstimated: Bool
    ) {
        let heightInches = heightCm.flatMap { value -> Double? in
            guard value.isFinite, value > 0 else { return nil }
            return value / 2.54
        }
        let interpolated = heroInterpolationCache.values(
            for: metric, in: bodyMetrics, heightInches: heightInches
        )
        let recordedWeight = HomeV2EditorialPolicy.displayWeight(
            in: metric, system: currentMeasurementSystem
        )
        let recordedFFMI = homeV2FFMIValue(metric)
        let recordedBodyFat = HomeV2EditorialPolicy.bodyFat(in: metric)?.percentage
        let weightEstimated = recordedWeight == nil && interpolated.weight != nil
        let ffmiEstimated = recordedFFMI == nil && interpolated.ffmi != nil
        let bodyFatEstimated = recordedBodyFat == nil && interpolated.bodyFat != nil
        let weightDisplay = recordedWeight ?? interpolated.weight.map {
            currentMeasurementSystem == .imperial ? $0.kgToLbs : $0
        }
        return (
            weightDisplay.map { String(format: "%.1f", $0) } ?? "—",
            (recordedFFMI ?? interpolated.ffmi).map { String(format: "%.1f", $0) },
            (recordedBodyFat ?? interpolated.bodyFat).map { String(format: "%.1f%%", $0) } ?? "—",
            weightEstimated,
            ffmiEstimated,
            bodyFatEstimated
        )
    }
}
