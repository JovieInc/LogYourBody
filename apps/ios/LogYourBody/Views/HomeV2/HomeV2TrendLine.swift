//
// HomeV2TrendLine.swift
// LogYourBody
//
import SwiftUI

/// One reading on a trend line, in display units.
struct HomeV2TrendReading: Equatable, Sendable {
    let date: Date
    let value: Double
}

/// The drawn shape of one trend, prepared off the main actor. Coordinates are
/// unit space (x and y in 0...1, y = 1 at the top), so the view only scales a
/// finished path. The curve is monotone (Fritsch–Carlson): it never rises above
/// or dips below the readings on either side of a segment.
struct HomeV2TrendLineModel: Equatable, Sendable {
    struct Segment: Equatable, Sendable {
        let control1: CGPoint
        let control2: CGPoint
        let end: CGPoint
        let isFaint: Bool
    }

    struct AxisLabel: Equatable, Sendable {
        let position: CGFloat
        let text: String
    }

    let start: CGPoint?
    let segments: [Segment]
    /// A dotted run from the last reading to a goal, when one is set.
    let projection: CGPoint?
    let axisLabels: [AxisLabel]
    /// Every reading's point, so the view can mark them when there are few.
    let readingPoints: [CGPoint]

    static let empty = HomeV2TrendLineModel(
        start: nil, segments: [], projection: nil, axisLabels: [], readingPoints: []
    )

    /// A gap longer than this between readings is drawn fainter.
    static let faintGap: TimeInterval = 7 * 86_400

    var isEmpty: Bool { start == nil }

    var end: CGPoint? { segments.last?.end ?? start }

    /// Fraction of height left clear above the highest and below the lowest
    /// value, so the line and the last-reading dot never touch the frame.
    static let verticalPadding: CGFloat = 0.08

    /// Build the model. Pure and `Sendable`: call it from a background task,
    /// never from `body`.
    static func prepare(
        readings: [HomeV2TrendReading],
        goal: HomeV2TrendReading? = nil,
        axisLabelCount: Int = 4,
        todayLabel: String = "Today",
        faintGap: TimeInterval = Self.faintGap,
        now: Date = Date(),
        calendar: Calendar = .current,
        locale: Locale = .current
    ) -> HomeV2TrendLineModel {
        let ordered = readings
            .filter { $0.value.isFinite }
            .sorted { $0.date < $1.date }
        guard let first = ordered.first, let last = ordered.last else { return .empty }

        let endDate = max(goal?.date ?? last.date, last.date)
        let span = endDate.timeIntervalSince(first.date)
        let values = ordered.map(\.value) + (goal.map { [$0.value] } ?? [])
        let low = values.min() ?? first.value
        let high = values.max() ?? first.value
        let range = high - low

        func x(_ date: Date) -> CGFloat {
            span > 0 ? CGFloat(date.timeIntervalSince(first.date) / span) : 1
        }
        func y(_ value: Double) -> CGFloat {
            guard range > 0 else { return 0.5 }
            let unit = CGFloat((value - low) / range)
            return verticalPadding + unit * (1 - verticalPadding * 2)
        }

        let points = ordered.map { CGPoint(x: x($0.date), y: y($0.value)) }
        let labels = axisLabels(
            spanning: first.date...endDate, count: axisLabelCount,
            todayLabel: todayLabel, now: now, calendar: calendar, locale: locale
        )
        let segments = monotoneSegments(points).enumerated().map { index, segment in
            let gap = ordered[index + 1].date.timeIntervalSince(ordered[index].date)
            return Segment(
                control1: segment.control1,
                control2: segment.control2,
                end: segment.end,
                isFaint: gap > faintGap
            )
        }
        return HomeV2TrendLineModel(
            start: points.first,
            segments: segments,
            projection: goal.map { CGPoint(x: x($0.date), y: y($0.value)) },
            axisLabels: labels,
            readingPoints: points
        )
    }

