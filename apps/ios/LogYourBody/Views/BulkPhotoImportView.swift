//
// BulkPhotoImportView.swift
// LogYourBody
//
import SwiftUI
import UIKit

enum BulkPhotoImportPresentationPolicy {
    static func canConfirmImport(selectedCount: Int, isImporting: Bool) -> Bool {
        selectedCount > 0 && !isImporting
    }

    /// Scan suggestions plus photos the user picked from the library,
    /// deduplicated by library identifier and ordered newest first like the
    /// scan results. A scanned suggestion wins over a duplicate manual pick so
    /// its detection confidence stays attached.
    static func mergeCandidates(scanned: [ScannedPhoto], manual: [ScannedPhoto]) -> [ScannedPhoto] {
        var seen = Set<String>()
        // Deduplicate before sorting so the scanned candidate always wins a
        // shared-date tie; sorted is not guaranteed stable.
        let unique = (scanned + manual).filter { seen.insert($0.asset.localIdentifier).inserted }
        return unique.sorted { $0.date > $1.date }
    }
}

/// Brings old progress photos onto the days they were taken.
struct BulkPhotoImportView: View {
    enum Step: Equatable {
        case start
        case looking
        case nothing
        case off
        case pick
        case adding
        case done(OldPhotosResult)
    }

    enum Drawer: String, Identifiable {
        case ask
        case confirm

        var id: String { rawValue }
    }

    @StateObject private var scanner = PhotoLibraryScanner.shared
    @StateObject private var importManager = BulkImportManager.shared
    @State private var step: Step
    @State private var drawer: Drawer?
    @State private var picks: [ScannedPhoto]
    @State private var chosen: Set<UUID>
    @State private var isPicking = false
    @State private var isOpeningPicks = false
    @State private var addedPhotos: [UIImage]
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    init(
        step: Step = .start, drawer: Drawer? = nil, picks: [ScannedPhoto] = [], chosen: Set<UUID> = [],
        addedPhotos: [UIImage] = []
    ) {
        _step = State(initialValue: step)
        _drawer = State(initialValue: drawer)
        _picks = State(initialValue: picks)
        _chosen = State(initialValue: chosen)
        _addedPhotos = State(initialValue: addedPhotos)
    }

    private var candidates: [ScannedPhoto] {
        BulkPhotoImportPresentationPolicy.mergeCandidates(scanned: scanner.scannedPhotos, manual: picks)
    }

    var body: some View {
        page
            .sheet(item: $drawer) { drawerView($0) }
            .appPhotosPicker(
                isPresented: $isPicking, maxSelectionCount: 50,
                onStart: { isOpeningPicks = true }, onSelection: keepPicks
            )
            .onAppear(perform: resume)
    }

    @ViewBuilder private var page: some View {
        switch step {
        case .start:
            OldPhotosFanPage(
                title: OldPhotosCopy.start, detail: OldPhotosCopy.startDetail, quiet: pickMyself,
                main: SetupAction(
                    title: isOpeningPicks ? OldPhotosCopy.opening : OldPhotosCopy.look,
                    identifier: "bulk_photo_import_start_scanning", action: lookTapped
                ),
                isBusy: isOpeningPicks
            )
        case .looking:
            OldPhotosNumberPage(
                number: OldPhotosCopy.percent(scanner.scanProgress), unit: "%",
                detail: OldPhotosCopy.foundSoFar(scanner.foundSoFar.count),
                spoken: "Looking, \(OldPhotosCopy.percent(scanner.scanProgress)) percent. "
                    + OldPhotosCopy.foundSoFar(scanner.foundSoFar.count),
                button: SetupAction(title: OldPhotosCopy.stop, identifier: "old_photos_stop") {
                    scanner.stopAndKeepFound()
                }
            )
        case .nothing:
            OldPhotosWordsPage(
                title: OldPhotosCopy.none, backdrop: .window, main: pickMyself, isBusy: isOpeningPicks
            )
        case .off:
            OldPhotosWordsPage(
                title: OldPhotosCopy.off, detail: OldPhotosCopy.offDetail, backdrop: .picture(.bench),
                quiet: pickMyself,
                main: SetupAction(
                    title: OldPhotosCopy.openSettings, identifier: "old_photos_open_settings", action: openSettings
                ),
                isBusy: isOpeningPicks
            )
        case .pick:
            OldPhotosPickPage(
                title: OldPhotosCopy.title(found: candidates.filter { !$0.isManuallyPicked }.count, all: candidates.count),
                photos: candidates, chosen: $chosen, isBusy: isOpeningPicks,
                onPickMore: { isPicking = true }, onAdd: { drawer = .confirm }
            )
        case .adding:
            OldPhotosNumberPage(
                number: importManager.completedCount, unit: "of \(importManager.totalCount)",
                detail: OldPhotosCopy.adding,
                spoken: "Adding photos, \(importManager.completedCount) of \(importManager.totalCount). \(OldPhotosCopy.adding)",
                button: SetupAction(title: OldPhotosCopy.done, identifier: "old_photos_leave") { dismiss() }
            )
        case .done(let result):
            OldPhotosFanPage(
                photos: addedPhotos, title: result.title, detail: result.detail(),
                identifier: "bulk_photo_import_completion",
                quiet: result.failed == 0
                    ? SetupAction(title: OldPhotosCopy.done, identifier: "old_photos_done") { dismiss() }
                    : SetupAction(title: OldPhotosCopy.skip, identifier: "old_photos_skip") { dismiss() },
                main: result.failed == 0
                    ? SetupAction(title: OldPhotosCopy.seeThem, identifier: "old_photos_see", action: seeThem)
                    : SetupAction(title: result.retry, identifier: "old_photos_retry") { retry(result) }
            )
        }
    }

