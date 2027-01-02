//
// HomeV2ConnectionsPage.swift
// LogYourBody
//
import SwiftUI
import UniformTypeIdentifiers

enum HomeV2ConnectionsCopy {
    static let title = "Connections"
    static let health = "Apple Health"
    static let healthReads = "Weight, body fat, steps"
    static let connect = "Connect"
    static let bringingIn = "Bringing in your readings"
    static let incomplete = "Your history didn’t all come in"
    static let onlyOnIPhone = "Only on iPhone"
    static let decidesTitle = "Apple Health decides what we see"
    static let decidesDetail = "To change it, open Health, tap your picture, then Apps and LogYourBody."
    static let bodySpec = "BodySpec"
    static let noScans = "No scans yet"
    static let report = "Scan report"
    static let reportDetail = "DEXA or InBody PDF"
    static let add = "Add"
    static let photos = "Bring in old photos"
    static let photosDetail = "From your library"
    static let export = "Export"
    static let exportDetail = "A copy of everything"
    static let unreadable = "That file didn’t open. Pick a PDF from DEXA or InBody."

    static func scans(_ count: Int, last: Date?, calendar: Calendar = .current, locale: Locale = .current) -> String {
        guard count > 0 else { return noScans }
        let scans = "\(count) \(count == 1 ? "scan" : "scans")"
        guard let last else { return scans }
        let style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
        return "\(scans), last on \(last.formatted(style.month(.abbreviated).day()))"
    }
}

/// Where Apple Health stands on the Connections page. iOS never says whether
/// reading was allowed, so "on" only means that the app looks.
enum HomeV2HealthState: Equatable {
    case unavailable
    case off
    case asking
    case reading
    case on
    case incomplete
    case didNotOpen

    var detail: String {
        switch self {
        case .unavailable: HomeV2ConnectionsCopy.onlyOnIPhone
        case .incomplete: HomeV2ConnectionsCopy.incomplete
        case .didNotOpen: HomeV2HealthCopy.didNotOpen
        case .off, .asking, .reading, .on: HomeV2ConnectionsCopy.healthReads
        }
    }

    static func start(isAvailable: Bool, isAuthorized: Bool, syncEnabled: Bool) -> HomeV2HealthState {
        guard isAvailable else { return .unavailable }
        return isAuthorized && syncEnabled ? .on : .off
    }
}

@MainActor
@Observable
final class HomeV2ConnectionsStore {
    private(set) var health: HomeV2HealthState
    private(set) var scanText = HomeV2ConnectionsCopy.noScans
    private(set) var offersPhotos = false
    private let connection: HomeV2HealthConnection

    init(health: HomeV2HealthState? = nil, connection: HomeV2HealthConnection = .live) {
        self.connection = connection
        self.health = health ?? Self.currentHealth()
    }

    private static func currentHealth() -> HomeV2HealthState {
        .start(
            isAvailable: HealthKitManager.shared.isHealthKitAvailable,
            isAuthorized: HealthKitManager.shared.isAuthorized,
            syncEnabled: UserDefaults.standard.object(forKey: Constants.healthKitSyncEnabledKey) as? Bool ?? true
        )
    }

    /// Whether the page that says nothing came in should open.
    func connect() async -> Bool {
        guard health != .asking, health != .reading else { return false }
        health = .asking
        switch await connection.connect(onReading: { health = .reading }) {
        case .added:
            health = .on
            return false
        case .nothing:
            health = Self.currentHealth()
            return true
        case .failed:
            health = health == .reading ? .incomplete : .didNotOpen
            return false
        }
    }

    func turnOff() {
        UserDefaults.standard.set(false, forKey: Constants.healthKitSyncEnabledKey)
        health = .off
    }

