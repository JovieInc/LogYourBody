//
// RealtimeSyncManager.swift
// LogYourBody
//
import Foundation
import Combine
import Network
import UIKit

/// Optimized sync manager with real-time capabilities and battery efficiency
@MainActor
class RealtimeSyncManager: ObservableObject {
    static let shared = RealtimeSyncManager()

    // MARK: - Published Properties
    @Published var isSyncing = false
    @Published var lastSyncDate: Date?
    @Published var syncStatus: SyncStatus = .idle
    @Published var pendingSyncCount = 0
    @Published var unsyncedBodyCount = 0
    @Published var unsyncedDailyCount = 0
    @Published var unsyncedProfileCount = 0
    @Published var unsyncedGlp1Count = 0
    @Published var unsyncedDexaCount = 0
    @Published var isOnline = true

    @Published var realtimeConnected = false
    @Published var error: String?

    // MARK: - Private Properties
    nonisolated let coreDataManager: CoreDataManager
    nonisolated let authManager: AuthManager
    nonisolated let productAPIClient: ProductAPIClient
    let userDefaults: UserDefaults
    let analyticsService: AnalyticsService
    let networkMonitor: NWPathMonitor

    #if DEBUG
    private var usesOfflineUITestFixture = false

    func applyOfflineUITestFixture() {
        usesOfflineUITestFixture = true
        networkMonitor.cancel()
        isOnline = false
        syncStatus = .offline
        pendingSyncCount = 0
    }
    #endif

    func handleNetworkPathUpdate(isOnline: Bool) {
        // A queued path callback can outlive monitor cancellation.
        #if DEBUG
        guard !usesOfflineUITestFixture else { return }
        #endif
        let wasOffline = !self.isOnline
        self.isOnline = Self.online(isOnline)
        if self.isOnline {
            syncStatus = .idle
            if wasOffline { syncAll() }
        } else {
            syncStatus = .offline
            disconnectRealtime()
        }
    }

    var syncTimer: Timer?
    var cancellables = Set<AnyCancellable>()
    var syncQueue = DispatchQueue(label: "com.logyourbody.sync", qos: .background)
    var pendingOperations: [SyncOperation] = []
    var isProcessingQueue = false
    var pendingCountTask: Task<Void, Never>?

    lazy var datedOutcomeStore = DatedOutcomeStore(
        context: coreDataManager.persistentContainer.newBackgroundContext(),
        currentOwner: { [weak self] in self?.authManager.captureRequestSession()?.subject },
        enabled: { AppServicePorts.analyticsTracker.isFeatureEnabled(flagKey: DatedOutcomeStore.featureGate) },
        didSave: { [weak self] _ in
            self?.updatePendingSyncCount()
            self?.syncAll()
        }
    )

    func pendingDatedOutcomeCount() async throws -> Int {
        guard AppServicePorts.analyticsTracker.isFeatureEnabled(flagKey: DatedOutcomeStore.featureGate) else { return 0 }
        guard let owner = authManager.captureAccountSession() else { throw DatedOutcomeError.unauthenticated }
        return try await datedOutcomeStore.pendingCountForPresentation { self.authManager.ownsAccountSession(owner) }
    }

    // Battery optimization settings
    var syncInterval: TimeInterval = 300 // 5 minutes default
    var lastSyncAttempt: Date?
    var consecutiveFailures = 0
    let maxConsecutiveFailures = 3

    // WebSocket for real-time (when available)
    var webSocketTask: URLSessionWebSocketTask?
    var webSocketPingTimer: Timer?

    enum SyncStatus: Equatable {
        case idle
        case syncing
        case success
        case error(String)
        case offline
    }

    struct SyncOperation: Codable, Sendable {
        let id: String
        let userId: String?
        let type: OperationType
        let data: Data
        let tableName: String
        let timestamp: Date
        var retryCount: Int = 0
        var queueID: UUID? = UUID()

        func matchesQueuedChange(_ other: SyncOperation) -> Bool {
            queueID == other.queueID && id == other.id && userId == other.userId &&
                type == other.type && data == other.data && tableName == other.tableName &&
                timestamp == other.timestamp
        }

