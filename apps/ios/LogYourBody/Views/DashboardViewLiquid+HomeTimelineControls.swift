//
//  DashboardViewLiquid+HomeTimelineControls.swift
//  LogYourBody
//

import SwiftUI
import UIKit

extension DashboardViewLiquid {
    var selectedDefaultHomeMode: DefaultHomeMode {
        DefaultHomeMode(storedValue: defaultHomeModeRawValue)
    }

    var selectedHomeTimelineMode: TimelineMode {
        selectedDefaultHomeMode.timelineMode
    }

    var homeTimelineModeBinding: Binding<TimelineMode> {
        Binding(
            get: { selectedHomeTimelineMode },
            set: { newValue in
                defaultHomeModeRawValue = DefaultHomeMode(timelineMode: newValue).rawValue
            }
        )
    }

    func makeBodyScoreShareAction(metric: BodyMetrics? = nil, score: Int? = nil) -> (() -> Void)? {
        if let score, score <= 0 { return nil }
        guard let ownership = authManager.captureAccountSession(),
              dashboardMetricsBelong(to: ownership),
              (metric ?? currentMetric)?.userId == ownership.subject,
              let initialPayload = makeBodyScoreSharePayload(metric: metric) else { return nil }

        return {
            guard authManager.ownsAccountSession(ownership) else { return }
            let presentationID = UUID()
            bodyScoreSharePresentationID = presentationID
            bodyScoreSharePayload = initialPayload.owned(by: ownership)

            Task { @MainActor in
                guard let resolvedPayload = await makeBodyScoreSharePayloadResolvingPhoto(metric: metric),
                      resolvedPayload.photoImage != nil,
                      bodyScoreSharePresentationID == presentationID,
                      authManager.ownsAccountSession(ownership) else {
                    return
                }

                bodyScoreSharePayload = resolvedPayload.owned(by: ownership)
            }
        }
    }

    @MainActor
    func makeBodyScoreSharePayloadResolvingPhoto(metric: BodyMetrics? = nil) async -> BodyScoreSharePayload? {
        let selectedMetric = metric ?? currentMetric
        let photoImage = await sharePhotoImageResolvingCache(for: selectedMetric)
        return makeBodyScoreSharePayload(metric: selectedMetric, photoImageOverride: photoImage)
    }

    private func sharePhotoImageResolvingCache(for metric: BodyMetrics?) async -> UIImage? {
        guard selectedDefaultHomeMode == .photo,
              let photoUrl = metric?.photoUrl,
              !photoUrl.isEmpty else {
            return nil
        }

        return await OptimizedProgressPhotoView.resolvedImage(for: photoUrl)
    }
}
