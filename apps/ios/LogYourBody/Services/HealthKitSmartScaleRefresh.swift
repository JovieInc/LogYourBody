//
// HealthKitSmartScaleRefresh.swift
// LogYourBody
//

import Foundation

/// Result of one foreground or observer scale reconciliation. A locked device
/// cannot read protected health data, so it defers instead of failing.
struct HealthKitSmartScaleRefreshResult: Equatable {
    enum Outcome: Equatable {
        case inactive
        case denied
        case unavailable
        case busy
        case refreshed
        case failed
        /// The device was locked, so protected health data could not be read.
        /// Neither a success nor a failure: retry after unlock.
        case deferred
    }

    var outcome: Outcome
    var imported = 0
    var skippedDuplicates = 0
    var skippedCovered = 0

    static let inactive = HealthKitSmartScaleRefreshResult(outcome: .inactive)
    static let denied = HealthKitSmartScaleRefreshResult(outcome: .denied)
    static let unavailable = HealthKitSmartScaleRefreshResult(outcome: .unavailable)
    static let busy = HealthKitSmartScaleRefreshResult(outcome: .busy)
    static let failed = HealthKitSmartScaleRefreshResult(outcome: .failed)
    static let deferred = HealthKitSmartScaleRefreshResult(outcome: .deferred)
}
