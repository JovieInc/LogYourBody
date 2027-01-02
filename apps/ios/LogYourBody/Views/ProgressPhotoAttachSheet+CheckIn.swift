import SwiftUI
import UIKit

extension ProgressPhotoAttachSheet {
    func noteCaptureStarted(_ source: String) {
        captureSource = source
        captureStartedAt = Date()
        didFinishAttempt = false
        let access = photoLibrary.weeklyLibraryAccess()
        let accessName: String
        switch access {
        case .limited: accessName = "limited"
        case .authorized: accessName = "authorized"
        default: accessName = "unknown"
        }
        WeeklyPhotoCheckInTelemetry.emit([
            WeeklyPhotoCheckInPolicy.captureStartedMetric(
                source: source,
                access: accessName,
                history: photoHistory
            )
        ])
    }

    func finishAbandoned(outcome: String, source: String) {
        guard !didFinishAttempt else { return }
        didFinishAttempt = true
        WeeklyPhotoCheckInTelemetry.emit([
            WeeklyPhotoCheckInPolicy.failureMetric(source: source, outcome: outcome)
        ])
    }

    func loadSelectedPhoto(_ asset: AppPhotoAsset) {
        guard isPresentationCurrent else { return }
        submissionId = UUID().uuidString
        captureSource = "library"
        captureViewpoint = "unspecified"
        captureMirror = "unknown"
        selectedImage = asset.image
        selectedOriginalData = asset.data
        selectedImageDate = PhotoMetadataService.shared.weeklyPhotoFacts(from: asset.data).capturedAt
        chosenPhotoDate = nil
        attachStatus = .ready
    }

    /// Kept from the camera: they already said yes to it there, so it saves now.
    func keep(_ photo: TakenPhoto) {
        guard isPresentationCurrent else { return }
        submissionId = UUID().uuidString
        captureSource = "camera"
        captureViewpoint = photo.pose.rawValue
        captureMirror = photo.isMirrored ? "mirrored" : "original"
        selectedImage = photo.image
        selectedOriginalData = nil
        selectedImageDate = nil
        chosenPhotoDate = nil
        attachStatus = .ready
        attachSelectedPhoto()
    }

