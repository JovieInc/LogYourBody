//
// HomeV2PhotoViewer.swift
// LogYourBody
//
import SwiftUI

/// Formatting the viewer borrows from the dashboard so values read exactly as
/// they do on Home.
struct HomeV2Formatters {
    let dateText: (BodyMetrics) -> String
    let weightText: (BodyMetrics) -> String
    let weightValue: (BodyMetrics) -> Double?
    let bodyFatText: (BodyMetrics) -> String
    var bodyFatValue: (BodyMetrics) -> Double? = { $0.bodyFatPercentage }
    var ffmiValue: (BodyMetrics) -> Double? = { _ in nil }
    let weightUnit: String
}

enum HomeV2PhotoIndex {
    static func photoIndices(in bodyMetrics: [BodyMetrics]) -> [Int] {
        bodyMetrics.indices.filter { PhotoTimelineHUDPolicy.hasUsablePhoto(bodyMetrics[$0]) }
    }

    /// Photo indices oldest first, the order the ruler, compare and timelapse use.
    static func chronologicalPhotoIndices(in bodyMetrics: [BodyMetrics]) -> [Int] {
        photoIndices(in: bodyMetrics).sorted { bodyMetrics[$0].date < bodyMetrics[$1].date }
    }

    /// The earliest day with a photo, so change reads "since <first photo>".
    static func firstPhotoIndex(in bodyMetrics: [BodyMetrics]) -> Int? {
        photoIndices(in: bodyMetrics).min { bodyMetrics[$0].date < bodyMetrics[$1].date }
    }
}

/// One photo, edge to edge, with its day on top, its numbers under it and the
/// rest of the photos in a strip. Nothing is drawn over the person.
struct HomeV2PhotoViewer: View {
    let bodyMetrics: [BodyMetrics]
    @Binding var selectedIndex: Int
    let formatters: HomeV2Formatters
    /// A photo just added that an outline could come from, offered once here.
    @Binding var outline: PersonalBodyOutlineRequest?
    let onClose: () -> Void
    let onTool: (HomeV2PhotoTool) -> Void

    @Environment(\.displayScale) private var displayScale
    @State private var showsTools = false
    @State private var offeredOutline: PersonalBodyOutlineRequest?
    @State private var pendingTool: HomeV2PhotoTool?
    @State private var failed: Set<Int> = []
    @State private var attempts: [Int: Int] = [:]

    private var photoIndices: [Int] { HomeV2PhotoIndex.photoIndices(in: bodyMetrics) }
    private var chronological: [Int] { HomeV2PhotoIndex.chronologicalPhotoIndices(in: bodyMetrics) }