    /// Fritsch–Carlson monotone cubic segments through `points` (sorted by x).
    static func monotoneSegments(_ points: [CGPoint]) -> [Segment] {
        guard points.count > 1 else { return [] }
        let count = points.count
        var deltas = [CGFloat](repeating: 0, count: count - 1)
        var widths = [CGFloat](repeating: 0, count: count - 1)
        for index in 0..<(count - 1) {
            let width = points[index + 1].x - points[index].x
            widths[index] = width
            deltas[index] = width > 0 ? (points[index + 1].y - points[index].y) / width : 0
        }

        var tangents = [CGFloat](repeating: 0, count: count)
        tangents[0] = deltas[0]
        tangents[count - 1] = deltas[count - 2]
        if count > 2 {
            for index in 1..<(count - 1) {
                let before = deltas[index - 1]
                let after = deltas[index]
                tangents[index] = before * after <= 0 ? 0 : (before + after) / 2
            }
        }
        for index in 0..<(count - 1) {
            let delta = deltas[index]
            guard delta != 0 else {
                tangents[index] = 0
                tangents[index + 1] = 0
                continue
            }
            let alpha = tangents[index] / delta
            let beta = tangents[index + 1] / delta
            let magnitude = alpha * alpha + beta * beta
            if magnitude > 9 {
                let scale = 3 / magnitude.squareRoot()
                tangents[index] = scale * alpha * delta
                tangents[index + 1] = scale * beta * delta
            }
        }

        return (0..<(count - 1)).map { index in
            let start = points[index]
            let end = points[index + 1]
            let third = widths[index] / 3
            return Segment(
                control1: CGPoint(x: start.x + third, y: start.y + tangents[index] * third),
                control2: CGPoint(x: end.x - third, y: end.y - tangents[index + 1] * third),
                end: end,
                isFaint: false
            )
        }
    }

    static func axisLabels(
        spanning dates: ClosedRange<Date>,
        count: Int,
        todayLabel: String,
        now: Date,
        calendar: Calendar,
        locale: Locale
    ) -> [AxisLabel] {
        let start = dates.lowerBound
        let end = dates.upperBound
        guard count > 1, end > start else { return [] }
        let style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
            .month(.abbreviated)
            .day()
        let span = end.timeIntervalSince(start)
        return (0..<count).map { index in
            let position = CGFloat(index) / CGFloat(count - 1)
            let date = start.addingTimeInterval(span * Double(position))
            let text = calendar.isDate(date, inSameDayAs: now) ? todayLabel : date.formatted(style)
            return AxisLabel(position: position, text: text)
        }
    }
}

/// The one trend chart for Today, Check-in and Progress: smoothed line, a soft
/// fade under it, a white dot on the last reading, no grid. It runs edge to edge
/// on the leading side and stops at the page margin on the trailing side.
struct HomeV2TrendLine: View {
    let model: HomeV2TrendLineModel
    let accent: Color
    var height: CGFloat = HomeV2Tokens.chartHeight
    var trailingInset: CGFloat = HomeV2Tokens.Space.inset
    var showsAxis = true
    var isDimmed = false
    /// The day being read. It takes the place of any date it would cover.
    var picked: HomeV2TrendLineModel.AxisLabel?
    let accessibilityLabel: String
    var accessibilityValue = ""

