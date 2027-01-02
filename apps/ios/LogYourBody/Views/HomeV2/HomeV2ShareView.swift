//
// HomeV2ShareView.swift
// LogYourBody
//
import SwiftUI

/// A before and after card, with what goes on it right under it. Faces come
/// off unless the person says otherwise.
struct HomeV2ShareView: View {
    let bodyMetrics: [BodyMetrics]
    let pair: HomeV2PhotoPair
    let formatters: HomeV2Formatters
    let onCancel: () -> Void
    /// Swap the photo that didn't load.
    let onPick: (HomeV2PhotoSide) -> Void

    @State private var showsNumbers = true
    @State private var showsDates = true
    @State private var cropsFace = true
    @State private var loadAttempt = 0
    @State private var showsProblem = false
    @State private var sideToPick: HomeV2PhotoSide?
    @State private var photos = HomeV2SharePhotoLoader()

    private var before: BodyMetrics? { bodyMetrics.indices.contains(pair.before) ? bodyMetrics[pair.before] : nil }
    private var after: BodyMetrics? { bodyMetrics.indices.contains(pair.after) ? bodyMetrics[pair.after] : nil }

    private var card: HomeV2ShareCard {
        HomeV2ShareCard(
            before: .init(image: photos.beforePlate, removesTop: cropsFace ? photos.beforeCrop : 0),
            after: .init(image: photos.afterPlate, removesTop: cropsFace ? photos.afterCrop : 0),
            number: showsNumbers ? weightDelta.map { HomeV2PhotoCopy.signed($0) } : nil,
            unit: formatters.weightUnit,
            detail: HomeV2ShareCard.detail(from: before?.date, to: after?.date, showsDates: showsDates)
        )
    }

