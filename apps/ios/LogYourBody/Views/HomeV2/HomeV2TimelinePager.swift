import SwiftUI
import UIKit.UIGestureRecognizerSubclass

/// The existing timeline pager, displaying the approved original-photo/data card.
struct HomeV2TimelinePager: View {
    let snapshot: HomeV2TimelinePolicy.Snapshot
    @Binding var selectedID: HomeV2TimelinePolicy.EntryID
    let size: CGSize
    let unit: String
    let dateText: (BodyMetrics) -> String
    let onOpenPhoto: () -> Void
    var onAddPhoto: () -> Void = {}
    var isNavigating = false
    /// Slice 1 metric-axis order (oldest/lowest first). Nil keeps chronological scrub.
    var scrubOrder: [HomeV2TimelinePolicy.EntryID]?
    var bodyDisplays: [String: PersonalBodyDisplay] = [:]
    var bodyEstimateEnabled = false
    var appearanceDisplays: [String: PhotographicAppearanceDisplay] = [:]
    var appearanceEnabled = false
    @State private var bodyYaw = 0.0
    @State private var bodyScale = 1.0
    @AppStorage("personal_body_stage_mode") private var bodyMode = "photo"
    @Environment(\.displayScale) private var displayScale

    private var orderedIDs: [HomeV2TimelinePolicy.EntryID] {
        scrubOrder ?? snapshot.metrics.reversed().map(HomeV2TimelinePolicy.EntryID.init)
    }

    private var orderedMetrics: [BodyMetrics] {
        orderedIDs.compactMap { snapshot.metric(for: $0) }
    }

    var body: some View {
        HomeV2PhotoScrubber(
            values: orderedIDs,
            selection: $selectedID, width: size.width,
            canActivate: snapshot.metric(for: selectedID).map(PhotoTimelineHUDPolicy.hasUsablePhoto) ?? false,
            isNavigating: isNavigating, identifier: "home_v2_photo"
        ) { isScrubbing in
            Group {
                if isScrubbing, let metric = snapshot.metric(for: selectedID) {
                    page(for: metric, openPhoto: {}, onAddPhoto: onAddPhoto, preparedOnly: true)
                } else {
                    TabView(selection: $selectedID) {
                        ForEach(orderedMetrics) { metric in
                            page(for: metric, openPhoto: onOpenPhoto, onAddPhoto: onAddPhoto)
                                .tag(HomeV2TimelinePolicy.EntryID(metric))
                                .accessibilityHidden(HomeV2TimelinePolicy.EntryID(metric) != selectedID)
                        }
                    }
                    .tabViewStyle(.page(indexDisplayMode: .never))
                    .frame(width: size.width, height: size.height)
                }
            }
            .task(id: isScrubbing ? "scrub" : "ready-\(selectedID.record)") {
                guard !isScrubbing else { return }
                await precomputeAdjacent()
            }
        }
        .frame(width: size.width, height: size.height)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Body timeline")
        .accessibilityValue(accessibilityValueText)
        .accessibilityHint(
            scrubOrder == nil
                ? "Adjust up for newer entries or down for older entries"
                : "Adjust to move along the selected metric axis"
        )
        .accessibilityIdentifier("home_v2_timeline_pager")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: adjust(forward: true)
            case .decrement: adjust(forward: false)
            @unknown default: break
            }
        }
    }

    private var accessibilityValueText: String {
        let position = orderedIDs.firstIndex(of: selectedID).map { $0 + 1 } ?? 1
        return "Entry \(position) of \(orderedIDs.count)"
    }

    private func adjust(forward: Bool) {
        if let scrubOrder {
            if let next = UnifiedTimelinePolicy.stepped(
                from: selectedID, in: scrubOrder, forward: forward
            ) {
                selectedID = next
            }
            return
        }
        if let next = snapshot.adjusted(selectedID, newer: forward) { selectedID = next }
    }

    /// Settled selection only. A scrub frame reads `scrubImage` and does not reach this.
    private func precomputeAdjacent() async {
        let ordered = orderedMetrics
        guard let index = ordered.firstIndex(where: { HomeV2TimelinePolicy.EntryID($0) == selectedID }) else { return }
        let urls = BodyPhotoPreparationPlan.neighborURLs(around: index, urls: ordered.map(\.photoUrl))
        guard let pixels = ProgressPhotoImagePipeline.targetMaxPixelSize(points: size, scale: displayScale) else {
            return
        }
        for url in urls {
            guard !Task.isCancelled else { return }
            if SubjectPlateStore.shared.scrubImage(for: url, target: size) != nil { continue }
            guard let image = await ImageCacheService.shared.loadImage(from: url, maxPixelSize: pixels),
                  !Task.isCancelled else { continue }
            _ = await SubjectPlateStore.shared.prepare(
                urlString: url, image: image, target: size, retaining: urls
            )
        }
    }

    private func page(
        for metric: BodyMetrics,
        openPhoto: @escaping () -> Void,
        onAddPhoto: @escaping () -> Void = {},
        preparedOnly: Bool = false
    ) -> some View {
        HomeV2TimelinePage(
            metric: metric,
            metrics: snapshot.metrics,
            size: size,
            unit: unit,
            dateText: dateText(metric),
            onOpenPhoto: openPhoto,
            onAddPhoto: onAddPhoto,
            preparedOnly: preparedOnly,
            bodyMode: $bodyMode,
            bodyYaw: $bodyYaw,
            bodyScale: bodyScale,
            bodyDisplays: bodyDisplays,
            bodyEstimateEnabled: bodyEstimateEnabled,
            appearanceDisplays: appearanceDisplays,
            appearanceEnabled: appearanceEnabled
        )
    }
}