    func load() async {
        guard let userId = AuthManager.shared.currentUser?.id else { return }
        offersPhotos = BulkProgressPhotoImportPolicy.isUnlocked(
            progressPhotoCount: await BulkProgressPhotoImportPolicy.progressPhotoCount(userId: userId)
        )
        guard Constants.isBodySpecEnabled else { return }
        show(await CoreDataManager.shared.fetchDexaResults(for: userId, limit: 100))
        guard let fetched = try? await AppServicePorts.dexaResultRemoteDataProvider.fetchDexaResults(userId: userId, limit: 100),
              IntegrationStatusPolicy.mayApplyHistory(
                requestedUserId: userId, currentUserId: AuthManager.shared.currentUser?.id, cancelled: Task.isCancelled
              ) else { return }
        CoreDataManager.shared.saveDexaResults(fetched, userId: userId)
        show(fetched)
    }

    private func show(_ results: [DexaResult]) {
        let scans = IntegrationStatusPolicy.bodySpecHistory(results)
        scanText = HomeV2ConnectionsCopy.scans(scans.count, last: scans.first?.acquireTime)
    }
}

/// What feeds the app: Apple Health, scans, old photos, and the way out.
struct HomeV2ConnectionsPage: View {
    @State private var store: HomeV2ConnectionsStore
    @State private var showsEmpty = false
    @State private var showsAccess = false
    @State private var isPickingPDF = false
    @State private var pdf: DexaPDFFileSelection?
    @State private var pdfProblem: String?
    @Environment(\.openURL) private var openURL

    init(store: HomeV2ConnectionsStore? = nil) {
        _store = State(initialValue: store ?? HomeV2ConnectionsStore())
    }

    var body: some View {
        HomeV2YouPage(title: HomeV2ConnectionsCopy.title) {
            VStack(alignment: .leading, spacing: 0) {
                healthRow
                if Constants.isBodySpecEnabled {
                    bodySpecRow
                    reportRow
                }
                if store.offersPhotos { photosRow }
                exportRow
            }
            .padding(.top, HomeV2Tokens.Space.tight)
        }
        .worldClassScreen(.integrations)
        .task { await store.load() }
        .fullScreenCover(isPresented: $showsEmpty) {
            HomeV2HealthEmptyPage(onAdded: { _ in showsEmpty = false })
        }
        .sheet(isPresented: $showsAccess) { access }
        .sheet(item: $pdf, onDismiss: { Task { await store.load() } }, content: { selection in
            DexaPDFImportSheet(fileURL: selection.url)
                .environmentObject(AuthManager.shared)
        })
        .fileImporter(isPresented: $isPickingPDF, allowedContentTypes: [.pdf]) { result in
            switch result {
            case .success(let url): pdf = DexaPDFFileSelection(url: url)
            case .failure: pdfProblem = HomeV2ConnectionsCopy.unreadable
            }
        }
    }

