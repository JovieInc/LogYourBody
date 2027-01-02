import SwiftUI

/// Every scan: the newest body fat, where it has gone since the first, and each
/// scan under it.
struct BodySpecIntegrationView: View {
    @State private var store: ScansStore
    @State private var isPicking = false
    @State private var showsBodySpec = false
    @AppStorage(Constants.preferredMeasurementSystemKey) private var measurementSystem = PreferencesView.defaultMeasurementSystem

    init(store: ScansStore? = nil) {
        _store = State(initialValue: store ?? ScansStore())
    }

    private var system: MeasurementSystem { MeasurementSystem.fromStored(rawValue: measurementSystem) }
    private var isEmpty: Bool { store.hasLoaded && store.scans.isEmpty && !store.didFail }

    var body: some View {
        HomeV2YouPage(title: ScansCopy.title, placement: store.scans.isEmpty && store.hasLoaded ? .center : .top) {
            addControl
        } content: {
            content
        } footer: {
            if isEmpty { emptyFooter }
        }
        .task(id: AuthManager.shared.captureAccountSession()) { await store.start() }
        .navigationDestination(isPresented: $showsBodySpec) { HomeV2BodySpecPage(store: store) }
        .scanPDFPicker(isPresented: $isPicking, onClose: reload)
    }

    @ViewBuilder private var content: some View {
        if store.didFail {
            HomeV2YouProblem(
                title: ScansCopy.failedTitle, detail: ScansCopy.failedDetail, identifier: "scans_try_again", action: reload
            )
        } else if isEmpty {
            SetupQuestion(
                title: ScansCopy.emptyTitle,
                detail: store.isConfigured ? ScansCopy.emptyDetail : ScansCopy.emptyDetailPDFOnly, top: 0
            )
            .padding(.bottom, HomeV2Tokens.Space.dayZeroTop)
            .accessibilityIdentifier("scans_empty")
        } else if store.scans.isEmpty {
            ScansBones()
        } else {
            list
        }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let newest = store.scans.first(where: { $0.bodyFat != nil })?.bodyFat {
                HomeV2BigNumber(
                    value: ScanText.percent(newest), unit: "%",
                    spokenValue: "\(ScanText.percent(newest)) percent body fat in your newest scan"
                )
                .padding(.horizontal, HomeV2Tokens.Space.inset)
                if let change = ScansCopy.change(store.scans) {
                    Text(change)
                        .scaledSystemFont(size: HomeV2Tokens.TypeSize.body, relativeTo: .body)
                        .foregroundStyle(HomeV2Tokens.Colors.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, HomeV2Tokens.Space.inset)
                }
                if !store.trend.segments.isEmpty {
                    HomeV2TrendLine(
                        model: store.trend, accent: HomeV2Tokens.Metric.bodyFat,
                        accessibilityLabel: "Body fat from your scans", accessibilityValue: ScansCopy.change(store.scans) ?? ""
                    )
                    .padding(.top, HomeV2Tokens.Space.margin)
                }
            }
            VStack(spacing: 0) {
                ForEach(store.scans) { ScanRow(scan: $0, system: system) }
            }
            .padding(.top, HomeV2Tokens.Space.row)
        }
        .padding(.top, HomeV2Tokens.Space.tight)
        .padding(.bottom, HomeV2Tokens.Space.margin)
        .accessibilityIdentifier("scans_list")
    }

    /// Plus adds a PDF, and leads to BodySpec where the app can connect to it.
    @ViewBuilder private var addControl: some View {
        if store.isConfigured {
            Menu {
                Button(ScansCopy.addPDF, systemImage: "doc.badge.plus", action: pickPDF)
                    .accessibilityIdentifier("body_spec_pdf_import")
                Button(ScansCopy.bodySpec, systemImage: "viewfinder") { showsBodySpec = true }
                    .accessibilityIdentifier("scans_body_spec")
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: HomeV2Tokens.Header.glyph, weight: .regular))
                    .foregroundStyle(HomeV2Tokens.Colors.secondary)
                    .frame(width: JovieTokens.minimumHitTarget, height: JovieTokens.minimumHitTarget)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(ScansCopy.addScan)
            .accessibilityIdentifier("scans_add")
        } else {
            HomeV2HeaderIconButton(
                systemImage: "plus", label: ScansCopy.addScan, identifier: "body_spec_pdf_import", action: pickPDF
            )
        }
    }

    private var emptyFooter: some View {
        SetupActionBar(
            quiet: store.isConfigured
                ? SetupAction(title: ScansCopy.connectBodySpec, identifier: "scans_connect") { showsBodySpec = true } : nil,
            main: SetupAction(title: ScansCopy.addPDF, identifier: "scans_add_pdf", action: pickPDF)
        )
    }

    private func reload() {
        Task { await store.load() }
    }

    private func pickPDF() { isPicking = true }
}

/// The page's shape while the scans are on their way.
private struct ScansBones: View {
    var body: some View {
        HomeV2YouBones(label: "Loading your scans") {
            RoundedRectangle(cornerRadius: SetupLayout.fieldRadius, style: .continuous)
                .fill(HomeV2Tokens.Colors.composer)
                .frame(width: 196, height: HomeV2Tokens.Space.dayZeroTop)
            HomeV2YouBone(width: 190)
            Path { path in
                path.move(to: CGPoint(x: 0, y: 16))
                path.addLine(to: CGPoint(x: 350, y: 124))
            }
            .stroke(HomeV2Tokens.Colors.composer, style: StrokeStyle(lineWidth: 3, lineCap: .round))
            .frame(height: HomeV2Tokens.chartHeight)
            ForEach(0..<3, id: \.self) { _ in
                HStack {
                    HomeV2YouBone(width: 70)
                    Spacer()
                    RoundedRectangle(cornerRadius: HomeV2Tokens.DateTile.radius, style: .continuous)
                        .fill(HomeV2Tokens.Colors.composer)
                        .frame(width: HomeV2Tokens.DateTile.side, height: HomeV2Tokens.DateTile.side)
                }
                .frame(height: HomeV2YouLayout.scanRowHeight)
            }
        }
        .padding(.top, HomeV2Tokens.Space.margin)
    }
}

#Preview {
    NavigationStack {
        BodySpecIntegrationView()
    }
}
