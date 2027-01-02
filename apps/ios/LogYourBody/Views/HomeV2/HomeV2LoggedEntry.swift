//
// HomeV2LoggedEntry.swift
// LogYourBody
//
import Foundation

/// A photo Today just saved. Taking it back is offered only when it made its own entry.
struct HomeV2SavedPhoto: Equatable {
    let url: String?
    let canUndo: Bool
}

/// What Home needs to show C2 and to undo it.
struct HomeV2LoggedEntry: Equatable {
    let metricId: String
    let userId: String
    let date: Date
    let previousMetric: BodyMetrics?
    let valueText: String
    let unit: String
    var savedMetric: BodyMetrics?
    /// The last Undo didn't go through, so the number is still saved.
    var undoFailed = false
    /// Set when the entry is a photo, not a number.
    var photo: HomeV2SavedPhoto?

    var confirmationText: String {
        valueText.isEmpty ? "Entry saved." : HomeV2Copy.loggedSentence(value: valueText, unit: unit)
    }
}
