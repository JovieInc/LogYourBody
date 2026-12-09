//
// HealthKitSmartScaleRefresh.swift
// LogYourBody
//

import Foundation

struct HealthKitSmartScaleRefreshResult: Equatable {
    enum Outcome: Equatable {
        case inactive
        case denied
        case unavailable
        case busy
        case refreshed
        case failed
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
