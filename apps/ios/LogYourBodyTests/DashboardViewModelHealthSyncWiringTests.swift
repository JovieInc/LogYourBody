//
// HealthSyncPipelineTests.swift
// LogYourBodyTests
//
import XCTest
import AVFoundation
import CoreData
import HealthKit
import RevenueCat
import SwiftUI
import UIKit
@testable import LogYourBody


@MainActor
final class DashboardViewModelHealthSyncWiringTests: XCTestCase {
    func testNewestRefreshPreservesLoadedHistoryAndIncludesNewMeasurement() async throws {
        let userId = "dashboard_history_\(UUID().uuidString)"
        let authManager = AuthManager()
        authManager.currentUser = LocalUser(
            id: userId, email: "history@example.com", name: "History",
            avatarUrl: nil, profile: nil, onboardingCompleted: true
        )
        let viewModel = DashboardViewModel(healthSyncCoordinator: MockHealthSyncCoordinator())
        let now = Date()
        for index in 0..<5 {
            try await saveHistoryMetric(userId: userId, index: index,
                                        date: now.addingTimeInterval(Double(index) * 86_400))
        }
        await viewModel.loadData(authManager: authManager, selectedIndex: 0)
        XCTAssertEqual(viewModel.bodyMetrics.count, 5)
        try await saveHistoryMetric(userId: userId, index: 5,
                                    date: now.addingTimeInterval(5 * 86_400))

        await viewModel.loadData(authManager: authManager, loadOnlyNewest: true, selectedIndex: 0)

        XCTAssertEqual(viewModel.bodyMetrics.count, 6, "A refresh must not collapse loaded history")
        XCTAssertEqual(viewModel.sortedBodyMetricsAscending.count, 6)
        XCTAssertEqual(viewModel.bodyMetrics.first?.id, "\(userId)_5")
        XCTAssertEqual(viewModel.sortedBodyMetricsAscending.first?.id, "\(userId)_0")
    }

    func testNewestRefreshReconcilesDeletionAndUserChange() async throws {
        let userId = "dashboard_reconcile_\(UUID().uuidString)"
        let authManager = AuthManager()
        authManager.currentUser = LocalUser(
            id: userId, email: "history@example.com", name: "History",
            avatarUrl: nil, profile: nil, onboardingCompleted: true
        )
        let viewModel = DashboardViewModel(healthSyncCoordinator: MockHealthSyncCoordinator())
        for index in 0..<3 {
            try await saveHistoryMetric(userId: userId, index: index,
                                        date: Date().addingTimeInterval(Double(index) * 86_400))
        }
        await viewModel.loadData(authManager: authManager, selectedIndex: 0)
        let deleted = await CoreDataManager.shared.markBodyMetricDeleted(id: "\(userId)_0", userId: userId)
        XCTAssertTrue(deleted)
        await viewModel.loadData(authManager: authManager, loadOnlyNewest: true, selectedIndex: 0)
        XCTAssertEqual(Set(viewModel.bodyMetrics.map(\.id)), Set(["\(userId)_1", "\(userId)_2"]))

        let otherId = "dashboard_other_\(UUID().uuidString)"
        try await saveHistoryMetric(userId: otherId, index: 0, date: Date())
        authManager.currentUser = LocalUser(
            id: otherId, email: "other@example.com", name: "Other",
            avatarUrl: nil, profile: nil, onboardingCompleted: true
        )
        await viewModel.loadData(authManager: authManager, loadOnlyNewest: true, selectedIndex: 0)
        XCTAssertEqual(viewModel.bodyMetrics.map(\.id), ["\(otherId)_0"])
        XCTAssertEqual(viewModel.sortedBodyMetricsAscending.map(\.userId), [otherId])
    }

    func testSuspendedFirstPaintCannotOverwriteCompletedHistory() async throws {
        let userId = "dashboard_overlap_\(UUID().uuidString)"
        let authManager = AuthManager()
        authManager.currentUser = LocalUser(
            id: userId, email: "overlap@example.com", name: "Overlap",
            avatarUrl: nil, profile: nil, onboardingCompleted: true
        )
        for index in 0..<3 {
            try await saveHistoryMetric(userId: userId, index: index,
                                        date: Date().addingTimeInterval(Double(index) * 86_400))
        }
        let fetchStarted = expectation(description: "First-paint fetch suspended")
        var pendingFetch: CheckedContinuation<BodyMetrics?, Never>?
        let viewModel = DashboardViewModel(
            healthSyncCoordinator: MockHealthSyncCoordinator(),
            latestMetricLoader: { _ in
                await withCheckedContinuation { continuation in
                    pendingFetch = continuation
                    fetchStarted.fulfill()
                }
            }
        )
        let initialLoad = Task {
            await viewModel.loadData(authManager: authManager, loadOnlyNewest: true, selectedIndex: 0)
        }
        await fulfillment(of: [fetchStarted], timeout: 3)
        await viewModel.loadData(authManager: authManager, selectedIndex: 0)
        pendingFetch?.resume(returning: viewModel.bodyMetrics.first)
        await initialLoad.value
        XCTAssertEqual(viewModel.bodyMetrics.count, 3)
        XCTAssertEqual(viewModel.sortedBodyMetricsAscending.count, 3)
    }

