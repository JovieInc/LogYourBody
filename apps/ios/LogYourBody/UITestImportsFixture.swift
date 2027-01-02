//
// UITestImportsFixture.swift
// LogYourBody
//
#if DEBUG
import SwiftUI

/// Old photos, scans, the lock and Siri's card, each in one state with made-up
/// data and nothing real behind it: `-lybUITestImports scans`.
enum ImportsFixture: String, CaseIterable {
    case photosStart, photosAsk, photosLooking, photosNone, photosOff, photosPick, photosConfirm
    case photosAdding, photosDone, photosPartly
    case report, reportAdding, reportDone, reportUnread, reportReading
    case scans, scansLoading, scansEmpty, scansFailed
    case bodySpecOff, bodySpecOn, bodySpecLooking, bodySpecNew, bodySpecMissing, bodySpecFailed
    case locked, unlockFailed, siri

    static var current: ImportsFixture? {
        UserDefaults.standard.string(forKey: "lybUITestImports").flatMap { ImportsFixture(rawValue: $0) }
    }
}

struct ImportsFixtureView: View {
    let page: ImportsFixture

    private static let report = DexaPDFScan(
        date: "2026-12-15", weight: 182.5, weightUnit: "lb", bodyFatPercentage: 16.2, muscleMass: nil, boneMass: 6.6,
        source: "BodySpec DEXA"
    )

    private static let scans: [ScanNumbers] = [
        ("2026-12-15", 182.5, 16.2), ("2026-09-20", 187.6, 18.9), ("2026-03-08", 193.3, 21.8)
    ].map { day, pounds, bodyFat in
        ScanNumbers(id: day, date: ScanNumbers.day(day), weight: UnitConversion.lbsToKg(pounds), bodyFat: bodyFat)
    }

    var body: some View {
        NavigationStack { content }
            .defaultAppStorage(.standard)
            .environmentObject(AuthManager.shared)
    }

    @ViewBuilder private var content: some View {
        switch page {
        case .photosStart, .photosAsk, .photosNone, .photosOff, .photosPick, .photosConfirm, .photosDone, .photosPartly:
            photos
        case .photosLooking:
            number(64, unit: "%", detail: OldPhotosCopy.foundSoFar(12), button: OldPhotosCopy.stop)
        case .photosAdding:
            number(6, unit: "of 10", detail: OldPhotosCopy.adding, button: OldPhotosCopy.done)
        case .report, .reportAdding, .reportDone, .reportUnread, .reportReading:
            reportPage
        case .scans, .scansLoading, .scansEmpty, .scansFailed:
            BodySpecIntegrationView(store: store)
        case .bodySpecOff, .bodySpecOn, .bodySpecLooking, .bodySpecNew, .bodySpecMissing, .bodySpecFailed:
            HomeV2BodySpecPage(store: store)
        case .locked, .unlockFailed:
            BiometricLockView(isUnlocked: .constant(false), hasAttemptedOnce: page == .unlockFailed, asksOnItsOwn: false)
        case .siri:
            siri
        }
    }

    private func number(_ value: Int, unit: String, detail: String, button: String) -> some View {
        OldPhotosNumberPage(
            number: value, unit: unit, detail: detail, spoken: detail,
            button: SetupAction(title: button, identifier: "fixture_button") {}
        )
    }

    private var photos: some View {
        let picks = Self.picks
        let chosen = Set(picks.enumerated().filter { $0.offset != 2 && $0.offset != 7 }.map(\.element.id))
        let oldest = Calendar.current.date(from: DateComponents(year: 2023, month: 3, day: 9))
        let step: BulkPhotoImportView.Step = switch page {
        case .photosNone: .nothing
        case .photosOff: .off
        case .photosPick, .photosConfirm: .pick
        case .photosDone: .done(OldPhotosResult(added: 10, oldest: oldest))
        case .photosPartly: .done(OldPhotosResult(added: 8, unopened: 2, oldest: oldest))
        default: .start
        }
        let drawer: BulkPhotoImportView.Drawer? = switch page {
        case .photosAsk: .ask
        case .photosConfirm: .confirm
        default: nil
        }
        return BulkPhotoImportView(step: step, drawer: drawer, picks: picks, chosen: chosen)
    }

    private static let picks: [ScannedPhoto] = (0..<12).map { index in
        ScannedPhoto(
            asset: PickedPhotoAsset(identifier: "made-up-\(index)"),
            date: Calendar.current.date(byAdding: .day, value: -index * 40, to: Date()) ?? Date(), confidence: 1,
            metadata: .init(location: nil, cameraType: .unknown, isScreenshot: false, hasBeenEdited: false),
            isManuallyPicked: false,
            original: PickedOriginal(file: URL(fileURLWithPath: "/dev/null"), thumbnail: UIImage(named: "SetupFirstPhoto"))
        )
    }

    private var reportPage: some View {
        let scan = ScanNumbers(Self.report, index: 0)
        let phase: ScanReport.Phase = switch page {
        case .reportAdding: .adding
        case .reportDone: .ended(.added(1, scan))
        case .reportUnread: .failed(.unreadable)
        case .reportReading: .reading
        default: .found
        }
        return BodySpecIntegrationView(store: store)
            .sheet(isPresented: .constant(true)) {
                DexaPDFImportSheet(report: ScanReport(fixed: phase, scans: [Self.report]))
            }
    }

    private var store: ScansStore {
        var fixed = ScansStore.Fixed(scans: Self.scans)
        switch page {
        case .scansLoading: fixed.scans = []; fixed.isLoading = true
        case .scansEmpty, .report, .reportAdding, .reportUnread, .reportReading: fixed.scans = []
        case .scansFailed: fixed.scans = []; fixed.didFail = true
        case .bodySpecOn: fixed.isConnected = true
        case .bodySpecLooking: fixed.isConnected = true; fixed.check = .looking
        case .bodySpecNew: fixed.isConnected = true; fixed.check = .found(1)
        case .bodySpecMissing: fixed.isConnected = true; fixed.check = .missing(1)
        case .bodySpecFailed: fixed.problem = .didNotConnect
        default: break
        }
        return ScansStore(fixed: fixed)
    }

    /// Siri puts the card on its own surface; this one is close to it.
    private var siri: some View {
        let now = Date()
        let time = Calendar.current.date(bySettingHour: 7, minute: 4, second: 0, of: now) ?? now
        let metrics = BodyMetrics(
            id: "made-up", userId: "made-up", date: time, localDate: nil, weight: UnitConversion.lbsToKg(181), weightUnit: "kg",
            bodyFatPercentage: 15.8, bodyFatMethod: nil, muscleMass: nil, boneMass: nil, notes: nil, photoUrl: nil,
            dataSource: BodyMetricSource.manual.rawValue, createdAt: time, updatedAt: time
        )
        return VStack {
            LatestMetricsIntentSnippet(
                summary: BodyMetricLatestSummary(metrics: metrics, dialog: "181.0 pounds"), system: .imperial, now: now
            )
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: SetupLayout.photoRadius, style: .continuous))
            .padding(HomeV2Tokens.Space.row)
            Spacer()
        }
        .preferredColorScheme(.dark)
    }
}
#endif
