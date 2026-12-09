//
// HealthKitImportBatchTests.swift
// LogYourBodyTests
//

import XCTest
import CoreData
import HealthKit
@testable import LogYourBody

@MainActor
final class HealthKitImportBatchTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suiteName = ""
    private var auth: AuthManager!
    private var coreData: CoreDataManager!
    private let owner = "health-import-batch"
    private let date = Date(timeIntervalSince1970: 1_800_000_000)

    /// Collects batch records from the background commit without racing XCTest.
    private final class MetricsBox: @unchecked Sendable {
        private let lock = NSLock()
        private var stored: [HealthKitImportBatchMetrics] = []

        var records: [HealthKitImportBatchMetrics] {
            lock.lock()
            defer { lock.unlock() }
            return stored
        }

        func append(_ metrics: HealthKitImportBatchMetrics) {
            lock.lock()
            stored.append(metrics)
            lock.unlock()
        }
    }

    override func setUpWithError() throws {
        try super.setUpWithError()
        suiteName = "HealthKitImportBatchTests.\(UUID().uuidString)"
        defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [HealthImportNoNetworkProtocol.self]
        auth = AuthManager(userDefaults: defaults, urlSession: URLSession(configuration: configuration))
        auth.authSession = .localFixture(subject: owner, email: "batch@example.invalid", accessToken: "synthetic")
        auth.currentUser = LocalUser(
            id: owner, email: "batch@example.invalid", name: "Batch fixture",
            avatarUrl: nil, profile: nil, onboardingCompleted: true
        )
        let store = NSPersistentStoreDescription()
        store.type = NSInMemoryStoreType
        store.shouldAddStoreAsynchronously = false
        coreData = CoreDataManager(persistentStoreDescriptions: [store])
    }

    override func tearDown() {
        defaults?.removePersistentDomain(forName: suiteName)
        auth = nil
        coreData = nil
        defaults = nil
        super.tearDown()
    }

    private func raw(
        _ uuid: String, value: Double = 80, source: String = "test.scale",
        metadata: [String: String]? = nil
    ) -> HKRawSample {
        HKRawSample(
            id: UUID().uuidString, userId: owner, hkUUID: uuid,
            quantityType: HKQuantityTypeIdentifier.bodyMass.rawValue, value: value, unit: "kg",
            startDate: date, endDate: date, sourceName: source, sourceBundleId: source,
            deviceManufacturer: nil, deviceModel: nil, deviceHardwareVersion: nil,
            deviceFirmwareVersion: nil, deviceSoftwareVersion: nil, deviceLocalIdentifier: nil,
            deviceUDI: nil, metadata: metadata, createdAt: date, updatedAt: date
        )
    }

    private func storedRows() async throws -> [(hkUUID: String, value: Double)] {
        let context = coreData.persistentContainer.newBackgroundContext()
        return try await context.perform {
            let request: NSFetchRequest<CachedHKSample> = CachedHKSample.fetchRequest()
            return try context.fetch(request).map { ($0.hkUUID ?? "", $0.value) }
        }
    }

    func testOneDeliveryUsesOneLookupAndOneSave() async throws {
        let box = MetricsBox()
        let samples = (0..<250).map { raw("batch-\($0)") }

        await coreData.saveHKSamples(samples, observer: { box.append($0) })

        XCTAssertEqual(box.records.count, 1, "The whole delivery must publish one batch")
        XCTAssertEqual(box.records.first?.lookupCount, 1)
        XCTAssertEqual(box.records.first?.saveCount, 1)
        XCTAssertEqual(box.records.first?.sampleCount, 250)
        XCTAssertEqual(box.records.first?.insertedCount, 250)
        let rows = try await storedRows()
        XCTAssertEqual(rows.count, 250)
    }

    func testRefusedAdmissionPublishesNothing() async throws {
        let box = MetricsBox()
        let samples = (0..<20).map { raw("refused-\($0)") }
        let refuse: @MainActor () throws -> Void = { throw HealthKitError.notAuthorized }

        await coreData.saveHKSamples(samples, admission: refuse, observer: { box.append($0) })

        XCTAssertTrue(box.records.isEmpty, "A stale account generation must not publish a batch")
        let rows = try await storedRows()
        XCTAssertTrue(rows.isEmpty)
    }

    func testSyncIdentifierEditRewritesOneRowAndRetiresTheOldUUID() async throws {
        let original = raw(
            "scale-old", value: 80,
            metadata: [HKMetadataKeySyncIdentifier: "scale/reading", HKMetadataKeySyncVersion: "1"]
        )
        await coreData.saveHKSamples([original])

        let edited = raw(
            "scale-new", value: 79,
            metadata: [HKMetadataKeySyncIdentifier: "scale/reading", HKMetadataKeySyncVersion: "2"]
        )
        let box = MetricsBox()
        await coreData.saveHKSamples([edited], observer: { box.append($0) })

        var rows = try await storedRows()
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows.first?.hkUUID, "scale-new")
        XCTAssertEqual(rows.first?.value, 79)
        XCTAssertEqual(box.records.first?.updatedCount, 1)

        // A stale delivery of the retired UUID must not resurrect the old value.
        await coreData.saveHKSamples([original])
        rows = try await storedRows()
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows.first?.value, 79)
    }

    func testSameBatchEditsRetireEachEarlierUUID() async throws {
        func reading(_ uuid: String, value: Double) -> HKRawSample {
            raw(
                uuid, value: value,
                metadata: [HKMetadataKeySyncIdentifier: "scale/reading", HKMetadataKeySyncVersion: "1"]
            )
        }
        let original = reading("original", value: 80)
        let intermediate = reading("intermediate", value: 79)
        let edited = reading("edited", value: 78)
        await coreData.saveHKSamples([original, intermediate, edited])
        await coreData.saveHKSamples([intermediate, original])

        let rows = try await storedRows()
        XCTAssertEqual(rows.map(\.hkUUID), ["edited"])
        XCTAssertEqual(rows.map(\.value), [78])
    }

    func testBodyMetricsBatchCommitsEveryMetricInOneCall() async throws {
        let metrics = (0..<5).map { index in
            BodyMetrics(
                id: "batch-metric-\(index)", userId: owner,
                date: date.addingTimeInterval(Double(index) * 86_400),
                weight: 80 + Double(index), weightUnit: "kg", bodyFatPercentage: nil,
                bodyFatMethod: nil, muscleMass: nil, boneMass: nil, notes: nil,
                photoUrl: nil, dataSource: BodyMetricSource.healthKit.rawValue,
                sourceMetadata: nil, createdAt: date, updatedAt: date
            )
        }

        do {
            try await coreData.saveBodyMetricsBatchAndWait(metrics, userId: owner) {
                throw HealthKitError.notAuthorized
            }
            XCTFail("A refused batch must fail before publication")
        } catch HealthKitError.notAuthorized {}

        let context = coreData.persistentContainer.newBackgroundContext()
        func storedIDs() async throws -> Set<String> {
            try await context.perform {
                let request: NSFetchRequest<CachedBodyMetrics> = CachedBodyMetrics.fetchRequest()
                return Set(try context.fetch(request).compactMap(\.id))
            }
        }
        let rejectedRows = try await storedIDs()
        XCTAssertTrue(rejectedRows.isEmpty)
        try await coreData.saveBodyMetricsBatchAndWait(metrics, userId: owner) {}
        let rows = try await storedIDs()
        XCTAssertEqual(rows, Set(metrics.map(\.id)))
    }

    func testRepeatedDeliverySkipsEveryRowWithoutSaving() async throws {
        let samples = (0..<10).map { raw("repeat-\($0)") }
        await coreData.saveHKSamples(samples)

        let box = MetricsBox()
        await coreData.saveHKSamples(samples, observer: { box.append($0) })

        XCTAssertEqual(box.records.first?.lookupCount, 1)
        XCTAssertEqual(box.records.first?.saveCount, 0, "Identical samples must not rewrite rows")
        XCTAssertEqual(box.records.first?.insertedCount, 0)
        XCTAssertEqual(box.records.first?.updatedCount, 0)
    }

    func testAccountSwitchMidImportRefusesTheStaleBatch() async throws {
        let staleOwnership = try XCTUnwrap(auth.captureAccountSession())
        auth.authSession = .localFixture(
            subject: "health-import-batch-other", email: "other@example.invalid", name: "Other"
        )
        auth.currentUser = LocalUser(
            id: "health-import-batch-other", email: "other@example.invalid", name: "Other",
            avatarUrl: nil, profile: nil, onboardingCompleted: true
        )
        let currentAuth = try XCTUnwrap(auth)
        let admission: @MainActor () throws -> Void = {
            guard currentAuth.ownsAccountSession(staleOwnership) else { throw HealthKitError.notAuthorized }
        }

        await coreData.saveHKSamples([raw("stale-only")], admission: admission)

        let rows = try await storedRows()
        XCTAssertTrue(rows.isEmpty, "A superseded account generation publishes nothing")
    }

    private final class SaveCounter: @unchecked Sendable {
        private let lock = NSLock()
        private var value = 0

        var count: Int {
            lock.lock()
            defer { lock.unlock() }
            return value
        }

        func increment() {
            lock.lock()
            value += 1
            lock.unlock()
        }
    }

    func testSmartScaleDeliveryCommitsItsReadingsInOneSave() async throws {
        let samples = try (0..<3).map { index in
            try XCTUnwrap(HealthKitSmartScaleSyncPolicy.makeSample(
                sampleId: "scale-\(index)", kind: .weight, value: 80 + Double(index),
                date: date.addingTimeInterval(Double(index) * 86_400),
                sourceName: "Renpho", sourceBundleId: "com.renpho"
            ))
        }
        let manager = HealthKitManager(
            userDefaults: defaults, authManager: auth, coreDataManager: coreData,
            syncTrigger: {}, importCompletion: { _ in }, bodyScoreRecalculationTrigger: {},
            bodyFatOnlyImportEnabled: { true }
        )
        manager.isAuthorized = true
        manager.smartScaleSyncEnabled = { true }
        manager.smartScaleSampleQuery = { _ in
            HealthKitSmartScaleQueryResult(
                samples: samples, anchors: HealthKitSmartScaleAnchors()
            )
        }

        let saves = SaveCounter()
        let viewContext = coreData.viewContext
        let coordinator = coreData.persistentContainer.persistentStoreCoordinator
        let merge = expectation(description: "One view-context merge for the delivery")
        let observer = NotificationCenter.default.addObserver(
            forName: .NSManagedObjectContextDidSave, object: nil, queue: nil
        ) { notification in
            guard let context = notification.object as? NSManagedObjectContext,
                  context.persistentStoreCoordinator === coordinator else { return }
            saves.increment()
        }
        let mergeObserver = NotificationCenter.default.addObserver(
            forName: NSManagedObjectContext.didMergeChangesObjectIDsNotification, object: viewContext, queue: nil
        ) { _ in merge.fulfill() }
        defer { NotificationCenter.default.removeObserver(observer) }
        defer { NotificationCenter.default.removeObserver(mergeObserver) }

        let result = await manager.performSmartScaleRefresh()

        XCTAssertEqual(result.outcome, .refreshed)
        XCTAssertEqual(result.imported, 3)
        XCTAssertEqual(saves.count, 1, "A delivery must commit once, not once per sample")
        await fulfillment(of: [merge], timeout: 2)
    }

    func testOnlyLockedDeviceReadsAreDeferred() {
        func healthKit(_ code: HKError.Code) -> Error {
            NSError(domain: HKErrorDomain, code: code.rawValue)
        }

        XCTAssertTrue(HealthKitReadFailurePolicy.isProtectedDataUnavailable(
            healthKit(.errorDatabaseInaccessible)
        ))
        for code: HKError.Code in [
            .errorAuthorizationDenied, .errorAuthorizationNotDetermined,
            .errorHealthDataUnavailable, .errorNoData
        ] {
            XCTAssertFalse(HealthKitReadFailurePolicy.isProtectedDataUnavailable(healthKit(code)), "\(code)")
        }
        XCTAssertFalse(HealthKitReadFailurePolicy.isProtectedDataUnavailable(URLError(.timedOut)))
    }
}