    func testDashboardHistorySnapshotScopesOwnerOrdersDatesAndCarriesExcludedRows() async throws {
        let userId = "dashboard_snapshot_\(UUID().uuidString)"
        let otherId = "dashboard_snapshot_other_\(UUID().uuidString)"
        let now = Date()
        for index in 0..<3 {
            try await saveHistoryMetric(userId: userId, index: index,
                                        date: now.addingTimeInterval(Double(index) * 86_400))
        }
        try await saveHistoryMetric(userId: otherId, index: 9,
                                    date: now.addingTimeInterval(9 * 86_400))
        let excluded = BodyMetrics(
            id: "\(userId)_excluded", userId: userId,
            date: now.addingTimeInterval(-86_400),
            weight: 90, weightUnit: "kg", bodyFatPercentage: nil, bodyFatMethod: nil,
            muscleMass: nil, boneMass: nil, notes: nil, photoUrl: nil,
            dataSource: "manual", isExcluded: true, createdAt: now, updatedAt: now
        )
        try await CoreDataManager.shared.saveBodyMetricsAndWait(
            excluded, userId: userId, markAsSynced: true
        )
        let deleted = await CoreDataManager.shared.markBodyMetricDeleted(
            id: "\(userId)_1", userId: userId
        )
        XCTAssertTrue(deleted)

        let snapshot = await CoreDataManager.shared.fetchDashboardBodyMetricHistory(for: userId)

        XCTAssertEqual(snapshot.descending.map(\.id), ["\(userId)_2", "\(userId)_0", "\(userId)_excluded"])
        XCTAssertEqual(snapshot.ascending.map(\.id), ["\(userId)_excluded", "\(userId)_0", "\(userId)_2"])
        XCTAssertEqual(snapshot.descending.first { $0.id == "\(userId)_excluded" }?.isExcluded, true)
        XCTAssertTrue(snapshot.descending.allSatisfy { $0.userId == userId })
    }

    private func saveHistoryMetric(userId: String, index: Int, date: Date) async throws {
        let metric = BodyMetrics(
            id: "\(userId)_\(index)", userId: userId, date: date,
            weight: 82 + Double(index), weightUnit: "kg", bodyFatPercentage: 16,
            bodyFatMethod: "manual", muscleMass: nil, boneMass: nil,
            notes: nil, photoUrl: nil, dataSource: "manual", createdAt: date, updatedAt: date
        )
        try await CoreDataManager.shared.saveBodyMetricsAndWait(metric, userId: userId, markAsSynced: true)
    }

    func testCanInitializeWithMockHealthSyncCoordinator() {
        let viewModel = DashboardViewModel(
            healthKitManager: HealthKitManager.shared,
            healthSyncCoordinator: MockHealthSyncCoordinator()
        )

        XCTAssertNotNil(viewModel)
    }

    func testRefreshSkipsHealthKitSyncWhenDeniedAndKeepsLocalMetrics() async throws {
        let userId = "dashboard_healthkit_denied_\(UUID().uuidString)"
        let user = LocalUser(
            id: userId,
            email: "hk_denied@example.com",
            name: "HealthKit Denied",
            avatarUrl: nil,
            profile: nil,
            onboardingCompleted: true
        )
        let authManager = AuthManager()
        authManager.currentUser = user
        authManager.authSession = .localFixture(
            subject: userId,
            email: "hk_denied@example.com",
            name: "HealthKit Denied"
        )

        let localMetric = BodyMetrics(
            id: UUID().uuidString,
            userId: userId,
            date: Date(),
            weight: 82.1,
            weightUnit: "kg",
            bodyFatPercentage: nil,
            bodyFatMethod: nil,
            muscleMass: nil,
            boneMass: nil,
            notes: "manual still works",
            photoUrl: nil,
            dataSource: BodyMetricSource.manual.rawValue,
            sourceMetadata: nil,
            createdAt: Date(),
            updatedAt: Date()
        )
        CoreDataManager.shared.saveBodyMetrics(localMetric, userId: userId, markAsSynced: false)

        let healthKitManager = HealthKitManager.shared
        healthKitManager.isAuthorized = false
        let mockCoordinator = MockHealthSyncCoordinator()
        let viewModel = DashboardViewModel(
            healthKitManager: healthKitManager,
            healthSyncCoordinator: mockCoordinator
        )

        await viewModel.refreshData(
            authManager: authManager,
            realtimeSyncManager: RealtimeSyncManager.shared
        )

        XCTAssertFalse(mockCoordinator.didCallSyncWeightFromHealthKit)
        XCTAssertTrue(viewModel.hasLoadedInitialData)
        XCTAssertEqual(viewModel.bodyMetrics.first?.id, localMetric.id)
        XCTAssertEqual(viewModel.bodyMetrics.first?.dataSource, "manual")
    }


