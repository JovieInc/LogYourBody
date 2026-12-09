//
// HealthKitSampleBatchCommit.swift
// LogYourBody
//

import Foundation
import CoreData
import HealthKit

/// Upserts a delivered batch of raw HealthKit samples with one lookup and one
/// save. Rows are matched by UUID, sync identifier, and retired-sample history
/// in a single fetch so a large import never re-scans the whole quantity type
/// once per sample.
enum HealthKitSampleBatchCommit {
    struct Totals: Equatable {
        var lookupCount = 0
        var insertedCount = 0
        var updatedCount = 0
    }

    struct Group: Hashable {
        let userId: String
        let quantityType: String
        let sourceBundleId: String?

        init(userId: String, quantityType: String, sourceBundleId: String?) {
            self.userId = userId
            self.quantityType = quantityType
            self.sourceBundleId = sourceBundleId
        }

        init(sample: HKRawSample) {
            self.init(
                userId: sample.userId, quantityType: sample.quantityType,
                sourceBundleId: sample.sourceBundleId
            )
        }
    }

    private struct UUIDKey: Hashable {
        let group: Group
        let uuid: String
    }

    private struct SyncKey: Hashable {
        let group: Group
        let syncID: String
    }

    /// A fetched row plus the identity indexes built from its metadata. A class
    /// so every index shares the same mutable replacement history during a batch.
    private final class RowState {
        let object: CachedHKSample
        let group: Group
        var hkUUID: String { object.hkUUID ?? "" }
        var syncID: String?
        var syncVersion: Int
        var replacedUUIDs: [String]

        init(object: CachedHKSample, group: Group) {
            self.object = object
            self.group = group
            let metadata = object.metadataJSON.flatMap {
                try? JSONDecoder().decode([String: String].self, from: $0)
            } ?? [:]
            syncID = metadata[HKMetadataKeySyncIdentifier].flatMap { $0.isEmpty ? nil : $0 }
            syncVersion = Int(metadata[HKMetadataKeySyncVersion] ?? "") ?? 0
            replacedUUIDs = (metadata["LYBReplacedSampleUUIDs"] ?? "")
                .components(separatedBy: ",")
                .filter { !$0.isEmpty }
        }
    }

    static func apply(_ samples: [HKRawSample], in context: NSManagedObjectContext) throws -> Totals {
        var totals = Totals()
        let states = try existingRows(for: samples, in: context)
        totals.lookupCount = 1

        var byUUID: [UUIDKey: RowState] = [:]
        var bySyncID: [SyncKey: RowState] = [:]
        var byRetiredUUID: [UUIDKey: RowState] = [:]
        for state in states {
            register(state, byUUID: &byUUID, bySyncID: &bySyncID, byRetiredUUID: &byRetiredUUID)
        }

        for sample in samples {
            let group = Group(sample: sample)
            let uuidKey = UUIDKey(group: group, uuid: sample.hkUUID)
            // The same UUID is never rewritten, even when the value changed.
            if byUUID[uuidKey] != nil { continue }

            let syncID = sample.metadata?[HKMetadataKeySyncIdentifier].flatMap { $0.isEmpty ? nil : $0 }
            if let syncID, let state = bySyncID[SyncKey(group: group, syncID: syncID)] {
                guard !state.replacedUUIDs.contains(sample.hkUUID),
                      syncVersion(of: sample) >= state.syncVersion else { continue }
                state.replacedUUIDs.append(state.hkUUID)
                state.syncVersion = syncVersion(of: sample)
                apply(sample, to: state)
                byUUID[uuidKey] = state
                register(state, byUUID: &byUUID, bySyncID: &bySyncID, byRetiredUUID: &byRetiredUUID)
                totals.updatedCount += 1
                continue
            }
            // A retired sample must not resurrect after its source edited it.
            if let state = byRetiredUUID[uuidKey] {
                byUUID[uuidKey] = state
                continue
            }

            let state = insert(sample, syncID: syncID, context: context)
            register(state, byUUID: &byUUID, bySyncID: &bySyncID, byRetiredUUID: &byRetiredUUID)
            totals.insertedCount += 1
        }

        return totals
    }

