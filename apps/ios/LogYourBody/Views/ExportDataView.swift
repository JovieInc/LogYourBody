//
// ExportDataView.swift
// LogYourBody
//
import SwiftUI

enum ExportCopy {
    static let title = "Export"
    static let headline = "Everything you logged, in one file"
    static let readings = "Weight and body fat"
    static let photos = "Photos"
    static let profile = "Profile"
    static let make = "Make the file"
    static let making = "Making your file"
    static let ready = "Your file is ready"
    static let share = "Save or send"
    static let failedTitle = "Your file wasn’t made"
    static let failedDetail = "Everything you logged is safe. Check your connection, then try again."
}

/// Everything in one file: what goes in, then the file itself.
struct ExportDataView: View {
    @EnvironmentObject var authManager: AuthManager
    @State private var store: ExportStore
    @State private var showsShare = false

    init(store: ExportStore? = nil) {
        _store = State(initialValue: store ?? ExportStore())
    }

    var body: some View {
        Group {
            if let file = store.file {
                ready(file)
            } else {
                choices
            }
        }
        .worldClassScreen(.exportData)
        .task { await store.load(user: authManager.currentUser) }
        .sheet(isPresented: $store.hasFailed) {
            SetupDrawer(
                title: ExportCopy.failedTitle, detail: ExportCopy.failedDetail,
                main: SetupAction(title: HomeV2YouPageCopy.tryAgain, identifier: "export_try_again", action: make),
                quiet: SetupAction(title: HomeV2YouPageCopy.notNow, identifier: "export_not_now") { store.hasFailed = false }
            )
        }
    }

    private var choices: some View {
        HomeV2YouPage(title: ExportCopy.title) {
            HomeV2YouHeadline(title: ExportCopy.headline)
                .padding(.bottom, HomeV2Tokens.Space.margin)
            HomeV2YouRowContent(title: ExportCopy.readings) {
                if let counts = store.counts { HomeV2YouValue(text: counts.daysText) }
            }
            .accessibilityElement(children: .combine)
            if let photos = store.counts?.photos, photos > 0 {
                HomeV2YouRowContent(title: ExportCopy.photos) {
                    HStack(spacing: HomeV2Tokens.Space.row) {
                        HomeV2YouValue(text: photos.formatted())
                        HomeV2Switch(
                            isOn: $store.includesPhotos, label: ExportCopy.photos, identifier: "export_photos_switch"
                        )
                    }
                }
            }
            HomeV2YouRowContent(title: ExportCopy.profile) { EmptyView() }
        } footer: {
            HomeV2YouFooter(
                main: SetupAction(
                    title: store.isMaking ? ExportCopy.making : ExportCopy.make, identifier: "export_data_action", action: make
                ),
                isBusy: store.isMaking
            )
        }
    }

    private func ready(_ file: ExportFile) -> some View {
        HomeV2YouPage(title: ExportCopy.title, placement: .bottom, backdrop: .picture(.formLow)) {
            SetupHeadline(title: ExportCopy.ready, detail: file.summary)
                .padding(.horizontal, SetupLayout.headlineInset)
                .padding(.bottom, SetupLayout.headlineBottom)
        } footer: {
            HomeV2YouFooter(main: SetupAction(title: ExportCopy.share, identifier: "export_share") { showsShare = true })
        }
        .sheet(isPresented: $showsShare) {
            ShareSheet(items: [file.url])
                .ignoresSafeArea()
        }
    }

    private func make() {
        store.hasFailed = false
        Task { await store.make(user: authManager.currentUser) }
    }
}

// MARK: - Supporting Types

struct ExportData: Codable {
    let exportDate: Date
    let user: User
    let bodyMetrics: [BodyMetrics]
    let dailyLogs: [DailyLog]
    let photoURLs: [String]
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    var onCompletion: (@MainActor (Bool, Bool) -> Void)?

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: items, applicationActivities: nil)
        controller.completionWithItemsHandler = { [onCompletion] _, completed, _, error in
            guard let onCompletion else { return }
            let failed = error != nil
            Task { @MainActor in onCompletion(completed, failed) }
        }
        return controller
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
