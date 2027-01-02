//
// UITestYourPageFixture.swift
// LogYourBody
//
#if DEBUG
import SwiftUI

/// One page behind Your page, in one state, with made-up data and no account,
/// Health or network behind it: `-lybUITestYourPage devices`.
enum YourPageFixture: String, CaseIterable {
    case you, offline, unsaved, photoSaving, photoFailed, restoring, restoreNothing, logOut
    case name, birthday, height, range
    case goals, goalsEmpty, goal, goalRange
    case connections, connectionsOn, connectionsReading, connectionsIncomplete, connectionsPad
    case export, exportMaking, exportFailed, exportReady
    case delete, deleteWord, deleteLast, deleting, deleteFailed
    case devices, devicesAlone, devicesLoading, devicesFailed
    case legal, document, documentFailed
    case report, plan

    static var current: YourPageFixture? {
        UserDefaults.standard.string(forKey: "lybUITestYourPage").flatMap { YourPageFixture(rawValue: $0) }
    }
}

struct YourPageFixtureView: View {
    let page: YourPageFixture

    private struct Refused: Error {}

    private static let counts = LoggedCounts(days: 214, photos: 38)
    private static let today = HomeV2GoalToday(weightKilograms: 82.1, bodyFat: 15.5, ffmi: 21.9)

    var body: some View {
        NavigationStack {
            content
                .navigationDestination(for: HomeV2YouRoute.self) { HomeV2YouDestination(route: $0) }
        }
        .environmentObject(AuthManager.shared)
        .environmentObject(BugReportManager.shared)
        .environmentObject(SubscriptionManager.shared)
    }

    @ViewBuilder private var content: some View {
        switch page {
        case .you, .offline, .unsaved, .photoSaving, .photoFailed, .restoring, .restoreNothing, .logOut, .birthday, .range:
            you
        case .name:
            HomeV2YouNamePage(name: "Alex Moreno") { _ in }
        case .height:
            HomeV2YouHeightPage(centimeters: 177.8, unit: .inches) { _ in }
        case .goals, .goalsEmpty, .goal, .goalRange:
            goals
        case .connections, .connectionsOn, .connectionsReading, .connectionsIncomplete, .connectionsPad:
            HomeV2ConnectionsPage(store: HomeV2ConnectionsStore(health: health))
        case .export, .exportMaking, .exportFailed, .exportReady:
            ExportDataView(store: export)
        case .delete, .deleteWord, .deleteLast, .deleting, .deleteFailed:
            delete
        case .devices, .devicesAlone, .devicesLoading, .devicesFailed:
            SecuritySessionsView(store: devices)
        case .legal:
            HomeV2YouLegalPage()
        case .document:
            LegalDocumentView(documentType: .privacy)
        case .documentFailed:
            LegalDocumentView(documentType: .privacy, content: .some(nil))
        case .report:
            BugReportPromptSheet(leave: .back)
        case .plan:
            HomeV2YouPlanPage(facts: HomeV2YouPlanFacts(
                period: "Yearly", name: "Pro", renewal: "Renews Dec 23, 2027", price: "$69.99 a year"
            ))
        }
    }

    private var you: some View {
        var notes = HomeV2YouNotes()
        if page == .offline { notes.set(.savedOnDevice, for: .row(.height)) }
        if page == .unsaved { notes.set(.notSaved("5′ 11″"), for: .row(.height)) }
        let drawer: HomeV2YouDrawer? = switch page {
        case .photoFailed: .photoFailed
        case .restoreNothing: .restore(.nothingToRestore)
        case .logOut: .logOut
        case .birthday: .birthday
        case .range: .range
        default: nil
        }
        return HomeV2YouView(
            store: HomeV2YouStore(fixed: Self.snapshot), notes: notes, drawer: drawer,
            isUploadingPhoto: page == .photoSaving, isRestoring: page == .restoring
        )
    }

    @ViewBuilder private var goals: some View {
        switch page {
        case .goal, .goalRange:
            HomeV2GoalPage(
                kind: .weight, system: .imperial, today: Self.today,
                current: { _ in page == .goal ? 175 : nil }, onSave: { _, _ in }, onRemove: { _ in }
            )
        default:
            HomeV2YouGoalsPage(today: Self.today)
                .defaultAppStorage(goalDefaults)
        }
    }

    /// Goals of their own, so a picture never touches the ones in the app.
    private var goalDefaults: UserDefaults {
        let suite = "lyb.fixture.your-page.\(page.rawValue)"
        guard let defaults = UserDefaults(suiteName: suite) else { return .standard }
        defaults.removePersistentDomain(forName: suite)
        defaults.set(MeasurementSystem.imperial.rawValue, forKey: Constants.preferredMeasurementSystemKey)
        if page == .goals {
            defaults.set(UnitConversion.lbsToKg(175), forKey: Constants.goalWeightKilogramsKey)
            defaults.set(13.0, forKey: Constants.goalBodyFatPercentageKey)
        }
        return defaults
    }

    private var health: HomeV2HealthState {
        switch page {
        case .connectionsOn: .on
        case .connectionsReading: .reading
        case .connectionsIncomplete: .incomplete
        case .connectionsPad: .unavailable
        default: .off
        }
    }

    private var export: ExportStore {
        let fails = page == .exportFailed
        return ExportStore(
            counts: Self.counts,
            file: page == .exportReady
                ? ExportFile(url: URL(fileURLWithPath: "/dev/null"), counts: Self.counts, bytes: 86_000_000) : nil,
            work: { _, _ in
                if !fails { try await Task.sleep(for: .seconds(120)) }
                throw Refused()
            }
        )
    }

    private var delete: some View {
        let step: DeleteAccountView.Step = switch page {
        case .deleteLast: .lastCheck
        case .deleting: .deleting
        case .deleteFailed: .failed
        default: .asking
        }
        let typed = switch page {
        case .delete: ""
        case .deleteWord: "delete"
        default: "DELETE"
        }
        return DeleteAccountView(step: step, counts: Self.counts, typed: typed)
    }

    private var devices: DevicesStore {
        let page = page
        return DevicesStore(load: {
            switch page {
            case .devicesLoading: try await Task.sleep(for: .seconds(120))
            case .devicesFailed: throw Refused()
            default: break
            }
            let here = Self.session("iPhone 17 Pro", daysAgo: 0, isCurrent: true)
            return SignedInDevices(
                sessions: page == .devices ? [here, Self.session("iPad Air", daysAgo: 1, isCurrent: false)] : [here],
                isComplete: true
            )
        }, signOut: { _ in })
    }

    private static func session(_ name: String, daysAgo: Double, isCurrent: Bool) -> SessionInfo {
        let date = Date().addingTimeInterval(-daysAgo * 86_400)
        return SessionInfo(
            id: name, deviceName: name, deviceType: "iPhone", location: "", ipAddress: "",
            lastActiveAt: date, createdAt: date, isCurrentSession: isCurrent
        )
    }

    private static let snapshot = HomeV2YouSnapshot(
        userId: nil, name: "Alex Moreno", email: "alex@example.com", avatarURL: nil,
        dateOfBirth: Date(timeIntervalSince1970: 768_009_600), heightCentimeters: 177.8, healthyRange: .male,
        isSubscribed: true, isTrial: false, willRenew: true, expiration: Date(timeIntervalSince1970: 1_829_563_200),
        reminderEnabled: true, reminderTime: "07:00", reminderDate: Date(timeIntervalSince1970: 54_000),
        notificationsDenied: false, healthAuthorized: true, bodySpecConnected: false
    )
}
#endif