    /// One fetch covers the whole batch: its users, its quantity types, and its
    /// sources. Sync identifiers and retired UUIDs live in metadata JSON, so
    /// identity matching happens in memory from this single result set.
    private static func existingRows(
        for samples: [HKRawSample], in context: NSManagedObjectContext
    ) throws -> [RowState] {
        let request: NSFetchRequest<CachedHKSample> = CachedHKSample.fetchRequest()
        var predicates: [NSPredicate] = [
            NSPredicate(format: "userId IN %@", Array(Set(samples.map(\.userId)))),
            NSPredicate(format: "quantityType IN %@", Array(Set(samples.map(\.quantityType))))
        ]
        let bundleIds = Set(samples.compactMap(\.sourceBundleId))
        var sourcePredicates: [NSPredicate] = []
        if !bundleIds.isEmpty {
            sourcePredicates.append(NSPredicate(format: "sourceBundleId IN %@", Array(bundleIds)))
        }
        if samples.contains(where: { $0.sourceBundleId == nil }) {
            sourcePredicates.append(NSPredicate(format: "sourceBundleId == nil"))
        }
        if !sourcePredicates.isEmpty {
            predicates.append(NSCompoundPredicate(orPredicateWithSubpredicates: sourcePredicates))
        }
        let uuids = Set(samples.map(\.hkUUID))
        if uuids.count <= 500,
           !samples.contains(where: { $0.metadata?[HKMetadataKeySyncIdentifier]?.isEmpty == false }) {
            predicates.append(NSPredicate(format: "hkUUID IN %@", Array(uuids)))
        }
        request.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: predicates)
        request.returnsObjectsAsFaults = false

        return try context.fetch(request).compactMap { object in
            guard let userId = object.userId, let quantityType = object.quantityType else { return nil }
            return RowState(
                object: object,
                group: Group(userId: userId, quantityType: quantityType, sourceBundleId: object.sourceBundleId)
            )
        }
    }

    private static func register(
        _ state: RowState,
        byUUID: inout [UUIDKey: RowState],
        bySyncID: inout [SyncKey: RowState],
        byRetiredUUID: inout [UUIDKey: RowState]
    ) {
        byUUID[UUIDKey(group: state.group, uuid: state.hkUUID)] = state
        if let syncID = state.syncID {
            bySyncID[SyncKey(group: state.group, syncID: syncID)] = state
        }
        for uuid in state.replacedUUIDs where !uuid.isEmpty {
            byRetiredUUID[UUIDKey(group: state.group, uuid: uuid)] = state
        }
    }

    private static func syncVersion(of sample: HKRawSample) -> Int {
        Int(sample.metadata?[HKMetadataKeySyncVersion] ?? "") ?? 0
    }

    private static func insert(
        _ sample: HKRawSample, syncID: String?, context: NSManagedObjectContext
    ) -> RowState {
        let object = CachedHKSample(context: context)
        object.id = BodyMetricSourceMetadata(
            sourceBundleId: sample.sourceBundleId, sampleId: sample.hkUUID, quantityType: sample.quantityType
        ).recordingHealthKitContext([
            "sync_identifier": syncID ?? ""
        ]).healthKitRecordID(userId: sample.userId) ?? sample.id
        object.createdAt = sample.createdAt
        let state = RowState(object: object, group: Group(sample: sample))
        state.syncID = syncID
        state.syncVersion = syncVersion(of: sample)
        apply(sample, to: state)
        return state
    }

    private static func apply(_ sample: HKRawSample, to state: RowState) {
        let object = state.object
        var metadata = sample.metadata ?? [:]
        if !state.replacedUUIDs.isEmpty {
            metadata["LYBReplacedSampleUUIDs"] = state.replacedUUIDs.joined(separator: ",")
        }
        object.hkUUID = sample.hkUUID
        object.userId = sample.userId
        object.quantityType = sample.quantityType
        object.value = sample.value
        object.unit = sample.unit
        object.startDate = sample.startDate
        object.endDate = sample.endDate
        object.sourceName = sample.sourceName
        object.sourceBundleId = sample.sourceBundleId
        object.deviceManufacturer = sample.deviceManufacturer
        object.deviceModel = sample.deviceModel
        object.deviceHardwareVersion = sample.deviceHardwareVersion
        object.deviceFirmwareVersion = sample.deviceFirmwareVersion
        object.deviceSoftwareVersion = sample.deviceSoftwareVersion
        object.deviceLocalIdentifier = sample.deviceLocalIdentifier
        object.deviceUDI = sample.deviceUDI
        object.updatedAt = sample.updatedAt
        if !metadata.isEmpty, let data = try? JSONEncoder().encode(metadata) {
            object.metadataJSON = data
        } else {
            object.metadataJSON = nil
        }
    }
}