    func attachSelectedPhoto() {
        guard isPresentationCurrent else { return }
        guard !ProgressPhotoAttachPolicy.isBusy(status: attachStatus), attachStatus != .success,
              let selectedImage else { return }

        guard let ownership = authManager.captureAccountSession(),
              authManager.ownsAccountSession(ownership) else {
            attachStatus = .failed(AddPhotoCopy.signInAgain)
            return
        }
        let userId = ownership.subject
        let writeAdmission: CoreDataManager.WriteAdmission = {
            guard authManager.ownsAccountSession(ownership) else {
                throw PhotoUploadManager.PhotoError.notAuthenticated
            }
        }
        let image = selectedImage
        let libraryBytes = selectedOriginalData
        let submission = submissionId
        let source = captureSource
        let viewpoint = captureViewpoint
        let mirror = captureMirror
        let capturedAt = selectedImageDate
        let effective = targetDate
        let userCorrected = chosenPhotoDate.map {
            !Calendar.current.isDate($0, inSameDayAs: selectedImageDate ?? targetMetric?.date ?? fallbackDate)
        } ?? false
        let history = photoHistory
        let started = captureStartedAt ?? Date()
        let access = photoLibrary.weeklyLibraryAccess()

        attachStatus = .processing

        Task {
            let preparedResult = await Task.detached(priority: .userInitiated) {
                WeeklyPhotoAttachPreparation.make(
                    library: libraryBytes, image: image, submissionId: submission
                )
            }.value
            let prepared: WeeklyPhotoAttachPreparation
            switch preparedResult {
            case .ready(let value):
                prepared = value
            case .empty:
                finishAbandoned(outcome: "empty", source: source)
                attachStatus = .failed(AddPhotoCopy.notReadable)
                return
            case .unavailable:
                finishAbandoned(outcome: "offline", source: source)
                attachStatus = .failed(AddPhotoCopy.freeUpSpace)
                return
            }

            var placeholderMetricId: String?
            func makeDraft(uploaded: Bool) -> WeeklyPhotoDraft {
                WeeklyPhotoDraft(
                    submissionId: submission,
                    originalBytes: prepared.bytes,
                    contentType: "unknown",
                    capturedAt: capturedAt,
                    timeZone: TimeZone.current,
                    effectiveAt: effective,
                    dateWasCorrected: userCorrected,
                    importedAt: Date(),
                    exifOrientation: prepared.orientation,
                    mirror: mirror,
                    viewpoint: viewpoint,
                    importSource: source == "camera" ? "camera" : "library",
                    fitSupportsGeometry: false,
                    isPartialOrOccluded: false,
                    libraryAccess: access,
                    persisted: true,
                    uploaded: uploaded,
                    localFileName: prepared.fileURL.lastPathComponent
                )
            }
            let draftBase = makeDraft(uploaded: false)
            let initialAttempt = await Task.detached(priority: .userInitiated) {
                WeeklyPhotoCheckInPolicy.resolve(
                    draftBase, history: history, elapsed: Date().timeIntervalSince(started)
                )
            }.value
            if history.contains(where: { $0.submissionId == submission }) {
                await finishCheckIn(initialAttempt, ownership: ownership)
                return
            }
            guard let provenance = initialAttempt.outcome?.provenance else {
                await finishCheckIn(initialAttempt, ownership: ownership)
                return
            }

            do {
                try writeAdmission()
                let metricsResult = try await targetMetrics(
                    userId: userId, diaryDate: effective,
                    provenance: provenance,
                    originalURL: prepared.fileURL, writeAdmission: writeAdmission
                )
                try writeAdmission()
                let metrics = metricsResult.metrics
                placeholderMetricId = metrics.id

                #if DEBUG
                if AddPhotoFixture.current != nil {
                    try await AddPhotoFixture.standIn()
                    _ = try await PhotoMetadataService.shared.createOrUpdateMetrics(
                        for: metrics.date, photoUrl: try AddPhotoFixture.write(image), userId: userId
                    )
                    await onComplete()
                    try writeAdmission()
                    finishSaved(metricId: metrics.id, accountId: userId, isNewEntry: metricsResult.createdNewEntry)
                    return
                }
                #endif

                var uploaded = true
                do {
                    _ = try await PhotoUploadManager.shared.uploadProgressPhoto(for: metrics, image: image)
                } catch {
                    // A new observation is already durable on this device.
                    guard metricsResult.createdNewEntry || WeeklyPhotoCheckInPolicy.isRetainedOffline(error) else {
                        throw error
                    }
                    uploaded = false
                    let linked = try await PhotoMetadataService.shared.commitWeeklyPhoto(
                        id: metrics.id,
                        userId: userId,
                        provenance: provenance,
                        localDisplayURL: prepared.fileURL.absoluteString,
                        writeAdmission: writeAdmission
                    )
                    guard linked else { throw error }
                }

                if uploaded {
                    _ = try await PhotoMetadataService.shared.commitWeeklyPhoto(
                        id: metrics.id,
                        userId: userId,
                        provenance: provenance,
                        localDisplayURL: nil,
                        writeAdmission: writeAdmission
                    )
                }
                let completedDraft = makeDraft(uploaded: uploaded)
                let attempt = await Task.detached(priority: .userInitiated) {
                    WeeklyPhotoCheckInPolicy.resolve(
                        completedDraft, history: history, elapsed: Date().timeIntervalSince(started)
                    )
                }.value
                await finishCheckIn(attempt, ownership: ownership) {
                    finishSaved(metricId: metrics.id, accountId: userId, isNewEntry: metricsResult.createdNewEntry)
                }
            } catch {
                guard authManager.ownsAccountSession(ownership) else { return }
                didFinishAttempt = true
                attachStatus = .failed(AddPhotoCopy.checkConnection)
                if let placeholderMetricId {
                    _ = await CoreDataManager.shared.deleteEmptyPhotoPlaceholder(
                        id: placeholderMetricId,
                        userId: userId,
                        writeAdmission: writeAdmission
                    )
                }
            }
        }
    }

    func finishCheckIn(
        _ attempt: WeeklyPhotoCheckInPolicy.Attempt,
        ownership: AuthManager.ProfileSessionOwnership,
        saved: (() -> Void)? = nil
    ) async {
        guard authManager.ownsAccountSession(ownership) else { return }
        didFinishAttempt = true
        WeeklyPhotoCheckInTelemetry.emit(attempt.metrics)
        guard let outcome = attempt.outcome else {
            attachStatus = .failed(AddPhotoCopy.checkConnection)
            return
        }
        await onComplete()
        onCheckInSaved(outcome)
        if let saved {
            saved()
        } else {
            attachStatus = .success
            dismiss()
        }
    }

    func finishSaved(metricId: String, accountId: String, isNewEntry: Bool) {
        didFinishAttempt = true
        attachStatus = .success
        HapticManager.shared.successAction()
        if let selectedImage {
            onSaved(SavedProgressPhoto(
                metricId: metricId, accountId: accountId, date: targetDate, image: selectedImage,
                pose: PersonalBodyViewKind(rawValue: captureViewpoint) ?? .front, isNewEntry: isNewEntry
            ))
        }
        dismiss()
    }

    func targetMetrics(
        userId: String,
        diaryDate: Date,
        provenance: WeeklyPhotoProvenance,
        originalURL: URL,
        writeAdmission: @escaping CoreDataManager.WriteAdmission
    ) async throws -> PhotoMetricsUpdateResult {
        if let targetMetric, Calendar.current.isDate(targetMetric.date, inSameDayAs: diaryDate) {
            return try await PhotoMetadataService.shared.prepareExistingMetricsForPhotoUpload(
                id: targetMetric.id,
                userId: userId,
                writeAdmission: writeAdmission
            )
        }

        let metrics = try await PhotoMetadataService.shared.createWeeklyPhotoObservation(
            userId: userId, provenance: provenance, originalURL: originalURL, writeAdmission: writeAdmission
        )
        return PhotoMetricsUpdateResult(metrics: metrics, createdNewEntry: true)
    }
}
