import SwiftUI
import UniformTypeIdentifiers

struct DexaPDFFileSelection: Identifiable {
    let id = UUID()
    let url: URL
}

extension Notification.Name {
    static let dexaPDFReceived = Notification.Name("dexaPDFReceived")
}

enum ScanReportCopy {
    static let reading = "Reading your scan"
    static let bodyFat = "Body fat"
    static let weight = "Weight"
    static let lean = "Lean mass"
    static let fat = "Fat mass"
    static let bone = "Bone mass"
    static let onlyNumbers = "Only the numbers are saved, not the PDF."
    static let add = "Add to my timeline"
    static let adding = "Adding"
    static let gotIt = "Got it"
    static let works = "DEXA and InBody reports work."
    static let chooseAnother = "Choose another"
    static let typeNumbers = "Type the numbers"
}

/// One scan report: its numbers, one button to keep them, and where they went.
struct DexaPDFImportSheet: View {
    @State private var report: ScanReport
    @State private var isPicking = false
    @State private var isTyping = false
    @AppStorage(Constants.preferredMeasurementSystemKey) private var measurementSystem = PreferencesView.defaultMeasurementSystem
    @Environment(\.dismiss) private var dismiss

    init(fileURL: URL) {
        self.init(report: ScanReport(file: fileURL))
    }

    init(report: ScanReport) {
        _report = State(initialValue: report)
    }

    private var system: MeasurementSystem { MeasurementSystem.fromStored(rawValue: measurementSystem) }

    var body: some View {
        page
            .task { if report.phase == .reading { await report.read() } }
            .fileImporter(isPresented: $isPicking, allowedContentTypes: [.pdf]) { result in
                switch result {
                case .success(let url): Task { await report.read(url) }
                case .failure: report.fail(.unreadable)
                }
            }
            .sheet(isPresented: $isTyping, onDismiss: { dismiss() }, content: {
                AddEntrySheet(isPresented: $isTyping, isHomeV2LogEntry: true)
                    .environmentObject(AuthManager.shared)
            })
    }

    @ViewBuilder private var page: some View {
        switch report.phase {
        case .reading:
            reading
        case .found, .adding:
            numbers
        case .ended(let end):
            SetupDrawer(
                title: end.title, detail: end.detail(),
                main: SetupAction(title: ScanReportCopy.gotIt, identifier: "dexa_pdf_import_done") { dismiss() }
            )
        case .failed(let failure):
            failed(failure)
        }
    }

    private var reading: some View {
        HomeV2YouPage(
            title: "", leave: .close, leaveIdentifier: "dexa_pdf_import_close_button", placement: .center, backdrop: .drawer
        ) {
            VStack(spacing: HomeV2Tokens.Space.margin) {
                SetupQuestion(title: ScanReportCopy.reading, top: 0)
                SetupReadingBar()
            }
            .padding(.bottom, HomeV2Tokens.Space.dayZeroTop)
        } footer: {
            EmptyView()
        }
        .presentationDetents(ScanReportLayout.detents)
        .drawerHitTargets()
        .presentationDragIndicator(.hidden)
    }

    private var numbers: some View {
        HomeV2YouPage(title: report.title, leave: .close, leaveIdentifier: "dexa_pdf_import_close_button", backdrop: .drawer) {
            if report.numbers.count == 1, let date = report.numbers.first?.date {
                HomeV2DateTile(date: date)
                    .padding(.trailing, HomeV2Tokens.Space.row)
            }
        } content: {
            VStack(alignment: .leading, spacing: 0) {
                if report.numbers.count == 1, let scan = report.numbers.first {
                    rows(scan)
                } else {
                    ForEach(report.numbers) { ScanRow(scan: $0, system: system) }
                }
                Text(ScanReportCopy.onlyNumbers)
                    .scaledSystemFont(size: HomeV2Tokens.TypeSize.secondary, relativeTo: .subheadline)
                    .foregroundStyle(HomeV2Tokens.Colors.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, HomeV2Tokens.Space.inset)
                    .padding(.vertical, HomeV2Tokens.Space.compact)
            }
            .padding(.top, HomeV2Tokens.Space.tight)
        } footer: {
            HomeV2YouFooter(
                main: SetupAction(
                    title: report.phase == .adding ? ScanReportCopy.adding : ScanReportCopy.add,
                    identifier: "dexa_pdf_import_save"
                ) { Task { await report.add() } },
                isBusy: report.phase == .adding
            )
        }
        .interactiveDismissDisabled(report.phase == .adding)
        .presentationDetents(ScanReportLayout.detents)
        .drawerHitTargets()
        .presentationDragIndicator(.hidden)
    }

