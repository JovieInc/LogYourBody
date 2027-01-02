//
// PersonalBodyOutlineDrawer.swift
// LogYourBody
//
import SwiftUI
import UIKit

/// A photo just added, and what is needed to draw an outline from it.
struct PersonalBodyOutlineRequest: Identifiable {
    let id: String
    let accountId: String
    let date: Date
    let image: UIImage
    let pose: PersonalBodyViewKind
    let sessionId = UUID().uuidString

    @MainActor
    init?(photo: SavedProgressPhoto) {
        guard PersonalBodyPolicy.isEnabled() else { return nil }
        id = photo.metricId
        accountId = photo.accountId
        date = photo.date
        image = photo.image
        pose = photo.pose == .diary ? .front : photo.pose
    }
}

enum PersonalBodyOutlineCopy {
    static let title = "Draw an outline from this?"
    static let drawIt = "Draw it"
    static let notNow = "Not now"
    static let stays = "This one stays a photo"
    static let staysDetail = "We can’t draw from it yet. It’s safe on your timeline."
    static let gotIt = "Got it"
}

/// Offers an outline once, over the photo it would come from. Saying no, or
/// closing it, leaves the photo as it is.
struct PersonalBodyOutlineDrawer: View {
    let request: PersonalBodyOutlineRequest

    @Environment(\.dismiss) private var dismiss
    @AppStorage(WireframeAvatarStorage.frame) private var frame = 0.5
    @State private var pose: PersonalBodyViewKind
    @State private var isDrawing = false
    @State private var staysPhoto = false
    @State private var isAnswered = false

    init(request: PersonalBodyOutlineRequest) {
        self.request = request
        _pose = State(initialValue: request.pose)
    }

    var body: some View {
        Group {
            if staysPhoto {
                SetupDrawer(
                    title: PersonalBodyOutlineCopy.stays, detail: PersonalBodyOutlineCopy.staysDetail,
                    main: SetupAction(title: PersonalBodyOutlineCopy.gotIt, identifier: "personal_body_got_it") { dismiss() }
                )
            } else {
                offer
            }
        }
        .onDisappear { if !isAnswered { keepAsPhoto() } }
    }

    private var offer: some View {
        SetupDrawer(
            title: PersonalBodyOutlineCopy.title,
            detail: PersonalBodyEstimate.benefitCopy,
            main: SetupAction(title: PersonalBodyOutlineCopy.drawIt, identifier: "personal_body_draw", action: draw),
            quiet: SetupAction(title: PersonalBodyOutlineCopy.notNow, identifier: "personal_body_label_skip") { dismiss() }
        ) {
            HomeV2Tabs(
                items: [
                    .init(id: .front, title: PhotoPose.front.title, identifier: "personal_body_label_front"),
                    .init(id: .side, title: PhotoPose.side.title, identifier: "personal_body_label_side"),
                    .init(id: .back, title: PhotoPose.back.title, identifier: "personal_body_label_back")
                ],
                selection: $pose
            )
            .padding(.top, HomeV2Tokens.Space.row)
        }
        .disabled(isDrawing)
        .opacity(isDrawing ? 0.6 : 1)
    }

    private var identity: PersonalBodyIdentity {
        PersonalBodyIdentity(accountId: request.accountId, bodyId: "\(request.accountId).body", frame: frame)
    }

    private func draw() {
        guard !isDrawing else { return }
        isDrawing = true
        isAnswered = true
        let request = request
        let view = pose
        let identity = identity
        let keepsAppearance = PhotographicAppearancePolicy.isEnabled()
        Task {
            var capture = await PersonalBodyPoseReader.read(image: request.image, view: view)
            capture.id = "\(view.rawValue)-\(request.id)"
            capture.accountId = request.accountId
            capture.photoId = request.id
            capture.sessionId = request.sessionId
            capture.effectiveDate = PersonalBodyDay.key(request.date)
            let receipt = await PersonalBodyEstimateStore.shared.record(
                capture, identity: identity, now: PersonalBodyClock.now, deadline: PersonalBodyClock.deadline
            )
            if keepsAppearance, let source = request.image.cgImage {
                await cacheAppearance(
                    source: source, view: view, account: request.accountId, photo: request.id,
                    date: capture.effectiveDate, quality: capture.quality
                )
            }
            isDrawing = false
            if receipt.journey == "estimate" {
                HapticManager.shared.successAction()
                dismiss()
            } else {
                staysPhoto = true
            }
        }
    }

    private func cacheAppearance(
        source: CGImage,
        view: PersonalBodyViewKind,
        account: String,
        photo: String,
        date: String,
        quality: PersonalBodyCaptureQuality
    ) async {
        guard let snapshot = await PersonalBodyEstimateStore.shared.acceptedSnapshot(
            accountId: account, effectiveDate: date
        ) else { return }
        let tones = await Task.detached(priority: .utility) {
            PhotographicAppearanceSampler.tones(cgImage: source, count: PhotographicAppearance.cellsPerRegion)
        }.value
        guard let tones else { return }
        let sample = PhotographicAppearanceSample(
            accountId: account,
            photoId: photo,
            view: view.rawValue,
            effectiveDate: date,
            captureDate: date,
            framingId: PhotographicAppearance.framingId,
            quality: quality.rawValue,
            samples: tones,
            sourceDigest: tones.map { String(format: "%.3f", $0) }.joined(separator: ",")
        )
        let geometry = PhotographicAppearanceGeometry(
            snapshotId: snapshot.id,
            accountId: snapshot.accountId,
            bodyId: snapshot.bodyId,
            effectiveDate: snapshot.effectiveDate,
            captureDate: date,
            modelId: snapshot.modelId,
            modelVersion: snapshot.modelVersion,
            topologyId: snapshot.topologyId,
            rigId: snapshot.rigId,
            framingId: PhotographicAppearance.framingId,
            shape: snapshot.shape
        )
        _ = await PhotographicAppearanceStore.shared.remember(sample, geometry: geometry)
    }

    private func keepAsPhoto() {
        isAnswered = true
        let capture = PersonalBodyCapture(
            id: "diary-\(request.id)", accountId: request.accountId, photoId: request.id, sessionId: nil,
            view: .diary, effectiveDate: PersonalBodyDay.key(request.date), quality: .supported,
            torsoWidth: nil, torsoDepth: nil, dexaBodyFat: nil, dexaDate: nil
        )
        let identity = identity
        Task {
            _ = await PersonalBodyEstimateStore.shared.record(
                capture, identity: identity, now: PersonalBodyClock.now, deadline: PersonalBodyClock.deadline
            )
        }
    }
}

private enum PersonalBodyClock {
    static var now: Int { Int(Date().timeIntervalSince1970 * 1_000) }
    static var deadline: Int { now + 2_000 }
}
