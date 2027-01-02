import SwiftUI

extension AddEntrySheet {
    // MARK: - Photos tab

    @ViewBuilder var photoEntryView: some View {
        VStack(alignment: .leading, spacing: 0) {
            if checkInPanel != .calendar {
                if photoBatch.isEmpty {
                    CheckInLastPhotoStage(last: checkInHistory.lastPhoto)
                } else {
                    CheckInPhotoGrid(
                        photos: photoBatch.photos,
                        day: selectedDate,
                        canEdit: !isProcessingPhotos && !photoBatch.isReading && !photoBatch.hasStarted,
                        canAdd: photoBatch.room > 0,
                        message: isProcessingPhotos ? nil : photoBatch.failureMessage,
                        progress: photoProgress,
                        onRemove: { photoBatch.remove($0) },
                        onAdd: { showsPhotoLibrary = true }
                    )
                }
            }
        }
        .padding(.horizontal, HomeV2Tokens.Space.inset)
        .onReceive(PhotoUploadManager.shared.$uploadProgress) { photoProgress = $0 }
        .appPhotosPicker(
            isPresented: $showsPhotoLibrary,
            maxSelectionCount: max(photoBatch.room, 1),
            onStart: { photoBatch.isReading = true },
            onSelection: { assets in await addPhotos(assets) }
        )
        .fullScreenCover(isPresented: $showsPhotoCamera) {
            CameraView(
                previousPhotoURL: checkInHistory.lastPhoto?.url,
                day: selectedDate,
                onClose: { showsPhotoCamera = false },
                onPicked: { asset in
                    showsPhotoCamera = false
                    Task { await addPhotos([asset]) }
                },
                onKeep: { photo in
                    showsPhotoCamera = false
                    addCameraPhoto(photo.image)
                }
            )
        }
        .sheet(isPresented: $asksAboutOriginals, onDismiss: finishCheckInPhotos) {
            originalsDrawer
        }
    }

    var checkInPhotoActionModel: CheckInActionModel {
        let isBusy = isProcessingPhotos || photoBatch.isReading
        var model = CheckInActionModel(
            title: photoBatch.isEmpty ? CheckInCopy.takePhoto : photoBatch.saveTitle,
            isEnabled: !isBusy && !isSavingEntry,
            isBusy: isBusy,
            identifier: photoBatch.isEmpty ? "check_in_take_photo" : checkInSaveIdentifier,
            busyTitle: photoBatch.isReading ? CheckInCopy.addingPhotos : photoBatch.savingTitle
        )
        guard !isBusy else { return model }
        if photoBatch.isEmpty {
            model.quiet = .init(title: CheckInCopy.pickPhotos, identifier: "check_in_pick_photos")
        } else if photoBatch.failedCount > 0 {
            model.quiet = .init(
                title: photoBatch.failedCount == 1 ? CheckInCopy.leaveOut : CheckInCopy.leaveThemOut,
                identifier: "check_in_leave_out"
            )
        }
        return model
    }

    func checkInQuiet() {
        guard checkInTab == .photos, !isProcessingPhotos else { return }
        guard photoBatch.failedCount > 0 else {
            showsPhotoLibrary = true
            return
        }
        photoBatch.leaveOutFailed()
        if photoBatch.savedCount > 0 {
            askAboutOriginalsOrFinish()
        }
    }

    // MARK: - Adding

    @MainActor
    func addPhotos(_ assets: [AppPhotoAsset]) async {
        var photos: [CheckInPhoto] = []
        for asset in assets {
            photos.append(await CheckInPhoto.make(from: asset))
        }
        photoBatch.add(photos)
        photoBatch.isReading = false
    }

    func addCameraPhoto(_ image: UIImage) {
        photoBatch.isReading = true
        Task {
            let asset = await AppPhotosReader.asset(fromCamera: image)
            await addPhotos(asset.map { [$0] } ?? [])
        }
    }

    // MARK: - Saving

    func startSavingPhotos(userId: String) {
        guard let ownership = authManager.captureAccountSession(),
              ownership.subject == userId, authManager.ownsAccountSession(ownership),
              PhotoUploadBatchPolicy.canStartUpload(
                selectedCount: photoBatch.photos.count, isSaving: isSavingEntry, isProcessing: isProcessingPhotos
              ) else { return }
        let waiting = photoBatch.start()
        isProcessingPhotos = true
        Task {
            await savePhotos(waiting, userId: userId, ownership: ownership)
        }
    }

    func savePhotos(
        _ assets: [AppPhotoAsset],
        userId: String,
        ownership: AuthManager.ProfileSessionOwnership
    ) async {
        defer {
            if authManager.ownsAccountSession(ownership) {
                isProcessingPhotos = false
            }
        }

        for asset in assets {
            guard authManager.ownsAccountSession(ownership) else { return }
            photoProgress = 0
            photoBatch.mark(asset.id, .saving)
            let isSaved = await savePhoto(asset, userId: userId, ownership: ownership)
            // A late result may belong to an earlier account. Don't show it in this one.
            guard authManager.ownsAccountSession(ownership) else { return }
            photoBatch.mark(asset.id, isSaved ? .saved : .failed)
        }

        // Originals of the saved ones go even if a later photo failed.
        if deletePhotosAfterImport {
            originalsNeedAccess = await !takeOutOriginals(ownership: ownership)
            guard authManager.ownsAccountSession(ownership) else { return }
        }

        RealtimeSyncManager.shared.syncIfNeeded()

        if photoBatch.failedCount == 0 {
            askAboutOriginalsOrFinish()
        }
    }