/// Image bytes are displayed only for their exact owner/URL. A replacement or
/// failed load keeps the selected record's real-data fallback, never the previous photo.
struct HomeV2TimelinePage: View {
    let metric: BodyMetrics
    let metrics: [BodyMetrics]
    let size: CGSize
    let unit: String
    let dateText: String
    let onOpenPhoto: () -> Void
    var onAddPhoto: () -> Void = {}
    var preparedOnly = false
    @Binding var bodyMode: String
    @Binding var bodyYaw: Double
    let bodyScale: Double
    let bodyDisplays: [String: PersonalBodyDisplay]
    let bodyEstimateEnabled: Bool
    let appearanceDisplays: [String: PhotographicAppearanceDisplay]
    let appearanceEnabled: Bool
    @State private var editorialPhoto: (key: String, image: UIImage?)?
    @State private var showsRetry = false
    @Environment(\.displayScale) private var displayScale

    private var selectedOutline: PersonalBodyDisplay? {
        bodyDisplays[PersonalBodyDay.key(metric.date)]
    }

    private var drawableAppearance: PhotographicAppearanceDisplay? {
        guard appearanceEnabled else { return nil }
        return appearanceDisplays[PersonalBodyDay.key(metric.date)]
    }

    private var stageMode: String {
        if bodyMode == "appearance", drawableAppearance == nil { return "photo" }
        return bodyMode
    }

    private var drawableOutline: PersonalBodyShape? {
        guard bodyEstimateEnabled, let selectedOutline else { return nil }
        let canDraw = selectedOutline.kind == "settled" || selectedOutline.kind == "transitional"
        return canDraw ? selectedOutline.shape : nil
    }

