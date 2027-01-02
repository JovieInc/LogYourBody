//
// HomeV2ProgressHeadline.swift
// LogYourBody
//
import SwiftUI

/// Progress's big number and how far it has moved. Under a moving finger the number follows the line,
/// and says so when that line is an average. Once the finger rests it is that day's own reading.
/// Neither text ever pushes the chart around.
struct ProgressHeadline: View {
    let period: ProgressPeriod
    let point: ProgressPoint
    let focus: ProgressPoint?
    let isMoving: Bool

    private var average: ProgressPoint? { isMoving ? focus.flatMap { period.plot.average(on: $0) } : nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ProgressNumber(period: period, point: average ?? point)
            Text(period.comparison(nil)).hidden()
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .topLeading) {
                    Text(average == nil ? period.comparison(focus) : HomeV2TrendPolicy.sevenDayAverageLabel)
                        .minimumScaleFactor(0.6)
                        .opacity(isMoving && average == nil ? 0 : 1)
                        .accessibilityIdentifier("home_v2_progress_delta")
                }
                .font(.subheadline)
                .foregroundStyle(HomeV2Tokens.Colors.secondary)
        }
    }
}

/// A reading, as large as it gets. Its digits keep their width, so it never shifts as it changes.
struct ProgressNumber: View {
    let period: ProgressPeriod
    let point: ProgressPoint

    /// One size for the whole period, so a longer reading doesn't shrink the number mid-drag.
    private var size: CGFloat {
        let widest = period.plot.best.map { period.value($0).count } ?? 0
        return widest > 5 ? 78 : 84
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(period.value(point))
                .font(.custom(HomeV2Tokens.Editor.familyName, fixedSize: size).weight(.semibold))
                .monospacedDigit()
                .contentTransition(.numericText())
                .kerning(-2.5).lineLimit(1).minimumScaleFactor(0.2)
                .accessibilityHint("\(period.metric.title), \(period.summary.range.accessibilityLabel)")
                .accessibilityIdentifier("home_v2_progress_value")
            if !period.unit.isEmpty {
                Text(period.unit)
                    .font(HomeV2Tokens.Editor.display(
                        size: period.metric == .bodyFat ? 38 : 23, weight: .regular, relativeTo: .title2))
                    .foregroundStyle(HomeV2Tokens.Colors.tertiary)
                    .lineLimit(1).minimumScaleFactor(0.5)
            }
        }
        .padding(.top, 12)
    }
}

/// Swaps what is under the chart for the chosen reading's source, inside the same space, so the page
/// keeps its height and its place.
struct ProgressReadingRest<Reading: View>: ViewModifier {
    let isResting: Bool
    @ViewBuilder let reading: () -> Reading

    func body(content: Content) -> some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .opacity(isResting ? 1 : 0)
            .allowsHitTesting(isResting)
            .accessibilityHidden(!isResting)
            .overlay(alignment: .top) { VStack(spacing: 0) { reading() } }
    }
}
