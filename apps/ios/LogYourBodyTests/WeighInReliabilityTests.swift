//
// WeighInReliabilityTests.swift
// LogYourBodyTests
//
import CoreData
import HealthKit
import XCTest
@testable import LogYourBody

/// A weigh-in is never lost, doubled or refused on the way through the Action button and Apple Health.
@MainActor
final class WeighInReliabilityTests: XCTestCase {
    private var previousUser: User?
    private var previousSession: ProductAuthSession?
    private let userId = "weigh-in-reliability"

    override func setUp() async throws {
        try await super.setUp()
        try await CoreDataManager.shared.deleteAllDataAndWait()
        await AuthManager.shared.ensureAuthInitializationTask().value
        previousUser = AuthManager.shared.currentUser
        previousSession = AuthManager.shared.authSession
        AuthManager.shared.authSession = nil
        AuthManager.shared.currentUser = User(
            id: userId, email: "weigh-in@example.invalid", name: "Weigh-in fixture",
            avatarUrl: nil, profile: nil, onboardingCompleted: true
        )
    }

    override func tearDown() async throws {
        AuthManager.shared.currentUser = previousUser
        AuthManager.shared.authSession = previousSession
        try await CoreDataManager.shared.deleteAllDataAndWait()
        try await super.tearDown()
    }

    func testAFailedHealthCopyKeepsTheWeighIn() async throws {
        let health = StubHealthCopy(failure: HKError(.errorHealthDataUnavailable))
        let result = try await log(health)

        XCTAssertEqual(result.completion.local, .saved)
        XCTAssertEqual(result.completion.healthKit, .failed)
        XCTAssertTrue(result.dialog.hasSuffix("Apple Health didn't save a copy."), result.dialog)
        let saved = await CoreDataManager.shared.fetchAllBodyMetrics(for: userId)
        XCTAssertEqual(saved.map(\.weight), [82.5])
        XCTAssertEqual(health.savedInAppFirst, [true])
    }

    func testRefusedHealthWritingSaysNothingMore() async throws {
        let result = try await log(StubHealthCopy(failure: HKError(.errorAuthorizationDenied)))

        XCTAssertEqual(result.completion.healthKit, .denied)
        XCTAssertFalse(result.dialog.contains("Apple Health"), result.dialog)
        let saved = await CoreDataManager.shared.fetchAllBodyMetrics(for: userId)
        XCTAssertEqual(saved.count, 1)
    }

    func testTheHealthCopyCarriesTheReadingsOwnRecord() async throws {
        let health = StubHealthCopy(failure: nil)
        let result = try await log(health)

        XCTAssertEqual(result.completion.healthKit, .saved)
        XCTAssertEqual(health.recordIds, [result.metrics.id])
    }

    func testAnImportSkipsTheAppsOwnCopyButKeepsTheScale() async throws {
        let store = NSPersistentStoreDescription()
        store.type = NSInMemoryStoreType
        store.shouldAddStoreAsynchronously = false
        let coreData = CoreDataManager(persistentStoreDescriptions: [store])
        AuthManager.shared.authSession = .localFixture(
            subject: userId, email: "weigh-in@example.invalid", accessToken: "synthetic"
        )
        let importer = HealthKitManager(
            authManager: .shared, coreDataManager: coreData, syncTrigger: {}, importCompletion: { _ in }
        )
        let day = Date(timeIntervalSince1970: 1_800_000_000)
        let own = HealthKitOwnReading.metadata(recordId: "typed")[HKMetadataKeySyncIdentifier] as? String

        for usesIdentity in [true, false] {
            let result = await importer.processBatchHealthKitData(
                weightHistory: [
                    sample(80, on: day, id: "own", syncIdentifier: try XCTUnwrap(own)),
                    sample(81, on: day.addingTimeInterval(86_400), id: "scale", syncIdentifier: "scale.1")
                ],
                bodyFatHistory: [], sampleIdentityPolicy: usesIdentity
            )
            XCTAssertGreaterThanOrEqual(result.skipped, 1)
        }
        let rows = await coreData.fetchAllBodyMetrics(for: userId)
        XCTAssertEqual(rows.compactMap(\.weight), [81])
    }

    func testLoggingOnALockedPhoneAsksToUnlockFirst() {
        XCTAssertEqual(LogWeightIntent.authenticationPolicy, .requiresLocalDeviceAuthentication)
        XCTAssertEqual(LogBodyFatIntent.authenticationPolicy, .requiresLocalDeviceAuthentication)
    }

    func testOnlyPhonesWithAnActionButtonAreOfferedIt() {
        for model in ["iPhone16,1", "iPhone16,2", "iPhone17,3", "iPhone17,5", "iPhone18,1", "iPhone18,4", "iPhone19,3"] {
            XCTAssertTrue(ActionButtonSupport.isAvailable(model: model), model)
        }
        // iPhone 15, iPhone 14 Pro, iPhone Duo, iPad, and a model that can't be read.
        for model in ["iPhone15,4", "iPhone15,2", "iPhone19,4", "iPad16,3", "arm64", "iPhone", ""] {
            XCTAssertFalse(ActionButtonSupport.isAvailable(model: model), model)
        }
    }

    private func log(_ health: StubHealthCopy) async throws -> BodyMetricLoggingResult {
        try await BodyMetricLoggingService(healthCopy: health).log(weight: "82.5", bodyFat: nil, unit: "kg")
    }

    private func sample(
        _ weight: Double, on date: Date, id: String, syncIdentifier: String
    ) -> HealthKitWeightImportSample {
        HealthKitWeightImportSample(
            weight: weight, date: date,
            sourceMetadata: BodyMetricSourceMetadata(
                vendor: "apple_health", sourceName: "Fixture", sourceBundleId: "fixture.\(id)",
                sampleId: id, quantityType: HKQuantityTypeIdentifier.bodyMass.rawValue
            ).recordingHealthKitContext(["sync_identifier": syncIdentifier, "sync_version": "1"])
        )
    }
}

/// Records what reached Apple Health and whether the app already had the reading by then.
private final class StubHealthCopy: BodyMetricHealthCopying {
    let isAuthorized = true
    private let failure: Error?
    private(set) var recordIds: [String] = []
    private(set) var savedInAppFirst: [Bool] = []

    init(failure: Error?) {
        self.failure = failure
    }

    func saveWeight(_ weight: Double, date: Date, recordId: String) async throws {
        let stored = await CoreDataManager.shared.fetchAllBodyMetrics(for: "weigh-in-reliability")
        savedInAppFirst.append(stored.contains { $0.id == recordId })
        recordIds.append(recordId)
        if let failure { throw failure }
    }

    func saveBodyFatPercentage(_ percentage: Double, date: Date, recordId: String) async throws {
        recordIds.append(recordId)
        if let failure { throw failure }
    }
}
