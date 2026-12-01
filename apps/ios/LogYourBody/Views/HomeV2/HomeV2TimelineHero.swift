import SwiftUI

/// Stable entry identity is shared by the pager, ruler and dashboard's index adapter.
enum HomeV2TimelinePolicy {
    struct EntryID: Hashable {
        let owner: String
        let record: String
        init(_ metric: BodyMetrics) { owner = metric.userId; record = metric.id }
    }

    struct Selection: Equatable {
        let id: EntryID
        let date: Date
        init(_ metric: BodyMetrics) { id = EntryID(metric); date = metric.date }
    }

    /// Rebuilt when published history changes, never on the scrub hot path.
    struct Snapshot {
        let metrics: [BodyMetrics]
        let chronologicalDates: [Date]
        private let sourceOrder: [EntryID]
        private let weightChanges: [EntryID: Double]

        init(metrics: [BodyMetrics] = [], owner: String? = nil, calendar: Calendar = .current) {
            self.metrics = metrics.filter { !$0.isExcluded && $0.userId == owner }.sorted {
                $0.date == $1.date ? $0.id > $1.id : $0.date > $1.date
            }
            chronologicalDates = self.metrics.reversed().map(\.date)
            sourceOrder = metrics.map(EntryID.init)
            weightChanges = Self.weightChanges(in: self.metrics, calendar: calendar)
        }

        /// The @Published callback runs before the view model's stored array changes.
        /// Resolve its legacy index against this exact publication, never that older array.
        func sourceIndex(for id: EntryID) -> Int? { sourceOrder.firstIndex(of: id) }
        func selection(atSourceIndex index: Int) -> Selection? {
            guard sourceOrder.indices.contains(index) else { return nil }
            return metric(for: sourceOrder[index]).map(Selection.init)
        }

        func weightDeltaKilograms30d(for id: EntryID) -> Double? { weightChanges[id] }

        func weightChangeSentence(for id: EntryID, system: MeasurementSystem) -> String {
            let delta = weightChanges[id].map { system == .imperial ? $0 * 2.20462 : $0 }
            return HomeV2Copy.changeSentence(
                delta: delta.flatMap { $0.isFinite ? $0 : nil }, unit: HomeV2Copy.displayUnit(system)
            )
        }

        /// Two moving bounds cache each selected date's actual 30-day readings in
        /// one pass after the history sort. Future weights can never enter its window.
        private static func weightChanges(in metrics: [BodyMetrics], calendar: Calendar) -> [EntryID: Double] {
            let weights = metrics.reversed().compactMap { metric -> HomeV2EditorialPolicy.WeightReading? in
                guard let weight = metric.weight,
                      HomeV2WeightQuality.isWithinSupportedLoggingRange(weight) else { return nil }
                return .init(id: metric.id, date: metric.date, kilograms: weight)
            }
            var changes: [EntryID: Double] = [:]
            var lower = 0, upper = 0
            for metric in metrics.reversed() {
                guard let start = calendar.date(byAdding: .day, value: -30, to: metric.date) else { continue }
                while upper < weights.count, weights[upper].date <= metric.date { upper += 1 }
                while lower < upper, weights[lower].date < start { lower += 1 }
                guard upper - lower >= 2 else { continue }
                let delta = weights[upper - 1].kilograms - weights[lower].kilograms
                if delta.isFinite { changes[EntryID(metric)] = delta }
            }
            return changes
        }

        func reconcile(_ previous: Selection?) -> Selection? {
            guard let latest = metrics.first else { return nil }
            guard let previous, previous.id.owner == latest.userId else { return Selection(latest) }
            if let retained = metrics.first(where: { EntryID($0) == previous.id }) { return Selection(retained) }
            // On deletion, retain the closest surviving date; an equal-distance tie goes newer.
            return metrics.min {
                abs($0.date.timeIntervalSince(previous.date)) < abs($1.date.timeIntervalSince(previous.date))
            }.map(Selection.init)
        }

        func metric(for id: EntryID) -> BodyMetrics? { metrics.first { EntryID($0) == id } }
        func index(for id: EntryID) -> Int? { metrics.firstIndex { EntryID($0) == id } }
        func chronologicalPosition(for id: EntryID) -> Int {
            index(for: id).map { metrics.count - 1 - $0 } ?? 0
        }
        func id(atChronologicalPosition position: Int) -> EntryID? {
            guard chronologicalDates.indices.contains(position) else { return nil }
            return EntryID(metrics[metrics.count - 1 - position])
        }
        func adjusted(_ id: EntryID, newer: Bool) -> EntryID? {
            guard index(for: id) != nil else { return nil }
            let position = chronologicalPosition(for: id) + (newer ? 1 : -1)
            return self.id(atChronologicalPosition: position)
        }
    }

    /// One civil day for Today. The result is the stored samples in their
    /// existing order; nothing here rewrites imported measurements.
    static func metrics(
        onSameDayAs day: Date,
        in metrics: [BodyMetrics],
        owner: String?,
        calendar: Calendar = .current
    ) -> [BodyMetrics] {
        metrics.filter { metric in
            metric.userId == owner && calendar.isDate(metric.date, inSameDayAs: day)
        }
    }

    static func chronologicalIndices(in bodyMetrics: [BodyMetrics]) -> [Int] {
        bodyMetrics.indices.sorted {
            let first = bodyMetrics[$0], second = bodyMetrics[$1]
            return first.date == second.date ? first.id < second.id : first.date < second.date
        }
    }
    static func chronologicalPosition(of index: Int, in bodyMetrics: [BodyMetrics]) -> Int {
        chronologicalIndices(in: bodyMetrics).firstIndex(of: index) ?? 0
    }
    static func index(at position: Int, in bodyMetrics: [BodyMetrics]) -> Int? {
        let order = chronologicalIndices(in: bodyMetrics)
        return order.indices.contains(position) ? order[position] : nil
    }

    static func bodyFatSentence(for metric: BodyMetrics) -> String {
        guard let reading = HomeV2EditorialPolicy.bodyFat(in: metric) else {
            return "Body fat not logged for this day."
        }
        return "Body fat \(String(format: "%.1f", reading.percentage))% · \(reading.caption)"
    }
}

/// A real tap recognizer fails when the finger drags. A plain button can activate
/// at release during a horizontal card gesture before the pager has taken over.
private struct HomeV2PhotoTap: UIGestureRecognizerRepresentable {
    let onTap: () -> Void

    func makeUIGestureRecognizer(context: Context) -> UITapGestureRecognizer {
        UITapGestureRecognizer()
    }

    func handleUIGestureRecognizerAction(_ recognizer: UITapGestureRecognizer, context: Context) {
        if recognizer.state == .ended { onTap() }
    }
}

/// One-time coach mark for the signature interactions (JOV-6016): it teaches
/// swipe and scrub once, then leaves the surface permanently. Dismissal is
/// stored in AppStorage by the surface.
struct HomeV2TimelineCoachMark: View {
    let onDismiss: () -> Void

    var body: some View {
        Button(action: onDismiss) {
            Text(HomeV2Copy.timelineCoachHint)
                .scaledSystemFont(size: HomeV2Tokens.TypeSize.secondary, relativeTo: .subheadline)
                .foregroundStyle(HomeV2Tokens.Colors.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, HomeV2Tokens.Space.margin)
                .frame(minHeight: JovieTokens.minimumHitTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(HomeV2Copy.timelineCoachHint)
        .accessibilityHint("Double tap to dismiss")
        .accessibilityIdentifier("home_v2_timeline_coach")
    }
}