    private var pickMyself: SetupAction {
        SetupAction(title: OldPhotosCopy.pickMyself, identifier: "bulk_photo_import_manual_pick") { isPicking = true }
    }

    @ViewBuilder private func drawerView(_ drawer: Drawer) -> some View {
        switch drawer {
        case .ask:
            SetupDrawer(
                title: OldPhotosCopy.askTitle, detail: OldPhotosCopy.askDetail,
                main: SetupAction(title: OldPhotosCopy.proceed, identifier: "old_photos_ask_continue") {
                    self.drawer = nil
                    Task { await askThenLook() }
                },
                quiet: SetupAction(title: OldPhotosCopy.pickMyself, identifier: "old_photos_ask_pick") {
                    self.drawer = nil
                    isPicking = true
                }
            )
        case .confirm:
            SetupDrawer(
                title: OldPhotosCopy.addTitle(chosen.count), detail: OldPhotosCopy.addDetail,
                main: SetupAction(title: OldPhotosCopy.add(chosen.count), identifier: "old_photos_confirm") {
                    self.drawer = nil
                    add(candidates.filter { chosen.contains($0.id) })
                },
                quiet: SetupAction(title: OldPhotosCopy.keepPicking, identifier: "old_photos_keep_picking") {
                    self.drawer = nil
                }
            )
        }
    }

    // MARK: - Looking

    /// An import goes on after this page closes, so coming back shows it.
    private func resume() {
        guard step == .start, importManager.isImporting else {
            if step == .start, picks.isEmpty { PickedOriginal.clear() }
            return
        }
        step = .adding
        Task {
            await importManager.waitForImport()
            finish(after: nil)
        }
    }

    private func lookTapped() {
        scanner.checkAuthorizationStatus()
        switch scanner.authorizationStatus {
        case .authorized: Task { await look() }
        case .notDetermined: drawer = .ask
        default: step = .off
        }
    }

    private func askThenLook() async {
        if await scanner.requestAuthorization() {
            await look()
        } else {
            step = .off
        }
    }

    private func look() async {
        step = .looking
        await scanner.scanPhotoLibrary()
        guard step == .looking else { return }
        step = candidates.isEmpty ? .nothing : .pick
        UIAccessibility.post(notification: .screenChanged, argument: nil)
    }

    /// With access, a pick is found again in the library, which knows its day.
    /// Without it, the photo that was handed over is kept as it is.
    private func keepPicks(_ picked: [AppPhotoAsset]) async {
        defer { isOpeningPicks = false }
        let known = Set(candidates.map(\.asset.localIdentifier))
        var fresh: [ScannedPhoto] = []
        for pick in picked where !known.contains(pick.localIdentifier ?? pick.id) {
            let found = pick.localIdentifier.flatMap { scanner.assets(forLocalIdentifiers: [$0]).first }
            if let found {
                fresh.append(scanner.manualCandidate(for: found))
            } else if let photo = await PickedOriginal.photo(from: pick) {
                fresh.append(photo)
            }
        }
        guard !fresh.isEmpty else { return }
        picks.append(contentsOf: fresh)
        // A pick by hand is already a choice.
        chosen.formUnion(fresh.map(\.id))
        step = .pick
    }

    // MARK: - Adding

    private func add(_ photos: [ScannedPhoto], after earlier: OldPhotosResult? = nil) {
        guard BulkPhotoImportPresentationPolicy.canConfirmImport(
            selectedCount: photos.count, isImporting: importManager.isImporting
        ) else { return }
        step = .adding
        Task {
            await importManager.importPhotos(photos)
            finish(after: earlier)
        }
    }

    private func retry(_ result: OldPhotosResult) {
        let failed = importManager.importTasks.filter { $0.status != .completed }.map(\.photo)
        add(failed, after: result)
    }

    private func finish(after earlier: OldPhotosResult?) {
        let result = OldPhotosResult.after(importManager.importTasks, addedBefore: earlier)
        let done = importManager.importTasks.filter { $0.status == .completed }.prefix(3).map(\.photo)
        Task {
            var images: [UIImage] = []
            for photo in done {
                if let image = await thumbnail(of: photo) { images.append(image) }
            }
            if !images.isEmpty { addedPhotos = images }
            step = .done(result)
            UIAccessibility.post(
                notification: .announcement, argument: [result.title, result.detail()].compactMap { $0 }.joined(separator: ". ")
            )
        }
    }

    private func thumbnail(of photo: ScannedPhoto) async -> UIImage? {
        if let original = photo.original { return original.thumbnail }
        return await scanner.loadThumbnail(for: photo.asset)
    }

    private func seeThem() {
        NotificationCenter.default.post(name: .showAllPhotos, object: nil)
        dismiss()
    }

    private func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        openURL(url)
    }
}

#Preview {
    NavigationStack {
        BulkPhotoImportView()
    }
}
