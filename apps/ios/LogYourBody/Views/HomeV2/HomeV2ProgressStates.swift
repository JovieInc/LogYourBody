//
// HomeV2ProgressStates.swift
// LogYourBody
//
import SwiftUI

extension HomeV2ProgressCopy {
    static let gotIt = "Got it"
    static let notLoaded = "Your readings didn’t load"
    static let notLoadedDetail = "They’re all still saved. Wait a moment, then try again."
    static let addReading = "Add a reading"

    static func sourceBody(_ metric: HomeV2ProgressMetric) -> String {
        switch metric {
        case .ffmi: return "Lean weight for your height. It’s worked out, not measured."
        case .bodyFat: return "Single readings drift from day to day. The line tells you more."
        case .steps: return "Your iPhone and watch count them in Apple Health."
        case .weight: return ""
        }
    }

    static func lastOne(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
        let style = Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone).month(.wide).day()
        return "Your last one was \(date.formatted(sameYear ? style : style.year()))"
    }

    static func nothing(in range: TimeRange) -> String {
        range == .month1 ? "No readings this month" : "No readings \(rangeLabel(range))"
    }

    static func wider(_ wider: ProgressWider) -> String {
        if wider.range == .all { return "You have \(wider.count) older" }
        return "\(wider.range.rawValue) has \(wider.count == 1 ? "one" : "\(wider.count) of them")"
    }
}

/// One thing a worked-out number is made of.
struct ProgressSourceRow: Equatable, Identifiable, Sendable {
    let title: String
    var note: String?
    let value: String
    var unit = ""
    var date: Date?

    var id: String { title }
}

/// The nearest longer range with readings in it.
struct ProgressWider: Equatable, Sendable {
    let range: TimeRange
    let count: Int
}

/// The rows inside the "Where 21.9 comes from" drawer.
struct ProgressSourceRows: View {
    let rows: [ProgressSourceRow]
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        if !rows.isEmpty {
            VStack(spacing: 0) {
                ForEach(rows) { row in
                    line(row)
                }
            }
            .padding(.horizontal, HomeV2Tokens.Space.row)
            .padding(.top, HomeV2Tokens.Space.compact)
        }
    }

    private func line(_ row: ProgressSourceRow) -> some View {
        let layout = size.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: HomeV2Tokens.Space.tight / 2))
            : AnyLayout(HStackLayout(spacing: HomeV2Tokens.Space.row))
        return layout {
            VStack(alignment: .leading, spacing: 0) {
                Text(row.title)
                    .scaledSystemFont(size: HomeV2Tokens.TypeSize.body, weight: .medium, relativeTo: .body)
                    .foregroundStyle(HomeV2Tokens.Colors.ink)
                if let note = row.note {
                    Text(note)
                        .scaledSystemFont(size: HomeV2Tokens.TypeSize.caption, relativeTo: .footnote)
                        .foregroundStyle(HomeV2Tokens.Colors.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if !size.isAccessibilitySize { Spacer(minLength: HomeV2Tokens.Space.tight) }
            HStack(spacing: HomeV2Tokens.Space.row) {
                ProgressReadingValue(value: row.value, unit: row.unit)
                if let date = row.date {
                    HomeV2DateTile(date: date)
                } else if !size.isAccessibilitySize {
                    Color.clear.frame(width: HomeV2Tokens.DateTile.side, height: 1)
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: HomeV2Tokens.rowHeight, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// "181.0 lb": the value in ink, its unit quieter.
struct ProgressReadingValue: View {
    let value: String
    var unit = ""

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(value)
                .scaledSystemFont(size: HomeV2Tokens.TypeSize.title, weight: .semibold, relativeTo: .body)
                .monospacedDigit()
                .foregroundStyle(HomeV2Tokens.Colors.ink)
            if !unit.isEmpty {
                Text(unit)
                    .scaledSystemFont(size: HomeV2Tokens.TypeSize.title, relativeTo: .body)
                    .foregroundStyle(HomeV2Tokens.Colors.tertiary)
            }
        }
        .lineLimit(1)
    }
}

/// Every reading in the range, newest first, with its day at the right.
struct ProgressReadings: View {
    let period: ProgressPeriod
    let onBack: () -> Void
    let onAdd: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HomeV2ScreenHeader(title: period.metric.title) {
                HomeV2HeaderIconButton(
                    systemImage: "arrow.left", label: HomeV2AskCopy.back, identifier: "home_v2_readings_back", action: onBack
                )
            } trailing: {
                HomeV2HeaderIconButton(
                    systemImage: "plus", label: HomeV2ProgressCopy.addReading, identifier: "home_v2_readings_add", action: onAdd
                )
            }
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(period.points.reversed(), id: \.id) { point in
                        row(point)
                    }
                }
                .padding(.horizontal, HomeV2Tokens.Space.inset)
                .padding(.bottom, HomeV2Tokens.Space.margin)
            }
            .accessibilityIdentifier("home_v2_readings")
        }
        .readerWidth()
        .background(HomeV2Tokens.Colors.canvas.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .navigationBarBackButtonHidden(true)
    }

    private func row(_ point: ProgressPoint) -> some View {
        HStack(spacing: HomeV2Tokens.Space.row) {
            VStack(alignment: .leading, spacing: 0) {
                ProgressReadingValue(value: period.value(point), unit: period.unit)
                Text("\(period.source(point)), \(point.date.formatted(date: .omitted, time: .shortened))")
                    .scaledSystemFont(size: HomeV2Tokens.TypeSize.caption, relativeTo: .footnote)
                    .foregroundStyle(HomeV2Tokens.Colors.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: HomeV2Tokens.Space.tight)
            HomeV2DateTile(date: point.date, style: Calendar.current.isDateInToday(point.date) ? .highlighted : .quiet)
        }
        .frame(maxWidth: .infinity, minHeight: HomeV2Tokens.rowHeightWithSubline, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// The page's own shapes while readings load, so nothing jumps when they arrive.
struct ProgressLoading: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            shape(width: 210, height: 64, radius: HomeV2Tokens.photoSlotRadius)
                .padding(.top, HomeV2Tokens.Space.compact)
            shape(width: 168, height: 10)
                .padding(.top, HomeV2Tokens.Space.compact)
            ProgressLoadingLine()
                .stroke(HomeV2Tokens.Colors.elevated, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .frame(height: 206)
                .padding(.horizontal, -HomeV2Tokens.Space.inset)
                .padding(.top, HomeV2Tokens.Space.margin)
            VStack(spacing: 0) {
                ForEach(0..<3, id: \.self) { index in
                    HStack {
                        shape(width: 96 - CGFloat(index) * 16, height: 10)
                        Spacer(minLength: HomeV2Tokens.Space.tight)
                        shape(width: 64, height: 10)
                    }
                    .frame(height: HomeV2Tokens.rowHeight)
                    .opacity(1 - Double(index) * 0.3)
                }
            }
            .padding(.top, HomeV2Tokens.Space.margin * 2)
        }
        .padding(.horizontal, HomeV2Tokens.Space.inset)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading readings")
    }

    private func shape(width: CGFloat, height: CGFloat, radius: CGFloat = 5) -> some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(HomeV2Tokens.Colors.elevated)
            .frame(width: width, height: height)
    }
}

/// One gentle fall across the plot, standing in for the trend.
private struct ProgressLoadingLine: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.height * 0.35))
        path.addCurve(
            to: CGPoint(x: rect.width * 0.94, y: rect.height * 0.62),
            control1: CGPoint(x: rect.width * 0.34, y: rect.height * 0.3),
            control2: CGPoint(x: rect.width * 0.56, y: rect.height * 0.78)
        )
        return path
    }
}

