//
// UITestDaysFixture.swift
// LogYourBody
//
#if DEBUG
import SwiftUI

/// The list of days, one day and its drawers, each in one state with made-up
/// numbers and nothing real behind it: `-lybUITestDays day`.
enum DaysFixture: String, CaseIterable {
    case list, empty
    case day, noPhoto, note, gap, ahead
    case edit, editEmpty, delete, notSaved, notDeleted

    static var current: DaysFixture? {
        UserDefaults.standard.string(forKey: "lybUITestDays").flatMap { DaysFixture(rawValue: $0) }
    }
}

struct DaysFixtureView: View {
    let page: DaysFixture
    @State private var day: Date
    private let photo: String?
    private let metrics: [BodyMetrics]

    private static let calendar = Calendar.current
    /// Wednesday, Dec 23, like the drawings.
    private static let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 9, minute: 41)) ?? Date()

    private static let readings: [(month: Int, day: Int, pounds: Double, bodyFat: Double?, hasPhoto: Bool)] = [
        (12, 23, 181.0, 15.8, true), (12, 22, 181.3, 15.9, false), (12, 20, 181.4, nil, false),
        (12, 18, 181.9, 16.0, false), (12, 16, 182.5, 16.2, true), (12, 15, 182.6, 16.2, false),
        (12, 13, 182.7, 16.3, true), (12, 7, 183.6, 16.4, false), (11, 30, 185.2, 17.0, false)
    ]

    init(page: DaysFixture) {
        self.page = page
        let photo = try? AddPhotoFixture.write(UIImage(named: "SetupFirstPhoto") ?? UIImage())
        self.photo = photo
        metrics = Self.readings.map { reading in
            Self.metric(
                month: reading.month, day: reading.day, pounds: reading.pounds, bodyFat: reading.bodyFat,
                photo: reading.hasPhoto && page != .noPhoto ? photo : nil,
                note: page == .note ? "Slept badly, ate late. Leg day." : nil
            )
        }
        let shown = switch page {
        case .gap: 17
        case .ahead: 25
        default: 16
        }
        _day = State(initialValue: Self.date(month: 12, day: shown))
    }

    var body: some View {
        NavigationStack {
            switch page {
            case .list, .empty: list
            case .day, .noPhoto, .note, .gap, .ahead: context
            default: context.sheet(isPresented: .constant(true)) { drawer }
            }
        }
        .defaultAppStorage(.standard)
    }

    private var list: some View {
        HomeV2EntriesView(
            sections: page == .empty ? [] : HomeV2EntriesPolicy.sections(
                metrics: metrics, unit: "lb", weightValue: { $0.weight.map { $0 / 0.453_592_37 } },
                hasPhoto: { $0.photoUrl != nil }, now: Self.now
            ),
            onSelect: { _ in }, onLog: {}, onBack: {}, now: Self.now
        )
    }

    private var context: some View {
        HomeV2ContextView(
            bodyMetrics: metrics, selectedDay: $day, detail: detail, onClose: {}, onEditEntry: { _ in }, onLogWeight: { _ in },
            onAddPhoto: { _ in }, onOpenPhoto: { _ in }, now: Self.now
        )
    }

    private var drawer: some View {
        let step: HomeV2EditDayDrawer.Step = switch page {
        case .delete: .confirmingDelete
        case .notSaved: .notSaved
        case .notDeleted: .notDeleted
        default: .editing
        }
        return HomeV2EditDayDrawer(
            model: HomeV2EditDayModel(
                date: day, unit: "lb", weight: page == .editEmpty ? nil : 182.5, bodyFat: page == .editEmpty ? nil : 16.2,
                photoURL: photo, keepsHealthCopy: true, now: Self.now
            ),
            step: step, onSave: { _, _ in false }, onDelete: { false }, onPhoto: {}
        )
    }

    private func detail(_ date: Date) -> HomeV2DayDetail {
        guard let metric = metrics.first(where: { Self.calendar.isDate($0.date, inSameDayAs: date) }) else {
            return HomeV2DayDetail(date: date, metric: nil, rows: [], note: nil, photoURL: nil)
        }
        let source = "Smart scale, 7:09 AM"
        return HomeV2DayDetail(
            date: date, metric: metric,
            rows: [
                HomeV2DayEntryRow(id: "weight", label: "Weight", subline: source, value: "182.5 lb", showsSource: true),
                HomeV2DayEntryRow(id: "body_fat", label: "Body fat", subline: source, value: "16.2 %", showsSource: true),
                HomeV2DayEntryRow(id: "ffmi", label: "FFMI", subline: "Estimated", value: "21.8"),
                HomeV2DayEntryRow(id: "steps", label: "Steps", subline: "Apple Health", value: "9,931")
            ],
            note: metric.notes, photoURL: metric.photoUrl
        )
    }

    private static func date(month: Int, day: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: 7, minute: 9)) ?? now
    }

    private static func metric(
        month: Int, day: Int, pounds: Double, bodyFat: Double?, photo: String?, note: String?
    ) -> BodyMetrics {
        let date = date(month: month, day: day)
        return BodyMetrics(
            id: "day-\(month)-\(day)", userId: "fixture", date: date, weight: pounds * 0.453_592_37, weightUnit: "kg",
            bodyFatPercentage: bodyFat, bodyFatMethod: nil, muscleMass: nil, boneMass: nil, notes: note, photoUrl: photo,
            dataSource: "manual", createdAt: date, updatedAt: date
        )
    }
}
#endif