    var body: some View {
        Group {
            if PhotoTimelineHUDPolicy.hasUsablePhoto(metric), let photoURL = metric.photoUrl {
                photo(url: photoURL)
            } else {
                HomeV2DataHero(
                    metric: metric,
                    metrics: metrics,
                    unit: unit,
                    showsTorso: !showsAlternateBody
                )
                    .frame(width: size.width, height: size.height)
                    .accessibilityIdentifier("home_v2_metric_first")
            }
        }
        .homeV2ReservedStage(size)
        .overlay { estimateCanvas }
        .overlay(alignment: .top) { estimateMode }
        .overlay(alignment: .bottom) { estimateFallback }
        .overlay(alignment: .bottom) {
            if !PhotoTimelineHUDPolicy.hasUsablePhoto(metric) {
                HomeV2AddPhotoButton(action: onAddPhoto)
                    .padding(.bottom, HomeV2Tokens.Space.tight)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home_v2_editorial_card")
        .id(HomeV2TimelinePolicy.EntryID(metric))
    }

    private var showsAlternateBody: Bool {
        (stageMode == "estimate" && drawableOutline != nil) ||
            (stageMode == "appearance" && drawableAppearance != nil)
    }

    @ViewBuilder
    private var estimateCanvas: some View {
        if stageMode == "appearance", let appearance = drawableAppearance {
            PhotographicAppearanceCanvas(display: appearance, yaw: $bodyYaw)
        } else if stageMode == "estimate", let shape = drawableOutline {
            PersonalBodyCanvas(
                shape: shape,
                label: selectedOutline?.label ?? "Saved date",
                yaw: $bodyYaw,
                scale: bodyScale
            )
        }
    }

    @ViewBuilder
    private var estimateMode: some View {
        if drawableOutline != nil || drawableAppearance != nil {
            PersonalBodyModeControl(mode: stageMode, showsAppearance: drawableAppearance != nil) { bodyMode = $0 }
                .padding(8)
        }
    }

    @ViewBuilder
    private var estimateFallback: some View {
        if bodyEstimateEnabled, stageMode == "estimate", drawableOutline == nil {
            Text(selectedOutline?.label ?? "Estimate unavailable for this date")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(HomeV2Tokens.Colors.ink)
                .padding(.horizontal, 8)
                .frame(minHeight: JovieTokens.minimumHitTarget)
                .background(Color.black.opacity(0.35), in: Capsule(style: .continuous))
                .padding(8)
                .accessibilityIdentifier("personal_body_fallback")
                .allowsHitTesting(false)
        }
    }

    private func photo(url: String) -> some View {
        let key = metric.userId + "|" + url
        let failed = editorialPhoto?.key == key && editorialPhoto?.image == nil
        return ZStack(alignment: .top) {
            if let snapshot = editorialPhoto, snapshot.key == key, let image = snapshot.image {
                Image(uiImage: image).resizable().scaledToFill()
                    .frame(width: size.width, height: size.height)
                    .clipped()
                    .overlay(alignment: .bottomLeading) { compositionOverlay }
                    .overlay(alignment: .topTrailing) {
                        if showsRetry {
                            BodyPhotoRetryButton { Task { await retry(url: url) } }
                                .padding(HomeV2Tokens.Space.tight)
                        }
                    }
            } else {
                HomeV2DataHero(metric: metric, metrics: metrics, unit: unit, showsTorso: false)
                if !failed {
                    Text("Loading photo…")
                        .scaledSystemFont(size: HomeV2Tokens.TypeSize.caption, relativeTo: .footnote)
                        .foregroundStyle(HomeV2Tokens.Colors.ink)
                        .padding(HomeV2Tokens.Space.tight)
                        .background(HomeV2Tokens.Colors.shell)
                        .allowsHitTesting(false)
                }
            }
        }
        .homeV2ReservedStage(size)
        .clipped()
        .contentShape(Rectangle())
        .gesture(HomeV2PhotoTap(onTap: onOpenPhoto))
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, onOpenPhoto)
        .accessibilityLabel((failed ? "Photo unavailable. Saved measurements shown. " : "Progress photo, ") +
                            "\(dateText). \(HomeV2TimelinePolicy.bodyFatSentence(for: metric))")
        .accessibilityHint("Open the photo")
        .accessibilityIdentifier("home_v2_photo_stage")
        .accessibilityAction(named: Text(HomeV2PhotoCopy.retryFraming)) {
            guard showsRetry else { return }
            Task { await retry(url: url) }
        }
        .modifier(HomeV2PhotoLoadFailureChrome(failed: failed) {
            Task { await retry(url: url) }
        })
        .task(id: "\(key)|\(photoPixels)") { await load(url: url, key: key) }
    }

    private func load(url: String, key: String) async {
        if HomeV2StageReservation.photoLoadFailedFixture {
            editorialPhoto = (key, nil)
            showsRetry = false
            return
        }
        if preparedOnly {
            showsRetry = false
            if let prepared = SubjectPlateStore.shared.scrubImage(for: url, target: size) {
                editorialPhoto = (key, prepared)
            }
            return
        }
        if let prepared = SubjectPlateStore.shared.scrubImage(for: url, target: size) {
            editorialPhoto = (key, prepared)
            showsRetry = SubjectPlateStore.shared.maskRetry(for: url)?.canRetry == true
            return
        }
        guard let pixels = ProgressPhotoImagePipeline.targetMaxPixelSize(points: size, scale: displayScale) else {
            return
        }
        let image = await ImageCacheService.shared.loadImage(from: url, maxPixelSize: pixels)
        guard !Task.isCancelled else { return }
        guard let image else {
            editorialPhoto = (key, nil)
            return
        }
        let plate = await SubjectPlateStore.shared.prepare(urlString: url, image: image, target: size)
        guard !Task.isCancelled else { return }
        editorialPhoto = (key, plate ?? image)
        showsRetry = SubjectPlateStore.shared.maskRetry(for: url)?.canRetry == true
    }

    private var photoPixels: Int {
        ProgressPhotoImagePipeline.targetMaxPixelSize(points: size, scale: displayScale) ?? 0
    }

    private func retry(url: String) async {
        SubjectPlateStore.shared.invalidatePrepared(urlString: url, target: size)
        editorialPhoto = nil
        showsRetry = false
        await load(url: url, key: metric.userId + "|" + url)
    }

    private var compositionOverlay: some View {
        VStack(alignment: .leading, spacing: HomeV2Tokens.Space.tight) {
            if let reading = HomeV2EditorialPolicy.bodyFat(in: metric) {
                Text("Body fat")
                    .scaledSystemFont(size: HomeV2Tokens.TypeSize.title, relativeTo: .headline)
                Text(String(format: "%.1f%%", reading.percentage))
                    .scaledSystemFont(size: 60, weight: .semibold, relativeTo: .largeTitle)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Text(reading.caption)
                    .scaledSystemFont(size: HomeV2Tokens.TypeSize.caption, relativeTo: .footnote)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .foregroundStyle(.white)
        .padding(HomeV2Tokens.Space.margin)
        .padding(.top, 44)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            LinearGradient(colors: [.clear, .black.opacity(0.85)], startPoint: .top, endPoint: .bottom)
        }
        .allowsHitTesting(false)
    }
}

/// A real tap recognizer fails when the finger drags. A plain button can activate
/// at release during a horizontal card gesture before the pager has taken over.
private struct HomeV2PhotoTap: UIGestureRecognizerRepresentable {
    let onTap: () -> Void

    func makeUIGestureRecognizer(context: Context) -> UITapGestureRecognizer {
        UITapGestureRecognizer()
    }

    func handleUIGestureRecognizerAction(
        _ recognizer: UITapGestureRecognizer,
        context: Context
    ) {
        if recognizer.state == .ended { onTap() }
    }
}
