//
// WeighInShortcut.swift
// LogYourBody
//
import Foundation

/// The words iOS shows when a weight is logged without the app.
enum WeighInShortcutCopy {
    static let notSaved = "Your weight wasn’t saved. Open LogYourBody and type it there."
    static let typeItHere = "Type your weight here."

    static func question(_ unit: BodyMetricIntentWeightUnit) -> String {
        "What’s your weight in \(HomeV2Copy.displayUnit(unit.system))?"
    }

    static func farOff(_ value: Double, unit: BodyMetricIntentWeightUnit, lastKilograms: Double) -> String {
        let typed = "\(String(format: "%.1f", value)) \(HomeV2Copy.displayUnit(unit.system))"
        let last = BodyMetricLoggingService.formattedWeight(lastKilograms, preferredSystem: unit.system)
        return "Log \(typed)? Your last weigh-in was \(last)."
    }
}

enum WeighInShortcutPolicy {
    /// A tenth of the last weight is further than a body goes between
    /// weigh-ins, and about as near as a mistyped digit lands.
    static let farOffShare = 0.1

    static func isFarOff(_ value: Double, unit: BodyMetricIntentWeightUnit, lastKilograms: Double) -> Bool {
        guard lastKilograms > 0,
              let kilograms = BodyMetricLoggingService.storedWeightInKilograms(displayWeight: value, unit: unit.storageUnit)
        else { return false }
        return abs(kilograms - lastKilograms) / lastKilograms > farOffShare
    }

    /// Errors with their own words, like being signed out or an impossible
    /// number, aren't a failed save.
    static func isFailedSave(_ error: Error) -> Bool {
        !(error is BodyMetricLoggingError || error is ValidationError || error is CancellationError)
    }
}

extension BodyMetricIntentWeightUnit {
    var system: MeasurementSystem { self == .kilograms ? .metric : .imperial }
}