    var body: some View {
        VStack(alignment: .leading, spacing: HomeV2Tokens.Space.compact) {
            plot
                .frame(height: height)
            if showsAxis, !model.axisLabels.isEmpty {
                HomeV2TrendAxis(labels: model.axisLabels, picked: picked, trailingInset: trailingInset)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityValue(accessibilityValue)
    }

    private var plot: some View {
        Canvas { context, size in
            let frame = CGRect(
                x: 0, y: 0,
                width: max(size.width - trailingInset, 0),
                height: size.height
            )
            draw(in: &context, frame: frame)
        }
        .opacity(isDimmed ? HomeV2TrendLineStyle.dimmedOpacity : 1)
    }

    private func draw(in context: inout GraphicsContext, frame: CGRect) {
        guard let start = model.start, let end = model.end else { return }
        let line = HomeV2TrendLineStyle.path(model, in: frame)

        if !model.segments.isEmpty {
            var fill = line
            fill.addLine(to: CGPoint(x: point(end, frame).x, y: frame.maxY))
            fill.addLine(to: CGPoint(x: point(start, frame).x, y: frame.maxY))
            fill.closeSubpath()
            context.fill(
                fill,
                with: .linearGradient(
                    Gradient(colors: [accent.opacity(HomeV2TrendLineStyle.fadeOpacity), accent.opacity(0)]),
                    startPoint: CGPoint(x: frame.midX, y: frame.minY),
                    endPoint: CGPoint(x: frame.midX, y: frame.maxY)
                )
            )
            var current = start
            for segment in model.segments {
                var path = Path()
                path.move(to: point(current, frame))
                path.addCurve(
                    to: point(segment.end, frame),
                    control1: point(segment.control1, frame),
                    control2: point(segment.control2, frame)
                )
                context.stroke(
                    path,
                    with: .color(accent.opacity(segment.isFaint ? HomeV2TrendLineStyle.faintOpacity : 1)),
                    style: StrokeStyle(lineWidth: HomeV2TrendLineStyle.lineWidth, lineCap: .round, lineJoin: .round)
                )
                current = segment.end
            }
        }

        if model.readingPoints.count <= HomeV2TrendLineStyle.maxReadingDots {
            let readingRadius = HomeV2TrendLineStyle.readingDotDiameter / 2
            for unit in model.readingPoints.dropLast() {
                let center = point(unit, frame)
                let dot = CGRect(
                    x: center.x - readingRadius, y: center.y - readingRadius,
                    width: readingRadius * 2, height: readingRadius * 2
                )
                context.fill(
                    Path(ellipseIn: dot),
                    with: .color(isDimmed ? HomeV2Tokens.Colors.tertiary : HomeV2Tokens.Colors.ink)
                )
            }
        }

        let dotCenter = point(end, frame)
        if let projection = model.projection {
            var dotted = Path()
            dotted.move(to: dotCenter)
            let target = point(projection, frame)
            dotted.addLine(to: target)
            context.stroke(
                dotted,
                with: .color(HomeV2Tokens.Colors.tertiary),
                style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [0.1, 6])
            )
            let ring = CGRect(x: target.x - 5, y: target.y - 5, width: 10, height: 10)
            context.stroke(Path(ellipseIn: ring), with: .color(HomeV2Tokens.Colors.secondary), lineWidth: 1.5)
        }

        let radius = HomeV2TrendLineStyle.dotDiameter / 2
        let dot = CGRect(x: dotCenter.x - radius, y: dotCenter.y - radius, width: radius * 2, height: radius * 2)
        context.fill(Path(ellipseIn: dot), with: .color(isDimmed ? HomeV2Tokens.Colors.tertiary : HomeV2Tokens.Colors.ink))
    }

    private func point(_ unit: CGPoint, _ frame: CGRect) -> CGPoint {
        HomeV2TrendLineStyle.point(unit, in: frame)
    }
}

/// The small gray trend at the end of a row.
struct HomeV2Sparkline: View {
    let model: HomeV2TrendLineModel

    var body: some View {
        Canvas { context, size in
            let frame = CGRect(origin: .zero, size: size).insetBy(dx: 1, dy: 1)
            context.stroke(
                HomeV2TrendLineStyle.path(model, in: frame),
                with: .color(HomeV2Tokens.Colors.secondary),
                style: StrokeStyle(lineWidth: 1.2, lineCap: .round, lineJoin: .round)
            )
        }
        .frame(width: HomeV2TrendLineStyle.sparklineSize.width, height: HomeV2TrendLineStyle.sparklineSize.height)
        .accessibilityHidden(true)
    }
}

enum HomeV2TrendLineStyle {
    static let lineWidth: CGFloat = 2.2
    static let fadeOpacity: Double = 0.16
    static let dotDiameter: CGFloat = 9
    static let readingDotDiameter: CGFloat = 5
    static let maxReadingDots = 14
    static let faintOpacity: Double = 0.35
    static let dimmedOpacity: Double = 0.4
    static let sparklineSize = CGSize(width: 56, height: 20)

