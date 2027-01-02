//
// HealthKitOwnReading.swift
// LogYourBody
//
import Foundation
import HealthKit

/// Marks the copies LogYourBody writes to Apple Health, so an import never adds them back as second readings.
/// The reading is always saved in the app before its copy is written, so skipping a marked copy loses nothing.
enum HealthKitOwnReading {
    private static let prefix = "lyb.reading."

    /// A retry with the same record replaces the earlier copy in Apple Health instead of adding one.
    static func metadata(recordId: String) -> [String: Any] {
        [HKMetadataKeySyncIdentifier: prefix + recordId, HKMetadataKeySyncVersion: 1]
    }

    static func isOwn(_ metadata: BodyMetricSourceMetadata?) -> Bool {
        isOwn(syncIdentifier: metadata?.healthKitContext["sync_identifier"])
    }

    static func isOwn(syncIdentifier: String?) -> Bool {
        syncIdentifier?.hasPrefix(prefix) == true
    }
}

/// Where a logged reading is copied once the app has it.
protocol BodyMetricHealthCopying {
    var isAuthorized: Bool { get }
    func saveWeight(_ weight: Double, date: Date, recordId: String) async throws
    func saveBodyFatPercentage(_ percentage: Double, date: Date, recordId: String) async throws
}

extension HealthKitManager: BodyMetricHealthCopying {}