/// The readings couldn't be read back. Nothing is lost, and one press tries again.
struct ProgressNotLoaded: View {
    let onRetry: () -> Void

    var body: some View {
        VStack(spacing: HomeV2Tokens.Space.tight) {
            SetupWords(title: HomeV2ProgressCopy.notLoaded, detail: HomeV2ProgressCopy.notLoadedDetail)
            HomeV2SmallButton(title: HomeV2TodayCopy.tryAgain, identifier: "home_v2_progress_retry", action: onRetry)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, HomeV2Tokens.Space.inset)
        .padding(.top, 160)
    }
}

/// A range with nothing in it: a dotted line where the trend would be, the
/// ranges, and the way to the readings that do exist.
struct ProgressQuietPeriod: View {
    @Binding var range: TimeRange
    let start: Date
    let wider: ProgressWider?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack {
                ProgressDottedLine()
                    .stroke(HomeV2Tokens.Colors.tertiary, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [0.5, 5]))
                    .padding(.horizontal, -HomeV2Tokens.Space.inset)
                Text(HomeV2ProgressCopy.nothing(in: range))
                    .scaledSystemFont(size: HomeV2Tokens.TypeSize.small, relativeTo: .caption)
                    .foregroundStyle(HomeV2Tokens.Colors.secondary)
                    .offset(y: HomeV2Tokens.Space.margin)
            }
            .frame(height: 206)
            HStack {
                Text(start.formatted(.dateTime.month(.abbreviated).day()))
                Spacer(minLength: HomeV2Tokens.Space.tight)
                Text(HomeV2TodayCopy.title)
            }
            .font(.system(size: HomeV2Tokens.TypeSize.small))
            .foregroundStyle(HomeV2Tokens.Colors.secondary)
            .accessibilityHidden(true)
            ProgressRanges(range: $range)
                .padding(.vertical, HomeV2Tokens.Space.tight / 2)
            if let wider {
                HStack(spacing: HomeV2Tokens.Space.row) {
                    Text(HomeV2ProgressCopy.wider(wider))
                        .scaledSystemFont(size: HomeV2Tokens.TypeSize.title, weight: .medium, relativeTo: .body)
                        .foregroundStyle(HomeV2Tokens.Colors.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: HomeV2Tokens.Space.tight)
                    HomeV2SmallButton(
                        title: "See \(wider.range.rawValue)", style: .quiet, identifier: "home_v2_progress_wider"
                    ) {
                        range = wider.range
                    }
                }
                .padding(.top, HomeV2Tokens.Space.compact)
            }
        }
    }
}

private struct ProgressDottedLine: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.maxX - HomeV2Tokens.Space.inset, y: rect.midY))
        return path
    }
}