    private func savePhoto(
        _ asset: AppPhotoAsset,
        userId: String,
        ownership: AuthManager.ProfileSessionOwnership
    ) async -> Bool {
        let writeAdmission: CoreDataManager.WriteAdmission = {
            guard authManager.ownsAccountSession(ownership) else {
                throw PhotoUploadManager.PhotoError.notAuthenticated
            }
        }
        var placeholderMetricId: String?
        do {
            let photoDate = PhotoMetadataService.shared.extractDate(from: asset.data) ?? selectedDate
            let metrics = try await PhotoMetadataService.shared.createOrUpdateMetricsForPhotoUpload(
                for: photoDate,
                userId: userId,
                writeAdmission: writeAdmission
            ).metrics
            try writeAdmission()
            placeholderMetricId = metrics.id
            _ = try await PhotoUploadManager.shared.uploadProgressPhoto(for: metrics, image: asset.image)
            try writeAdmission()
            return true
        } catch {
            // A late result may belong to an admitted original-owner PUT. Do not
            // delete its placeholder or publish its UI result into another lifetime.
            guard authManager.ownsAccountSession(ownership) else { return false }
            reportPhotoError(error, operation: "savePhotos", userId: userId)
            if let placeholderMetricId {
                _ = await CoreDataManager.shared.deleteEmptyPhotoPlaceholder(
                    id: placeholderMetricId,
                    userId: userId,
                    writeAdmission: writeAdmission
                )
            }
            return false
        }
    }

    private func reportPhotoError(_ error: Error, operation: String, userId: String? = nil) {
        let context = ErrorContext(feature: "photos", operation: operation, screen: "AddEntrySheet", userId: userId)
        ErrorReporter.shared.captureNonFatal(error, context: context)
    }

    // MARK: - After saving

    /// Photos taken here have no original in the library, so there is nothing to ask about.
    private var savedOriginals: [String] {
        photoBatch.photos.filter { $0.state == .saved }.compactMap(\.asset.localIdentifier)
    }

    func askAboutOriginalsOrFinish() {
        let asks = !savedOriginals.isEmpty && !deletePhotosAfterImport && !hasPromptedDeletePhotos
        if asks || originalsNeedAccess {
            asksAboutOriginals = true
        } else {
            finishCheckInPhotos()
        }
    }

    func finishCheckInPhotos() {
        guard isPresentationCurrent else { return }
        trackEntrySaved(type: "photos", properties: ["count": String(photoBatch.savedCount)])
        HapticManager.shared.successAction()
        dismiss()
    }

    /// False only when Photos refused; a person who changes their mind in iPhone's own question keeps them.
    private func takeOutOriginals(ownership: AuthManager.ProfileSessionOwnership) async -> Bool {
        guard !savedOriginals.isEmpty, authManager.ownsAccountSession(ownership) else { return true }
        do {
            try await LivePhotoLibraryAdapter.shared.deleteAssets(localIdentifiers: savedOriginals)
        } catch {
            guard authManager.ownsAccountSession(ownership) else { return true }
            reportPhotoError(error, operation: "deleteImportedPhotos")
            return (error as? PhotoOriginalsError) != .noAccess
        }
        return true
    }

    @ViewBuilder private var originalsDrawer: some View {
        if originalsNeedAccess {
            SetupDrawer(
                title: CheckInCopy.originalsStay,
                detail: CheckInCopy.originalsAccess,
                main: SetupAction(title: "Open Settings", identifier: "check_in_originals_settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                    asksAboutOriginals = false
                },
                quiet: SetupAction(title: "Leave them", identifier: "check_in_leave_originals") {
                    deletePhotosAfterImport = false
                    asksAboutOriginals = false
                }
            )
        } else {
            SetupDrawer(
                title: photoBatch.savedTitle,
                detail: photoBatch.savedCount == 1 ? CheckInCopy.originalAsk : CheckInCopy.originalsAsk,
                main: SetupAction(
                    title: photoBatch.savedCount == 1 ? "Keep it in Photos" : "Keep them in Photos",
                    identifier: "check_in_keep_originals"
                ) {
                    hasPromptedDeletePhotos = true
                    asksAboutOriginals = false
                },
                quiet: SetupAction(
                    title: photoBatch.savedCount == 1 ? "Take it out" : "Take them out",
                    identifier: "check_in_take_out_originals",
                    action: chooseToTakeOutOriginals
                )
            )
        }
    }

    /// The choice also turns on "Remove from Photos after import" on Your page.
    private func chooseToTakeOutOriginals() {
        guard let ownership = authManager.captureAccountSession() else { return }
        hasPromptedDeletePhotos = true
        deletePhotosAfterImport = true
        Task {
            if await takeOutOriginals(ownership: ownership) {
                asksAboutOriginals = false
            } else {
                originalsNeedAccess = true
            }
        }
    }
}