    private var current: BodyMetrics? {
        bodyMetrics.indices.contains(selectedIndex) ? bodyMetrics[selectedIndex] : nil
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            GeometryReader { geometry in
                ScrollView {
                    HomeV2ViewerContentLayout(viewport: geometry.size) {
                        GeometryReader { stage in
                            photoStage(size: stage.size)
                        }
                        VStack(spacing: HomeV2Tokens.Space.margin) {
                            if let current {
                                HomeV2PhotoNumbers(items: numbers(for: current))
                            }
                            strip
                        }
                        .padding(.vertical, HomeV2Tokens.Space.compact)
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                .accessibilityIdentifier("home_v2_viewer_scroll")
            }
        }
        .readerWidth(.media)
        .background(Color.black.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .task(id: current?.id) { await offerOutline() }
        .sheet(item: $offeredOutline) { PersonalBodyOutlineDrawer(request: $0) }
        .sheet(isPresented: $showsTools, onDismiss: {
            guard let tool = pendingTool else { return }
            pendingTool = nil
            onTool(tool)
        }, content: {
            HomeV2PhotoToolsSheet(
                photoCount: photoIndices.count,
                onSelect: { tool in
                    // The strip under the photo already is the timeline.
                    if tool != .timeline { pendingTool = tool }
                    showsTools = false
                },
                onClose: { showsTools = false }
            )
        })
    }

    /// Waits for the photo to be seen before asking about it.
    private func offerOutline() async {
        guard let waiting = outline, waiting.id == current?.id else { return }
        try? await Task.sleep(for: .milliseconds(600))
        guard !Task.isCancelled, !showsTools else { return }
        outline = nil
        offeredOutline = waiting
    }

    private var header: some View {
        HomeV2ScreenHeader(
            title: current.map { HomeV2PhotoDate.text($0.date) } ?? HomeV2PhotoCopy.photos,
            titleIdentifier: "home_v2_viewer_date"
        ) {
            HomeV2HeaderIconButton(
                systemImage: "arrow.left", label: HomeV2PhotoCopy.back, identifier: "home_v2_viewer_close", action: onClose
            )
        } trailing: {
            HomeV2PhotoToolsButton(identifier: "home_v2_viewer_tools") { showsTools = true }
        }
    }

    private var strip: some View {
        HomeV2PhotoStrip(
            photoURLs: chronological.map { bodyMetrics[$0].photoUrl },
            dates: chronological.map { bodyMetrics[$0].date },
            selected: max(position(of: selectedIndex) - 1, 0),
            onSelect: { position in
                guard chronological.indices.contains(position) else { return }
                selectedIndex = chronological[position]
            }
        )
    }

    private func photoStage(size: CGSize) -> some View {
        let height = min(size.height, size.width / HomeV2PhotoLayout.stageRatio)
        let photoSize = CGSize(width: size.width, height: height)
        return ZStack {
            HomeV2PhotoScrubber(
                values: chronological, selection: $selectedIndex, width: size.width,
                canActivate: photoIndices.contains(selectedIndex),
                isNavigating: showsTools || pendingTool != nil, identifier: "home_v2_viewer"
            ) { isScrubbing in
                plates(size: photoSize, isScrubbing: isScrubbing)
                    .frame(width: size.width, height: size.height)
                    .task(id: isScrubbing ? "scrub" : "ready-\(selectedIndex)") {
                        guard !isScrubbing else { return }
                        await precomputeViewerWindow(photoSize)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(current.map { "Progress photo, \(HomeV2PhotoDate.text($0.date))" } ?? "Progress photo")
                    .accessibilityValue(HomeV2Copy.photoPosition(position(of: selectedIndex), of: photoIndices.count))
                    .accessibilityIdentifier("home_v2_viewer_stage")
            }
            if failed.contains(selectedIndex) {
                HomeV2PhotoDidNotLoad {
                    failed.remove(selectedIndex)
                    attempts[selectedIndex, default: 0] += 1
                }
            }
        }
        .frame(width: size.width, height: size.height)
    }

    @ViewBuilder
    private func plates(size: CGSize, isScrubbing: Bool) -> some View {
        if isScrubbing, let current {
            SubjectPlateView(urlString: current.photoUrl ?? "", size: size, preparedOnly: true)
        } else {
            TabView(selection: $selectedIndex) {
                ForEach(photoIndices, id: \.self) { index in
                    SubjectPlateView(
                        urlString: bodyMetrics[index].photoUrl ?? "", size: size,
                        attempt: attempts[index] ?? 0,
                        onLoaded: { loaded in
                            if loaded { failed.remove(index) } else { failed.insert(index) }
                        }
                    )
                    .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
        }
    }

    private func precomputeViewerWindow(_ target: CGSize) async {
        guard let position = chronological.firstIndex(of: selectedIndex) else { return }
        let urls = BodyPhotoPreparationPlan.neighborURLs(
            around: position,
            urls: chronological.map { bodyMetrics[$0].photoUrl }
        )
        guard let pixels = ProgressPhotoImagePipeline.targetMaxPixelSize(points: target, scale: displayScale) else {
            return
        }
        for url in urls {
            guard !Task.isCancelled else { return }
            if SubjectPlateStore.shared.scrubImage(for: url, target: target) != nil { continue }
            guard let image = await ImageCacheService.shared.loadImage(from: url, maxPixelSize: pixels),
                  !Task.isCancelled else { continue }
            _ = await SubjectPlateStore.shared.prepare(
                urlString: url, image: image, target: target, retaining: urls
            )
        }
    }

    private func numbers(for metric: BodyMetrics) -> [HomeV2PhotoNumbers.Item] {
        var items: [HomeV2PhotoNumbers.Item] = []
        if formatters.weightValue(metric) != nil {
            items.append(.init(
                id: "weight", title: HomeV2ContextCopy.weight,
                value: "\(formatters.weightText(metric)) \(formatters.weightUnit)"
            ))
        }
        if formatters.bodyFatValue(metric) != nil {
            items.append(.init(id: "body_fat", title: HomeV2ContextCopy.bodyFat, value: formatters.bodyFatText(metric)))
        }
        if let ffmi = formatters.ffmiValue(metric) {
            items.append(.init(id: "ffmi", title: HomeV2ContextCopy.ffmi, value: String(format: "%.1f", ffmi)))
        }
        return items
    }

    private func position(of index: Int) -> Int {
        (chronological.firstIndex(of: index) ?? 0) + 1
    }
}

/// Uses the numbers' own height so large text never loses space to the photo.
/// Larger content scrolls while the back and tools controls stay visible.
private struct HomeV2ViewerContentLayout: Layout {
    let viewport: CGSize

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? viewport.width
        let heights = heights(width: width, subviews: subviews)
        return CGSize(width: width, height: max(viewport.height, heights.photo + heights.details))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 2 else { return }
        let heights = heights(width: bounds.width, subviews: subviews)
        subviews[0].place(
            at: bounds.origin, anchor: .topLeading,
            proposal: ProposedViewSize(width: bounds.width, height: heights.photo)
        )
        subviews[1].place(
            at: CGPoint(x: bounds.minX, y: bounds.minY + heights.photo), anchor: .topLeading,
            proposal: ProposedViewSize(width: bounds.width, height: heights.details)
        )
    }

    private func heights(width: CGFloat, subviews: Subviews) -> (photo: CGFloat, details: CGFloat) {
        guard subviews.count == 2 else { return (0, 0) }
        let details = subviews[1].sizeThatFits(ProposedViewSize(width: width, height: nil)).height
        let photo = min(
            width / HomeV2PhotoLayout.stageRatio,
            max(HomeV2PhotoLayout.minimumStage, viewport.height - details)
        )
        return (photo, details)
    }
}