    private var healthRow: some View {
        VStack(alignment: .leading, spacing: 0) {
            HomeV2YouDetailRow(
                title: HomeV2ConnectionsCopy.health, detail: store.health.detail, systemImage: "heart",
                isQuiet: store.health == .unavailable
            ) { healthControl }
            if store.health == .reading { HomeV2ConnectionsProgress() }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("integrations_health_status")
    }

    @ViewBuilder private var healthControl: some View {
        switch store.health {
        case .unavailable:
            EmptyView()
        case .off, .asking:
            HomeV2SmallButton(
                title: HomeV2ConnectionsCopy.connect, isBusy: store.health == .asking, isEnabled: store.health != .asking,
                identifier: "integrations_health_connect", action: connect
            )
            .accessibilityLabel("Connect Apple Health")
        case .incomplete, .didNotOpen:
            HomeV2SmallButton(
                title: HomeV2YouPageCopy.tryAgain, style: .quiet, identifier: "integrations_health_try_again", action: connect
            )
        case .reading, .on:
            HomeV2Switch(
                isOn: Binding(get: { true }, set: { if !$0 { turnOff() } }),
                label: HomeV2ConnectionsCopy.health, identifier: "integrations_health_switch"
            )
        }
    }

    private var access: some View {
        SetupDrawer(
            title: HomeV2ConnectionsCopy.decidesTitle,
            detail: HomeV2ConnectionsCopy.decidesDetail,
            main: SetupAction(title: HomeV2HealthCopy.openHealth, identifier: "health_choices_open") {
                showsAccess = false
                if let url = HomeV2HealthCopy.link { openURL(url) }
            },
            quiet: SetupAction(title: HomeV2YouPageCopy.notNow, identifier: "health_choices_not_now") { showsAccess = false }
        )
    }

    private var bodySpecRow: some View {
        NavigationLink {
            BodySpecIntegrationView()
                .environmentObject(AuthManager.shared)
        } label: {
            HomeV2YouDetailRow(
                title: HomeV2ConnectionsCopy.bodySpec, detail: store.scanText, systemImage: "viewfinder"
            ) { HomeV2YouChevron() }
        }
        .buttonStyle(.plain)
        .homeV2YouRowAccessibility(title: HomeV2ConnectionsCopy.bodySpec, value: store.scanText, note: nil)
        .accessibilityIdentifier("integrations_bodyspec_link")
    }

    private var reportRow: some View {
        HomeV2YouDetailRow(
            title: HomeV2ConnectionsCopy.report, detail: pdfProblem ?? HomeV2ConnectionsCopy.reportDetail, systemImage: "doc.text"
        ) {
            HomeV2SmallButton(title: HomeV2ConnectionsCopy.add, style: .quiet, identifier: "integrations_scan_report_add") {
                pdfProblem = nil
                isPickingPDF = true
            }
            .accessibilityLabel("Add a scan report")
        }
    }

    private var photosRow: some View {
        NavigationLink {
            BulkPhotoImportView()
                .environmentObject(AuthManager.shared)
        } label: {
            HomeV2YouDetailRow(
                title: HomeV2ConnectionsCopy.photos, detail: HomeV2ConnectionsCopy.photosDetail, systemImage: "photo.on.rectangle"
            ) { HomeV2YouChevron() }
        }
        .buttonStyle(.plain)
        .homeV2YouRowAccessibility(title: HomeV2ConnectionsCopy.photos, value: HomeV2ConnectionsCopy.photosDetail, note: nil)
        .accessibilityIdentifier("integrations_bulk_photo_import_link")
    }

    private var exportRow: some View {
        NavigationLink {
            ExportDataView()
                .environmentObject(AuthManager.shared)
        } label: {
            HomeV2YouDetailRow(
                title: HomeV2ConnectionsCopy.export, detail: HomeV2ConnectionsCopy.exportDetail,
                systemImage: "square.and.arrow.down"
            ) { HomeV2YouChevron() }
        }
        .buttonStyle(.plain)
        .homeV2YouRowAccessibility(title: HomeV2ConnectionsCopy.export, value: HomeV2ConnectionsCopy.exportDetail, note: nil)
        .accessibilityIdentifier("integrations_export_link")
    }

    private func connect() {
        Task { showsEmpty = await store.connect() }
    }

    /// The app stops looking, and says where the rest of the choice is.
    private func turnOff() {
        store.turnOff()
        showsAccess = true
    }
}

/// A thin moving bar and what is coming in, under the Apple Health row.
private struct HomeV2ConnectionsProgress: View {
    var body: some View {
        VStack(alignment: .leading, spacing: HomeV2Tokens.Space.tight) {
            SetupReadingBar()
            Text(HomeV2ConnectionsCopy.bringingIn)
                .scaledSystemFont(size: HomeV2Tokens.TypeSize.caption, relativeTo: .footnote)
                .foregroundStyle(HomeV2Tokens.Colors.tertiary)
        }
        .padding(.leading, HomeV2Tokens.Space.inset + HomeV2Tokens.Space.margin + HomeV2Tokens.Space.row)
        .padding(.trailing, HomeV2Tokens.Space.inset)
        .padding(.bottom, HomeV2Tokens.Space.compact)
        .accessibilityElement(children: .combine)
    }
}