    private final class RecordingErrorVendor: ErrorTrackingVendor {
        private(set) var capturedErrors: [Error] = []

        func start() {}
        func setTag(value: String, key: String) {}
        func setUser(id: String) {}
        func setExtra(value: String, key: String) {}
        func capture(error: Error) { capturedErrors.append(error) }
        func addBreadcrumb(
            level: ErrorTrackingService.BreadcrumbLevel, category: String,
            message: String, data: [String: String]?
        ) {}
    }

    private func stepReadFixture() throws -> (AuthManager, RecordingErrorVendor, ErrorReporter) {
        let userId = "dashboard_locked_\(UUID().uuidString)"
        let authManager = AuthManager()
        authManager.currentUser = LocalUser(
            id: userId, email: "locked@example.com", name: "Locked",
            avatarUrl: nil, profile: nil, onboardingCompleted: true
        )
        authManager.authSession = .localFixture(
            subject: userId, email: "locked@example.com", name: "Locked"
        )
        let vendor = RecordingErrorVendor()
        let reporter = ErrorReporter(errorTracking: ErrorTrackingService(vendor: vendor))
        return (authManager, vendor, reporter)
    }

    func testLockedStepReadWritesNothingAndReportsNothing() async throws {
        let (authManager, vendor, reporter) = try stepReadFixture()
        var writes: [DailyMetrics] = []
        let locked = NSError(
            domain: HKErrorDomain, code: HKError.Code.errorDatabaseInaccessible.rawValue
        )
        let viewModel = DashboardViewModel(
            healthSyncCoordinator: MockHealthSyncCoordinator(),
            todayStepCountLoader: { throw locked },
            dailyStepLoader: { _, _ in nil },
            dailyStepWriter: { metrics, _ in writes.append(metrics) },
            errorReporter: reporter
        )

        await viewModel.syncStepsFromHealthKit(
            authManager: authManager, realtimeSyncManager: RealtimeSyncManager.shared
        )

        XCTAssertTrue(writes.isEmpty, "A locked read must not persist a partial count")
        XCTAssertNil(viewModel.dailyMetrics)
        XCTAssertTrue(vendor.capturedErrors.isEmpty, "A locked read is an expected pause, not an error")
    }

    func testLockedStepReadRecoversOnNextForegroundSyncAfterUnlock() async throws {
        let (authManager, vendor, reporter) = try stepReadFixture()
        let locked = NSError(
            domain: HKErrorDomain, code: HKError.Code.errorDatabaseInaccessible.rawValue
        )
        var isDeviceLocked = true
        var readCount = 0
        var writes: [DailyMetrics] = []
        let viewModel = DashboardViewModel(
            healthSyncCoordinator: MockHealthSyncCoordinator(),
            todayStepCountLoader: {
                readCount += 1
                if isDeviceLocked { throw locked }
                return 12_345
            },
            dailyStepLoader: { _, _ in nil },
            dailyStepWriter: { metrics, _ in writes.append(metrics) },
            errorReporter: reporter
        )

        await viewModel.syncStepsFromHealthKit(
            authManager: authManager, realtimeSyncManager: RealtimeSyncManager.shared
        )

        XCTAssertEqual(readCount, 1)
        XCTAssertTrue(writes.isEmpty, "The locked attempt must not write a partial count")
        XCTAssertNil(viewModel.dailyMetrics)
        XCTAssertTrue(vendor.capturedErrors.isEmpty, "A locked read is an expected pause")

        isDeviceLocked = false
        await viewModel.syncStepsFromHealthKit(
            authManager: authManager, realtimeSyncManager: RealtimeSyncManager.shared
        )

        XCTAssertEqual(readCount, 2, "The next foreground sync must retry the HealthKit read")
        XCTAssertEqual(writes.map(\.steps), [12_345])
        XCTAssertEqual(viewModel.dailyMetrics?.steps, 12_345)
        XCTAssertTrue(vendor.capturedErrors.isEmpty)
    }

    func testOtherStepReadFailuresStillReport() async throws {
        let (authManager, vendor, reporter) = try stepReadFixture()
        let failure = NSError(domain: HKErrorDomain, code: HKError.Code.errorNoData.rawValue)
        let viewModel = DashboardViewModel(
            healthSyncCoordinator: MockHealthSyncCoordinator(),
            todayStepCountLoader: { throw failure },
            dailyStepLoader: { _, _ in nil },
            dailyStepWriter: { _, _ in },
            errorReporter: reporter
        )

        await viewModel.syncStepsFromHealthKit(
            authManager: authManager, realtimeSyncManager: RealtimeSyncManager.shared
        )

        XCTAssertEqual(vendor.capturedErrors.count, 1)
    }
}