        enum OperationType: String, Codable, Sendable {
            case insert, update, delete
        }
    }

    // MARK: - Initialization
    init() {
        coreDataManager = CoreDataManager.shared
        authManager = AuthManager.shared
        productAPIClient = ProductAPIClient.shared
        userDefaults = .standard
        analyticsService = .shared
        networkMonitor = NWPathMonitor()

        setupNetworkMonitoring()
        setupAuthListener()
        observeAppLifecycle()
        loadPendingOperations()
    }

    init(
        coreDataManager: CoreDataManager,
        authManager: AuthManager,
        productAPIClient: ProductAPIClient,
        networkMonitor: NWPathMonitor = NWPathMonitor(),
        userDefaults: UserDefaults = .standard,
        analyticsService: AnalyticsService = .shared
    ) {
        self.coreDataManager = coreDataManager
        self.authManager = authManager
        self.productAPIClient = productAPIClient
        self.networkMonitor = networkMonitor
        self.userDefaults = userDefaults
        self.analyticsService = analyticsService
    }

    /// Paid UI fixtures force offline before the first snapshot. A satisfied
    /// path must not replace that, or an empty Stats launch classifies as no-data.
    static func online(
        _ pathSatisfied: Bool,
        _ arguments: [String] = ProcessInfo.processInfo.arguments
    ) -> Bool {
        guard pathSatisfied else { return false }
        let fixtureForcesOffline = offlineUITestFixtures.contains { arguments.contains($0) }
        return !fixtureForcesOffline
    }

    static let offlineUITestFixtures = [
        "-lybUITestPaidMVPFixture",
        "-lybUITestWeightLoggerMVPFixture",
        "-lybUITestPaywallFixture",
        "-lybUITestPaywallPlansFixture",
        "-lybUITestFullDashboardFixture",
        "-lybUITestPhotoTimelineHUDFixture",
        "-lybUITestBodyScoreOnboardingFixture",
        "-lybUITestBodyScoreFirstPhotoFixture",
        "-lybUITestDailyReminderPromptFixture"
    ]
}

extension PendingBodyMetricSyncItem {
    var shouldSkipBodyMetricUpsert: Bool {
        isEmptyPhotoPlaceholder ||
            (
                CoreDataManager.isPhotoUploadPlaceholderSyncStatus(syncStatus) &&
                    Self.isBlank(photoUrl)
            )
    }

    var isStaleEmptyPhotoPlaceholder: Bool {
        isEmptyPhotoPlaceholder && !CoreDataManager.isPhotoUploadPlaceholderSyncStatus(syncStatus)
    }

    var isEmptyPhotoPlaceholder: Bool {
        BodyMetricSource.normalizedRawValue(dataSource) == BodyMetricSource.photo.rawValue &&
            weight <= 0 &&
            waistCircumference <= 0 &&
            hipCircumference <= 0 &&
            bodyFatPercentage <= 0 &&
            muscleMass <= 0 &&
            boneMass <= 0 &&
            Self.isBlank(photoUrl) &&
            Self.isBlank(notes) &&
            Self.isBlank(sourceMetadataJSON)
    }

    static func isBlank(_ value: String?) -> Bool {
        value?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true
    }
}

enum PendingSyncError: LocalizedError {
    case failedOperations

    var errorDescription: String? {
        switch self {
        case .failedOperations:
            return "Some operations need to be retried"
        }
    }
}

// MARK: - Errors
enum SyncError: LocalizedError {
    case noAuthSession
    case networkError
    case serverError(String)
    case tokenGenerationFailed

    var errorDescription: String? {
        switch self {
        case .noAuthSession:
            return "No active session"
        case .networkError:
            return "Network connection error"
        case .serverError(let message):
            return message
        case .tokenGenerationFailed:
            return "Failed to generate authentication token"
        }
    }
}

// MARK: - Array Extension
extension Array {
    func chunked(into size: Int) -> [[Element]] {
        guard size > 0 else {
            return isEmpty ? [] : [self]
        }

        return stride(from: 0, to: count, by: size).map {
            Array(self[$0 ..< Swift.min($0 + size, count)])
        }
    }
}
