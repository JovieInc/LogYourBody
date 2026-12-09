//
// HealthKitImportBatch.swift
// LogYourBody
//

import Foundation
import CoreData
import HealthKit

/// HealthKit refuses protected reads while the device is locked, returning
/// `HKError.Code.errorDatabaseInaccessible` (code 6). That is an expected,
/// self-healing state: the read is deferred until protected data is available
/// again, never reported as an unexpected failure. Every other HealthKit
/// failure keeps its existing reporting and failure handling.
enum HealthKitReadFailurePolicy {
    /// True only for the documented locked-device result. Authorization
    /// denials, unavailable health data, no-data, and transport failures stay
    /// reportable errors.
    static func isProtectedDataUnavailable(_ error: Error) -> Bool {
        let nsError = error as NSError
        return nsError.domain == HKErrorDomain
            && nsError.code == HKError.Code.errorDatabaseInaccessible.rawValue
    }
}

/// Counts for one committed raw HealthKit import batch. One record is emitted
/// per batch so the import cost is measurable without per-sample sampling.
struct HealthKitImportBatchMetrics: Equatable, Sendable {
    let sampleCount: Int
    var lookupCount = 0
    var saveCount = 0
    var insertedCount = 0
    var updatedCount = 0
}

/// The batch was built for an account generation that no longer owns this
/// device. Nothing was written or published.
struct HealthKitImportAdmissionRefused: Error {}

/// Serializes raw HealthKit import batches so a lookup cannot race another
/// delivery. Separate from Core Data's save queue because each batch awaits an
/// account fence before its single commit.
private let healthKitImportBatchGate = AsyncGate()

extension CoreDataManager {
    func saveHKSample(_ sample: HKRawSample) async {
        await saveHKSamples([sample])
    }

    /// One lookup and one save per delivered batch, on a background context.
    /// `admission` fences publication: if the signed-in account generation
    /// changed while the batch was built, the context is rolled back and
    /// nothing is published over the newer account.
    func saveHKSamples(
        _ samples: [HKRawSample],
        admission: (@MainActor () throws -> Void)? = nil,
        observer: (@Sendable (HealthKitImportBatchMetrics) -> Void)? = nil
    ) async {
        guard !samples.isEmpty else { return }
        await healthKitImportBatchGate.wait()
        let metrics: HealthKitImportBatchMetrics
        do {
            metrics = try await commitHKSampleBatch(samples, admission: admission)
        } catch is HealthKitImportAdmissionRefused {
            // A newer account generation won. The stale batch publishes nothing.
            await healthKitImportBatchGate.signal()
            return
        } catch {
            await healthKitImportBatchGate.signal()
            let appError = AppError.coreData(operation: "saveHKSamples", underlying: error)
            ErrorReporter.shared.capture(
                appError,
                context: ErrorContext(feature: "coreData", operation: "saveHKSamples", screen: nil, userId: nil)
            )
            return
        }
        await healthKitImportBatchGate.signal()
        notifyHealthImportBatch(metrics, observer: observer)
    }

    private func commitHKSampleBatch(
        _ samples: [HKRawSample],
        admission: (@MainActor () throws -> Void)?
    ) async throws -> HealthKitImportBatchMetrics {
        let context = persistentContainer.newBackgroundContext()
        context.mergePolicy = NSMergeByPropertyObjectTrumpMergePolicy

        let totals = try await context.perform {
            PerfSignpost.measure("health_import_batch") {
                try HealthKitSampleBatchCommit.apply(samples, in: context)
            }
        }

        if let admission {
            do {
                try await admission()
            } catch {
                await context.perform { context.rollback() }
                throw HealthKitImportAdmissionRefused()
            }
        }

        let saved = try await context.perform { () -> Bool in
            guard context.hasChanges else { return false }
            try context.save()
            return true
        }
        // The background save is the batch's single publication: the main
        // view context merges once through automaticallyMergesChangesFromParent.
        return HealthKitImportBatchMetrics(
            sampleCount: samples.count,
            lookupCount: totals.lookupCount,
            saveCount: saved ? 1 : 0,
            insertedCount: totals.insertedCount,
            updatedCount: totals.updatedCount
        )
    }

