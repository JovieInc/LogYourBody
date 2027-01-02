import SwiftUI

extension DashboardViewLiquid {
    func weeklyPhotoAttachSheet<Content: View>(on content: Content) -> some View {
        content
            .fullScreenCover(isPresented: $isProgressPhotoAttachPresented) {
                if !isDatedTimelineEnabled || datedTimelineIsOwned {
                    ProgressPhotoAttachSheet(
                        targetMetric: progressPhotoAttachTarget,
                        fallbackDate: progressPhotoAttachFallbackDate,
                        photoHistory: WeeklyPhotoCheckInPolicy.history(from: bodyMetrics),
                        previousPhotoURL: weeklyPhotoOutlineURL,
                        onComplete: {
                            await handleProgressPhotoAttachComplete()
                        },
                        onCheckInSaved: { outcome in
                            pendingWeeklyPhotoMoment = outcome.selectedMoment
                        },
                        onSaved: noteSavedPhoto,
                        presentationOwner: isDatedTimelineEnabled ? datedTimelineOwner : nil
                    )
                    .environmentObject(authManager)
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .showAllPhotos)) { _ in
                showAllPhotosAfterYourPage()
            }
            .onChange(of: isProgressPhotoAttachPresented) { _, presented in
                guard !presented else { return }
                let moment = pendingWeeklyPhotoMoment
                pendingWeeklyPhotoMoment = nil
                progressPhotoAttachFallbackOverride = nil
                if let moment {
                    selectClosestMetric(to: moment)
                }
            }
    }

    /// Today says it's saved and can take it back. The outline waits for the
    /// first time they open that photo.
    private func noteSavedPhoto(_ photo: SavedProgressPhoto) {
        homeV2Logged = HomeV2LoggedEntry(
            metricId: photo.metricId, userId: photo.accountId, date: photo.date, previousMetric: nil,
            valueText: "", unit: "",
            photo: HomeV2SavedPhoto(
                url: bodyMetrics.first { $0.id == photo.metricId }?.photoUrl, canUndo: photo.isNewEntry
            )
        )
        pendingOutline = PersonalBodyOutlineRequest(photo: photo)
    }

    /// The newest other diary photo, used only as an optional pose outline.
    var weeklyPhotoOutlineURL: String? {
        let excluded = progressPhotoAttachTarget?.id
        return bodyMetrics
            .filter { PhotoTimelineHUDPolicy.hasUsablePhoto($0) && $0.id != excluded }
            .max { $0.date < $1.date }?
            .photoUrl
    }

    /// A weekly check-in creates a photo observation, independent of the selected entry.
    func presentWeeklyPhotoCheckIn() {
        if isDatedTimelineEnabled {
            guard datedTimelineIsOwned else { return }
        }
        progressPhotoAttachFallbackOverride = Date()
        progressPhotoAttachTarget = nil
        HapticManager.shared.selection()
        isProgressPhotoAttachPresented = true
    }

    func refreshWeeklyPhotoProvenanceIfNeeded() async {
        guard let userId = authManager.currentUser?.id else { return }
        let changed = await PhotoMetadataService.shared.backfillWeeklyPhotoProvenance(userId: userId)
        guard changed > 0 else { return }
        await viewModel.refreshData(
            authManager: authManager,
            realtimeSyncManager: realtimeSyncManager
        )
        refreshGlobalTimelineStore()
    }
}
