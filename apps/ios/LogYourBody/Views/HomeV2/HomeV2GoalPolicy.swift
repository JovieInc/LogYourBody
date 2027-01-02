//
// HomeV2GoalPolicy.swift
// LogYourBody
//
import Foundation

enum HomeV2GoalCopy {
    static let goals = "Goals"
    static let goal = "Goal"
    static let emptyTitle = "What are you after?"
    static let emptyDetail = "Pick a weight or a body fat, and Today shows how far you have to go."
    static let setGoal = "Set a goal"
    static let add = "Add"
    static let remove = "Remove"
    static let removeGoals = "Remove goals"
    static let there = "You’re there"
    static let steps = "Steps a day"
}

/// What a goal can be about. Steps have a page of their own, without the tabs.
enum HomeV2GoalKind: String, CaseIterable, Identifiable {
    case weight
    case bodyFat
    case ffmi
    case steps

    static let body: [HomeV2GoalKind] = [.weight, .bodyFat, .ffmi]

    var id: String { rawValue }

    var title: String {
        switch self {
        case .weight: "Weight"
        case .bodyFat: "Body fat"
        case .ffmi: "FFMI"
        case .steps: HomeV2GoalCopy.steps
        }
    }

    func unit(_ system: MeasurementSystem) -> String? {
        switch self {
        case .weight: HomeV2Copy.displayUnit(system)
        case .bodyFat: "%"
        case .ffmi, .steps: nil
        }
    }

    func range(_ system: MeasurementSystem) -> ClosedRange<Double> {
        switch self {
        case .weight: HomeV2WeightStepPolicy.range(unit: HomeV2Copy.displayUnit(system))
        case .bodyFat: 3...60
        case .ffmi: 10...30
        case .steps: 1_000...100_000
        }
    }

    var fractionDigits: Int { self == .steps ? 0 : 1 }

    var integerDigits: Int {
        switch self {
        case .weight: 3
        case .bodyFat, .ffmi: 2
        case .steps: 6
        }
    }
}

/// Today's numbers, in kilograms and percent, for "6 lb less than today".
struct HomeV2GoalToday: Equatable, Sendable {
    var weightKilograms: Double?
    var bodyFat: Double?
    var ffmi: Double?

    func value(_ kind: HomeV2GoalKind, system: MeasurementSystem) -> Double? {
        switch kind {
        case .weight: weightKilograms.map { system == .imperial ? UnitConversion.kgToLbs($0) : $0 }
        case .bodyFat: bodyFat
        case .ffmi: ffmi
        case .steps: nil
        }
    }

    /// The newest reading of each, since they aren't always taken together.
    static func latest(in metrics: [BodyMetrics], owner: String, heightCentimeters: Double?) -> HomeV2GoalToday {
        let newestFirst = metrics.sorted { $0.date > $1.date }
        return HomeV2GoalToday(
            weightKilograms: newestFirst.lazy.compactMap { HomeV2EditorialPolicy.weight(in: $0) }.first,
            bodyFat: newestFirst.lazy.compactMap { HomeV2EditorialPolicy.bodyFat(in: $0)?.percentage }.first,
            ffmi: newestFirst.lazy.compactMap {
                HomeV2EditorialPolicy.ffmi(in: $0, owner: owner, heightCm: heightCentimeters)
            }.first
        )
    }
}

enum HomeV2GoalPolicy {
    /// The number as the page shows it: one decimal at most, steps with commas.
    static func text(_ value: Double, for kind: HomeV2GoalKind) -> String {
        kind == .steps ? Int(value.rounded()).formatted() : HomeV2YouPolicy.number(value)
    }

    static func withUnit(_ value: Double, for kind: HomeV2GoalKind, system: MeasurementSystem) -> String {
        let number = text(value, for: kind)
        return switch kind {
        case .weight: "\(number) \(HomeV2Copy.displayUnit(system))"
        case .bodyFat: "\(number)%"
        case .ffmi, .steps: number
        }
    }

    /// "6 lb less than today", while a goal is being typed.
    static func comparison(
        _ goal: Double, today: Double?, kind: HomeV2GoalKind, system: MeasurementSystem
    ) -> String? {
        guard let today else { return nil }
        let gap = ((goal - today) * 10).rounded() / 10
        guard gap != 0 else { return "The same as today" }
        return "\(gapText(abs(gap), kind: kind, system: system)) \(gap < 0 ? "less" : "more") than today"
    }

    /// "6 lb to go", once it is set.
    static func remaining(
        _ goal: Double, today: Double?, kind: HomeV2GoalKind, system: MeasurementSystem
    ) -> String? {
        guard let today else { return nil }
        let gap = (abs(goal - today) * 10).rounded() / 10
        return gap == 0 ? HomeV2GoalCopy.there : "\(gapText(gap, kind: kind, system: system)) to go"
    }

    /// Body fat moves in points: 3% less would read as a share of it.
    private static func gapText(_ gap: Double, kind: HomeV2GoalKind, system: MeasurementSystem) -> String {
        guard kind == .bodyFat else { return withUnit(gap, for: kind, system: system) }
        let number = text(gap, for: kind)
        return "\(number) \(number == "1" ? "point" : "points")"
    }

    /// What to change, in place of the comparison.
    static func rangeText(_ kind: HomeV2GoalKind, system: MeasurementSystem) -> String {
        let range = kind.range(system)
        let low = text(range.lowerBound, for: kind)
        let high = withUnit(range.upperBound, for: kind, system: system)
        return "\(kind == .steps ? "Step" : kind.title) goals go from \(low) to \(high)"
    }

    /// A goal that can be saved, or nil while the number is out of range.
    static func value(_ text: String, for kind: HomeV2GoalKind, system: MeasurementSystem) -> Double? {
        guard let value = HomeV2WeightStepPolicy.parse(text), kind.range(system).contains(value) else { return nil }
        return value
    }
}