    func saveBodyMetricsBatchAndWait(
        _ metrics: [BodyMetrics], userId: String, writeAdmission: WriteAdmission
    ) async throws {
        guard !metrics.isEmpty else { return }
        let context = persistentContainer.newBackgroundContext()
        try await context.perform {
            let request: NSFetchRequest<CachedBodyMetrics> = CachedBodyMetrics.fetchRequest()
            request.predicate = NSPredicate(format: "id IN %@", metrics.map(\.id))
            var existingByID: [String: CachedBodyMetrics] = [:]
            for row in try context.fetch(request) {
                if let id = row.id, existingByID[id] == nil { existingByID[id] = row }
            }
            for metric in metrics {
                let stored = try Self.upsertBodyMetric(
                    metric, for: userId, markAsSynced: false, existing: existingByID[metric.id], in: context
                )
                existingByID[metric.id] = stored
            }
        }
        try await writeAdmission()
        try await context.perform {
            if context.hasChanges { try context.save() }
        }
    }

    private func notifyHealthImportBatch(
        _ metrics: HealthKitImportBatchMetrics,
        observer: (@Sendable (HealthKitImportBatchMetrics) -> Void)?
    ) {
        PerfSignpost.event(
            "health_import_batch",
            "\(metrics.sampleCount) samples, \(metrics.insertedCount) inserted, \(metrics.updatedCount) updated"
        )
        observer?(metrics)
    }
}

extension HealthKitManager {
    func reconcileSmartScaleSamples(
        _ samples: [HealthKitSmartScaleSyncPolicy.Sample], for userId: String
    ) async throws -> [HealthKitSmartScaleSyncPolicy.Admission] {
        guard !samples.isEmpty else { return [] }
        let store = importCoreDataManager ?? .shared
        let context = store.persistentContainer.newBackgroundContext()
        let existing: [HealthKitSmartScaleSyncPolicy.Existing] = try await context.perform {
            let request: NSFetchRequest<CachedBodyMetrics> = CachedBodyMetrics.fetchRequest()
            request.predicate = NSPredicate(format: "userId == %@ AND isMarkedDeleted == NO", userId)
            request.sortDescriptors = [NSSortDescriptor(key: "date", ascending: false)]
            return try context.fetch(request).compactMap { cached in
                guard let metric = cached.toBodyMetrics() else { return nil }
                let ids = HealthKitSmartScaleSyncPolicy.recordedIdentities(metadata: metric.sourceMetadata)
                return HealthKitSmartScaleSyncPolicy.Existing(
                    source: metric.metricSource, date: metric.date, weightKg: metric.weight,
                    bodyFatPercent: metric.bodyFatPercentage, weightSampleId: ids.weight, bodyFatSampleId: ids.bodyFat
                )
            }
        }
        return HealthKitSmartScaleSyncPolicy.reconcile(authorized: true, samples: samples, existing: existing)
    }