    static func point(_ unit: CGPoint, in frame: CGRect) -> CGPoint {
        CGPoint(x: frame.minX + unit.x * frame.width, y: frame.maxY - unit.y * frame.height)
    }

    static func path(_ model: HomeV2TrendLineModel, in frame: CGRect) -> Path {
        var path = Path()
        guard let start = model.start else { return path }
        path.move(to: point(start, in: frame))
        for segment in model.segments {
            path.addCurve(
                to: point(segment.end, in: frame),
                control1: point(segment.control1, in: frame),
                control2: point(segment.control2, in: frame)
            )
        }
        return path
    }
}

private struct HomeV2TrendAxis: View {
    let labels: [HomeV2TrendLineModel.AxisLabel]
    let picked: HomeV2TrendLineModel.AxisLabel?
    let trailingInset: CGFloat
    @ScaledMetric(relativeTo: .caption) private var height: CGFloat = 16

    var body: some View {
        GeometryReader { geometry in
            let plotWidth = max(geometry.size.width - trailingInset, 0)
            ZStack(alignment: .topLeading) {
                ForEach(Array(labels.enumerated()), id: \.offset) { index, label in
                    Text(label.text)
                        .lineLimit(1)
                        .frame(
                            width: plotWidth,
                            alignment: HomeV2TrendAxisLayout.alignment(index: index, count: labels.count)
                        )
                        .offset(
                            x: HomeV2TrendAxisLayout.offset(
                                position: label.position, index: index, count: labels.count, plotWidth: plotWidth
                            )
                        )
                        .opacity(HomeV2TrendAxisLayout.isCovered(
                            label.position * plotWidth, by: picked.map { $0.position * plotWidth }, plotWidth: plotWidth
                        ) ? 0 : 1)
                }
                if let picked {
                    Text(picked.text)
                        .fontWeight(.medium)
                        .foregroundStyle(HomeV2Tokens.Colors.ink)
                        .lineLimit(1)
                        .frame(width: HomeV2TrendAxisLayout.pickedWidth)
                        .offset(x: HomeV2TrendAxisLayout.pickedCenter(picked.position * plotWidth, plotWidth: plotWidth)
                            - HomeV2TrendAxisLayout.pickedWidth / 2)
                }
            }
        }
        .frame(height: height)
        .scaledSystemFont(size: HomeV2Tokens.TypeSize.small, relativeTo: .caption)
        .foregroundStyle(HomeV2Tokens.Colors.tertiary)
    }
}

enum HomeV2TrendAxisLayout {
    static let pickedWidth: CGFloat = 84

    /// Under the finger, but never past either end of the plot.
    static func pickedCenter(_ x: CGFloat, plotWidth: CGFloat) -> CGFloat {
        let edge = pickedWidth / 4
        return min(max(x, edge), max(plotWidth - edge, edge))
    }

    static func isCovered(_ x: CGFloat, by picked: CGFloat?, plotWidth: CGFloat) -> Bool {
        guard let picked else { return false }
        return abs(pickedCenter(x, plotWidth: plotWidth) - pickedCenter(picked, plotWidth: plotWidth)) < pickedWidth * 0.7
    }

    static func alignment(index: Int, count: Int) -> Alignment {
        if index == 0 { return .leading }
        if index == count - 1 { return .trailing }
        return .center
    }

    static func offset(position: CGFloat, index: Int, count: Int, plotWidth: CGFloat) -> CGFloat {
        if index == 0 || index == count - 1 { return 0 }
        return (position - 0.5) * plotWidth
    }
}
