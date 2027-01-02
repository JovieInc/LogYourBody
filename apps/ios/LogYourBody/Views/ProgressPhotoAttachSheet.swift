import SwiftUI
import UIKit

/// Adds one photo to the timeline: the camera first, then the photo with the
/// day it was taken, then saving it.
struct ProgressPhotoAttachSheet: View {
    @Environment(\.dismiss) var dismiss
    @EnvironmentObject var authManager: AuthManager
    let photoLibrary: PhotoLibraryManaging = LivePhotoLibraryAdapter.shared

    let targetMetric: BodyMetrics?
    let fallbackDate: Date
    var photoHistory: [WeeklyPhotoProvenance] = []
    var previousPhotoURL: String?
    let onComplete: () async -> Void
    var onCheckInSaved: (WeeklyPhotoSaveOutcome) -> Void = { _ in }
    var onSaved: (SavedProgressPhoto) -> Void = { _ in }
    /// True while the last try to save didn't work, so whoever opened the
    /// sheet can say so once it closes.
    var onFailureChange: (Bool) -> Void = { _ in }

    @State var presentationOwner: AuthManager.ProfileSessionOwnership?
    @State var selectedImage: UIImage?
    @State var selectedOriginalData: Data?
    @State var selectedImageDate: Date?
    @State var chosenPhotoDate: Date?
    @State var captureViewpoint = "unspecified"
    @State var captureMirror = "unknown"
    @State var captureSource = "library"
    @State var submissionId = UUID().uuidString
    @State var captureStartedAt: Date?
    @State var didFinishAttempt = false
    @State var attachStatus: ProgressPhotoAttachStatus = .empty
    @State private var uploadProgress = 0.0
    @State private var showsLibrary = false

    var targetDate: Date {
        chosenPhotoDate ?? selectedImageDate ?? targetMetric?.date ?? fallbackDate
    }

    var isPresentationCurrent: Bool {
        NativeSheetPresentationPolicy.allowsAction(owner: presentationOwner, current: authManager.captureAccountSession())
    }

    /// Two names on two containers: on one, the second would replace the first.
    var body: some View {
        ZStack { page }
            .worldClassScreen(.addProgressPhoto)
    }

    private var page: some View {
        Group {
            if let selectedImage {
                AddPhotoPage(
                    image: selectedImage, day: targetDate, status: attachStatus, progress: uploadProgress,
                    actions: .init(
                        onClose: { dismiss() }, onDay: chooseDay, onPickAnother: pickAnother, onSave: attachSelectedPhoto
                    )
                )
            } else {
                CameraView(
                    previousPhotoURL: previousPhotoURL,
                    day: targetDate,
                    closeIdentifier: "progress_photo_attach_cancel_button",
                    onOpened: { if captureStartedAt == nil { noteCaptureStarted("camera") } },
                    onOff: { finishAbandoned(outcome: "permission_denied", source: "camera") },
                    onClose: { dismiss() },
                    onPicked: usePicked,
                    onKeep: keep
                )
            }
        }
        .appPhotosPicker(isPresented: $showsLibrary, maxSelectionCount: 1, onStart: {}, onSelection: { assets in
            if let asset = assets.first { usePicked(asset) }
        })
        .onReceive(PhotoUploadManager.shared.$uploadProgress) { uploadProgress = $0 }
        .onDisappear {
            if !didFinishAttempt, attachStatus != .success, attachStatus != .processing {
                finishAbandoned(outcome: "cancelled", source: captureSource)
            }
        }
        .onChange(of: attachStatus) { _, status in
            if let words = ProgressPhotoAttachPolicy.announcement(for: status) {
                UIAccessibility.post(notification: .announcement, argument: words)
            }
            if case .failed = status { onFailureChange(true) } else { onFailureChange(false) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("progress_photo_attach_sheet")
    }

    private func usePicked(_ asset: AppPhotoAsset) {
        noteCaptureStarted("library")
        loadSelectedPhoto(asset)
    }

    private func pickAnother() {
        #if DEBUG
        if AddPhotoFixture.current != nil {
            usePicked(AddPhotoFixture.asset())
            return
        }
        #endif
        showsLibrary = true
    }

    private func chooseDay(_ day: Date) {
        chosenPhotoDate = ProgressPhotoAttachPolicy.date(onDayOf: day, keepingTimeOf: targetDate)
        HapticManager.shared.selection()
    }
}