    @discardableResult
    func persistHealthKitSamples(
        _ samples: [HKQuantitySample], unit: HKUnit, ownership: AuthManager.ProfileSessionOwnership?
    ) -> Task<Void, Never>? {
        guard !samples.isEmpty, let ownership else { return nil }

        return Task.detached(priority: .background) { [weak self] in
            guard let self = self else { return }
            guard await self.ownsImport(ownership) else { return }
            let userId = ownership.subject
            var rawSamples: [HKRawSample] = []

            for sample in samples {
                let metadata = self.metadataDictionary(from: sample.metadata)
                let storageUnit: HKUnit
                switch sample.quantityType.identifier {
                case HKQuantityTypeIdentifier.bodyMass.rawValue:
                    storageUnit = .gramUnit(with: .kilo)
                case HKQuantityTypeIdentifier.bodyFatPercentage.rawValue:
                    storageUnit = .percent()
                default:
                    storageUnit = unit
                }
                let hkSample = HKRawSample(
                    id: UUID().uuidString,
                    userId: userId,
                    hkUUID: sample.uuid.uuidString,
                    quantityType: sample.quantityType.identifier,
                    value: sample.quantity.doubleValue(for: storageUnit),
                    unit: storageUnit.unitString,
                    startDate: sample.startDate,
                    endDate: sample.endDate,
                    sourceName: sample.sourceRevision.source.name,
                    sourceBundleId: sample.sourceRevision.source.bundleIdentifier,
                    deviceManufacturer: sample.device?.manufacturer,
                    deviceModel: sample.device?.model,
                    deviceHardwareVersion: sample.device?.hardwareVersion,
                    deviceFirmwareVersion: sample.device?.firmwareVersion,
                    deviceSoftwareVersion: sample.device?.softwareVersion,
                    deviceLocalIdentifier: sample.device?.localIdentifier,
                    deviceUDI: sample.device?.udiDeviceIdentifier,
                    metadata: metadata,
                    createdAt: Date(),
                    updatedAt: Date()
                )

                rawSamples.append(hkSample)
            }

            guard await self.ownsImport(ownership) else { return }
            if let store = self.rawImportStore {
                await store(rawSamples)
            } else {
                // The batch re-checks ownership immediately before its single
                // save, so an account switch mid-import publishes nothing.
                let admission: CoreDataManager.WriteAdmission = { [weak self] in
                    guard let self,
                          (self.importAuthManager ?? .shared).ownsAccountSession(ownership) else {
                        throw HealthKitError.notAuthorized
                    }
                }
                await (self.importCoreDataManager ?? .shared).saveHKSamples(
                    rawSamples, admission: admission
                )
            }
        }
    }
}

extension HealthKitManager {
    struct SmartScalePersistCounts {
        var imported = 0
        var duplicates = 0
        var covered = 0
    }

    /// Commits every admitted scale reading with one save and one UI merge.
    /// Anchors advance only after this batch commits, and a refused admission
    /// (account change) commits nothing.
    func persistSmartScaleAdmissions(
        _ admissions: [HealthKitSmartScaleSyncPolicy.Admission],
        ownership: AuthManager.ProfileSessionOwnership
    ) async throws -> SmartScalePersistCounts {
        var counts = SmartScalePersistCounts()
        var metrics: [BodyMetrics] = []
        for admission in admissions {
            switch admission {
            case .imported(let sample):
                metrics.append(smartScaleMetric(sample, userId: ownership.subject))
                counts.imported += 1
            case .skippedDuplicate:
                counts.duplicates += 1
            case .skippedCovered:
                counts.covered += 1
            }
        }
        guard !metrics.isEmpty else { return counts }

        let cancellation = HealthKitImportCancellation()
        let writeAdmission: CoreDataManager.WriteAdmission = { [self] in
            guard !cancellation.isCancelled,
                  (importAuthManager ?? .shared).ownsAccountSession(ownership) else {
                throw HealthKitError.notAuthorized
            }
        }
        try await withTaskCancellationHandler {
            try await (importCoreDataManager ?? .shared).saveBodyMetricsBatchAndWait(
                metrics, userId: ownership.subject, writeAdmission: writeAdmission
            )
        } onCancel: {
            cancellation.cancel()
        }
        return counts
    }

    func smartScaleMetric(
        _ sample: HealthKitSmartScaleSyncPolicy.Sample, userId: String
    ) -> BodyMetrics {
        let now = Date()
        let isWeight = sample.kind == .weight
        let metadata = BodyMetricSourceMetadata(
            vendor: "apple_health", sourceName: sample.sourceName,
            sourceBundleId: sample.sourceBundleId, sampleId: sample.sampleId,
            quantityType: isWeight
                ? HKQuantityTypeIdentifier.bodyMass.rawValue
                : HKQuantityTypeIdentifier.bodyFatPercentage.rawValue,
            importedAt: now.formatted(.iso8601)
        )
        return BodyMetrics(
            id: UUID().uuidString, userId: userId, date: sample.date, weight: isWeight ? sample.value : nil,
            weightUnit: "kg", bodyFatPercentage: isWeight ? nil : sample.value,
            bodyFatMethod: isWeight ? nil : "HealthKit", muscleMass: nil, boneMass: nil,
            notes: "Imported from Apple Health", photoUrl: nil,
            dataSource: BodyMetricSource.healthKit.rawValue, sourceMetadata: metadata,
            createdAt: now, updatedAt: now
        )
    }
}