    var body: some View {
        let image = photos.state == .ready ? renderedCard() : nil
        return VStack(spacing: 0) {
            header
            ScrollView {
                VStack(spacing: 0) {
                    card
                        .shadow(color: .black.opacity(0.5), radius: 24, y: 12)
                        .padding(.vertical, HomeV2Tokens.Space.margin)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Share card")
                        .accessibilityValue(spokenCard)
                        .accessibilityIdentifier("home_v2_share_card")
                    HomeV2PanelSwitch(
                        title: HomeV2PhotoCopy.showNumbers, isOn: $showsNumbers,
                        identifier: "home_v2_share_show_numbers", inset: HomeV2Tokens.Space.inset
                    )
                    HomeV2PanelSwitch(
                        title: HomeV2PhotoCopy.showDates, isOn: $showsDates,
                        identifier: "home_v2_share_show_dates", inset: HomeV2Tokens.Space.inset
                    )
                    HomeV2PanelSwitch(
                        title: HomeV2PhotoCopy.cropFace, isOn: $cropsFace,
                        identifier: "home_v2_share_crop", inset: HomeV2Tokens.Space.inset
                    )
                }
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .accessibilityIdentifier("home_v2_share_scroll")
            shareButton(image: image)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.horizontal, HomeV2Tokens.MainAction.trailing)
                .padding(.top, HomeV2Tokens.Space.tight)
                .padding(.bottom, CheckInLayout.actionBottom)
        }
        .readerWidth(.form)
        .background(HomeV2Tokens.Colors.canvas.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .task(id: "\(pair.id)-\(before?.photoUrl ?? "")-\(after?.photoUrl ?? "")-\(loadAttempt)") {
            await photos.load(beforeURL: before?.photoUrl, afterURL: after?.photoUrl)
            if !Task.isCancelled, photos.state == .failed { showsProblem = true }
        }
        .sheet(isPresented: $showsProblem, onDismiss: {
            if let sideToPick { onPick(sideToPick) }
        }, content: { problem })
    }

    private var header: some View {
        HomeV2ScreenHeader(title: HomeV2PhotoCopy.share, titleIdentifier: "home_v2_share") {
            HomeV2HeaderIconButton(
                systemImage: "xmark", label: HomeV2PhotoCopy.close, identifier: "home_v2_share_cancel", action: onCancel
            )
        } trailing: {
            EmptyView()
        }
    }

    private var problem: some View {
        SetupDrawer(
            title: HomeV2PhotoCopy.onePhotoDidNotLoad,
            detail: HomeV2PhotoCopy.onePhotoDidNotLoadDetail,
            main: SetupAction(title: HomeV2PhotoCopy.tryAgain, identifier: "home_v2_share_retry") {
                showsProblem = false
                loadAttempt += 1
            },
            quiet: SetupAction(title: HomeV2PhotoCopy.pickAnother, identifier: "home_v2_share_pick_another") {
                sideToPick = photos.beforePlate == nil ? .first : .second
                showsProblem = false
            }
        )
    }

    @ViewBuilder
    private func shareButton(image: Image?) -> some View {
        if let image {
            ShareLink(
                item: image,
                preview: SharePreview(HomeV2PhotoCopy.shareProgress, image: image)
            ) {
                HomeV2SmallLabel(title: HomeV2PhotoCopy.share)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("home_v2_share_action")
        } else if photos.state == .loading {
            HomeV2SmallButton(
                title: HomeV2PhotoCopy.makingCard, isBusy: true, isEnabled: false, identifier: "home_v2_share_action"
            ) {}
        } else {
            VStack(alignment: .trailing, spacing: 0) {
                if photos.state == .ready {
                    Text("\(HomeV2PhotoCopy.cardNotMade). \(HomeV2PhotoCopy.cardNotMadeDetail)")
                        .scaledSystemFont(size: HomeV2Tokens.TypeSize.secondary, relativeTo: .subheadline)
                        .foregroundStyle(HomeV2Tokens.Colors.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityIdentifier("home_v2_share_error")
                }
                HomeV2SmallButton(title: HomeV2PhotoCopy.tryAgain, identifier: "home_v2_share_try_again") {
                    loadAttempt += 1
                }
            }
        }
    }

    private var spokenCard: String {
        var parts: [String] = []
        if showsDates, let before, let after {
            parts.append("Before \(HomeV2PhotoDate.text(before.date)); after \(HomeV2PhotoDate.text(after.date))")
        } else if let before, let after {
            parts.append(HomeV2PhotoCopy.days(HomeV2ShareCard.days(from: before.date, to: after.date)))
        }
        if showsNumbers, let change = HomeV2PhotoCopy.change(weightDelta, unit: formatters.weightUnit) {
            parts.append(change)
        }
        parts.append(cropsFace ? "Faces left out" : "Faces may show")
        return parts.joined(separator: ". ")
    }

    private var weightDelta: Double? {
        guard let before, let after, let now = formatters.weightValue(after),
              let then = formatters.weightValue(before) else { return nil }
        return now - then
    }

    @MainActor
    private func renderedCard() -> Image? {
        let renderer = ImageRenderer(content: card)
        renderer.scale = 3
        guard let rendered = renderer.uiImage else { return nil }
        return Image(uiImage: rendered)
    }
}

/// Draw through UIKit so preview and export use the same complete crop,
/// including EXIF orientation, with no uncovered strip at the bottom.
enum HomeV2ShareCropper {
    static func crop(_ image: UIImage, to size: CGSize, removingTop fraction: CGFloat) -> UIImage {
        guard size.width > 0, size.height > 0 else { return image }
        let rect = HomeV2ShareCropPolicy.drawRect(imageSize: image.size, in: size, removingTop: fraction)
        return UIGraphicsImageRenderer(size: size).image { _ in
            image.draw(in: rect)
        }
    }
}

@MainActor
@Observable
final class HomeV2SharePhotoLoader {
    enum State { case loading, ready, failed }

    private(set) var state: State = .loading
    private(set) var beforePlate: UIImage?
    private(set) var afterPlate: UIImage?
    /// How much of each photo's top has to go to leave the face out.
    private(set) var beforeCrop = HomeV2ShareCropPolicy.topFraction
    private(set) var afterCrop = HomeV2ShareCropPolicy.topFraction
    private var requestID = UUID()

    func load(
        beforeURL: String?,
        afterURL: String?,
        plate: (String) async -> UIImage? = HomeV2SharePhotoLoader.plate,
        faceCrop: (UIImage) async -> CGFloat = HomeV2FaceFinder.fraction(in:)
    ) async {
        let request = UUID()
        requestID = request
        state = .loading
        beforePlate = nil
        afterPlate = nil
        guard let beforeURL, let afterURL else {
            state = .failed
            return
        }
        let before = await plate(beforeURL)
        guard !Task.isCancelled, request == requestID else { return }
        let after = await plate(afterURL)
        guard !Task.isCancelled, request == requestID else { return }
        guard let before, let after else {
            (beforePlate, afterPlate) = (before, after)
            state = .failed
            return
        }
        let crops = (await faceCrop(before), await faceCrop(after))
        guard !Task.isCancelled, request == requestID else { return }
        (beforeCrop, afterCrop) = crops
        (beforePlate, afterPlate) = (before, after)
        state = .ready
    }

    private static func plate(for urlString: String) async -> UIImage? {
        if let cached = SubjectPlateStore.shared.cachedPlate(for: urlString) { return cached }
        guard let image = await ImageCacheService.shared.loadImage(from: urlString) else { return nil }
        return await SubjectPlateStore.shared.plate(for: urlString, image: image) ?? image
    }
}