    @ViewBuilder private func rows(_ scan: ScanNumbers) -> some View {
        if let bodyFat = scan.bodyFat {
            row(ScanReportCopy.bodyFat, ScanText.percent(bodyFat), "%")
        }
        mass(ScanReportCopy.weight, scan.weight)
        mass(ScanReportCopy.lean, scan.lean)
        mass(ScanReportCopy.fat, scan.fat)
        mass(ScanReportCopy.bone, scan.bone)
    }

    @ViewBuilder private func mass(_ title: String, _ kilograms: Double?) -> some View {
        if let kilograms {
            row(title, ScanText.mass(kilograms, system: system), ScanText.unit(system))
        }
    }

    private func row(_ title: String, _ value: String, _ unit: String) -> some View {
        HomeV2YouRowContent(title: title) { HomeV2RowValue(value: value, unit: unit) }
            .accessibilityElement(children: .combine)
    }

    private func failed(_ failure: SetupScanFailure) -> some View {
        OldPhotosWordsPage(
            title: failure.title, detail: failure == .unreadable ? ScanReportCopy.works : failure.detail,
            backdrop: .mirrored(.formSide), leaveIdentifier: "dexa_pdf_import_close_button",
            quiet: SetupAction(title: ScanReportCopy.typeNumbers, identifier: "dexa_pdf_import_type") { isTyping = true },
            main: failure.retriesSameFile
                ? SetupAction(title: SetupCopy.tryAgain, identifier: "dexa_pdf_import_retry") { Task { await report.retry() } }
                : SetupAction(title: ScanReportCopy.chooseAnother, identifier: "dexa_pdf_import_choose") { isPicking = true }
        )
        .presentationDetents([.large])
        .presentationDragIndicator(.hidden)
    }
}

private enum ScanReportLayout {
    /// Tall enough for the numbers, with the page it came from still behind it.
    static let detents: Set<PresentationDetent> = [.fraction(0.66), .large]
}

/// One scan in a list: what it read on the left, lean mass and its day on the right.
struct ScanRow: View {
    let scan: ScanNumbers
    let system: MeasurementSystem

    var body: some View {
        HStack(spacing: HomeV2Tokens.Space.row) {
            headline
            Spacer(minLength: HomeV2Tokens.Space.tight)
            if let lean = scan.lean {
                HomeV2YouValue(text: "\(ScanText.mass(lean, system: system)) \(ScanText.unit(system)) lean")
            }
            if let date = scan.date {
                HomeV2DateTile(date: date)
            }
        }
        .frame(maxWidth: .infinity, minHeight: HomeV2YouLayout.scanRowHeight)
        .padding(.horizontal, HomeV2Tokens.Space.inset)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var headline: some View {
        if let bodyFat = scan.bodyFat {
            value(ScanText.percent(bodyFat), "%")
        } else if let weight = scan.weight {
            value(ScanText.mass(weight, system: system), ScanText.unit(system))
        } else {
            value("Scan", "")
        }
    }

    private func value(_ number: String, _ unit: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: HomeV2Tokens.Space.tight / 2) {
            Text(number).foregroundStyle(HomeV2Tokens.Colors.ink)
            Text(unit).foregroundStyle(HomeV2Tokens.Colors.tertiary)
        }
        .scaledSystemFont(size: HomeV2Tokens.TypeSize.title, relativeTo: .body)
        .monospacedDigit()
    }
}
