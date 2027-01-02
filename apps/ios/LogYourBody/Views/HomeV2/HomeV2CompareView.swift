//
// HomeV2CompareView.swift
// LogYourBody
//
import SwiftUI

/// Two photos, three ways to look at them, and the change between the days.
/// A day's tile swaps the photo on its side.
struct HomeV2CompareView: View {
    enum Mode: String, CaseIterable, Identifiable {
        case slider
        case sideBySide
        case overlay

        var id: String { rawValue }

        var title: String {
            switch self {
            case .slider: return HomeV2PhotoCopy.slide
            case .sideBySide: return HomeV2PhotoCopy.sideBySide
            case .overlay: return HomeV2PhotoCopy.overlay
            }
        }
    }

    let bodyMetrics: [BodyMetrics]
    let pair: HomeV2PhotoPair
    let formatters: HomeV2Formatters
    let onClose: () -> Void
    let onShare: () -> Void
    let onPick: (HomeV2PhotoSide) -> Void

    @State private var mode: Mode = .slider
    @State private var split: CGFloat = 0.5
    @State private var fade: CGFloat = 0.5
    @State private var alignment: BodyPhotoAlignment?

    /// The change, the tabs and one more row under the photos.
    private static let below: CGFloat = 200

    private var before: BodyMetrics? { bodyMetrics.indices.contains(pair.before) ? bodyMetrics[pair.before] : nil }
    private var after: BodyMetrics? { bodyMetrics.indices.contains(pair.after) ? bodyMetrics[pair.after] : nil }

    private var days: Int {
        guard let before, let after else { return 0 }
        return Calendar.current.dateComponents([.day], from: before.date, to: after.date).day ?? 0
    }

    /// Only when both photos read clearly, and differently.
    private var mismatch: BodyViewpoint? {
        guard case .honest(.poseMismatch, _, _) = alignment, let before, let after else { return nil }
        return HomeV2PosePolicy.mismatch(
            before: viewpoint(of: before), after: viewpoint(of: after)
        )
    }

    /// Two poses can't lie on top of each other, so they stand beside each other.
    private var shown: Mode { mode == .overlay && mismatch != nil ? .sideBySide : mode }

    var body: some View {
        VStack(spacing: 0) {
            header
            GeometryReader { geometry in
                let stage = HomeV2PhotoLayout.stage(
                    width: geometry.size.width, height: geometry.size.height, below: Self.below
                )
                ScrollView {
                    if let before, let after {
                        VStack(spacing: 0) {
                            stageView(before: before, after: after, size: stage)
                                .task(id: "\(pair.id)|\(Int(stage.width))x\(Int(stage.height))") {
                                    await resolvePose(before: before, after: after, stage: stage)
                                }
                            change(before: before, after: after)
                                .padding(.top, HomeV2Tokens.Space.tight)
                            HomeV2Tabs(
                                items: Mode.allCases.map {
                                    .init(id: $0, title: $0.title, identifier: "home_v2_compare_mode_\($0.rawValue)")
                                },
                                selection: $mode
                            )
                            .padding(.top, HomeV2Tokens.Space.tight)
                            lastRow(before: before, after: after)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .readerWidth(.media)
        .background(Color.black.ignoresSafeArea())
        .preferredColorScheme(.dark)
    }

    private var header: some View {
        HomeV2ScreenHeader(title: HomeV2PhotoCopy.compare, titleIdentifier: "home_v2_compare") {
            HomeV2HeaderIconButton(
                systemImage: "arrow.left", label: HomeV2PhotoCopy.back, identifier: "home_v2_compare_close", action: onClose
            )
        } trailing: {
            HomeV2HeaderIconButton(
                systemImage: "square.and.arrow.up", label: HomeV2PhotoCopy.shareProgress,
                identifier: "home_v2_compare_share", action: onShare
            )
        }
    }

    // MARK: - Photos

    @ViewBuilder
    private func stageView(before: BodyMetrics, after: BodyMetrics, size: CGSize) -> some View {
        switch shown {
        case .slider: slider(before: before, after: after, size: size)
        case .sideBySide: halves(before: before, after: after, size: size)
        case .overlay: overlay(before: before, after: after, size: size)
        }
    }

    private func slider(before: BodyMetrics, after: BodyMetrics, size: CGSize) -> some View {
        ZStack(alignment: .topLeading) {
            SubjectPlateView(urlString: after.photoUrl ?? "", size: size)
            SubjectPlateView(urlString: before.photoUrl ?? "", size: size)
                .mask(alignment: .leading) {
                    Rectangle().frame(width: size.width * split)
                }
            Rectangle()
                .fill(HomeV2Tokens.Colors.ink)
                .frame(width: 1.5, height: size.height)
                .position(x: size.width * split, y: size.height / 2)
            Image(systemName: "arrow.left.and.right")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(HomeV2Tokens.Colors.ctaInk)
                .frame(width: HomeV2PhotoLayout.handle, height: HomeV2PhotoLayout.handle)
                .background(
                    HomeV2Tokens.Colors.ink,
                    in: RoundedRectangle(cornerRadius: HomeV2PhotoLayout.handleRadius, style: .continuous)
                )
                .position(x: size.width * split, y: size.height / 2)
        }
        .frame(width: size.width, height: size.height)
        .contentShape(Rectangle())
        .gesture(HomeV2HorizontalPhotoScrub { position in move(to: position, width: size.width) })
        .simultaneousGesture(SpatialTapGesture().onEnded { move(to: $0.location.x, width: size.width) })
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(stageLabel(before: before, after: after))
        .accessibilityValue("\(Int(split * 100)) percent first photo")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: split = min(split + 0.1, 0.95)
            case .decrement: split = max(split - 0.1, 0.05)
            @unknown default: break
            }
        }
        .accessibilityIdentifier("home_v2_compare_stage")
    }

    private func move(to position: CGFloat, width: CGFloat) {
        guard width > 0 else { return }
        split = min(max(position / width, 0.05), 0.95)
    }

    private func halves(before: BodyMetrics, after: BodyMetrics, size: CGSize) -> some View {
        let half = CGSize(width: max(0, (size.width - HomeV2PhotoLayout.gridGap) / 2), height: size.height)
        return HStack(spacing: HomeV2PhotoLayout.gridGap) {
            SubjectPlateView(urlString: before.photoUrl ?? "", size: half)
            SubjectPlateView(urlString: after.photoUrl ?? "", size: half)
        }
        .frame(width: size.width, height: size.height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(stageLabel(before: before, after: after))
        .accessibilityIdentifier("home_v2_compare_stage")
    }

    private func overlay(before: BodyMetrics, after: BodyMetrics, size: CGSize) -> some View {
        let registration = if case .aligned(let found, _, _) = alignment { Optional(found) } else { BodyPhotoRegistration?.none }
        let blend = BodyPhotoTransition.crossDissolve(
            earlierDate: before.date, earlierID: before.id, laterDate: after.date, laterID: after.id, progress: fade
        )
        // The older photo stays solid underneath, so the middle never goes dark.
        return ZStack {
            SubjectPlateView(urlString: before.photoUrl ?? "", size: size, drawingRegistration: registration)
            SubjectPlateView(urlString: after.photoUrl ?? "", size: size)
                .opacity(blend?.laterOpacity ?? 0.5)
        }
        .frame(width: size.width, height: size.height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(stageLabel(before: before, after: after))
        .accessibilityIdentifier("home_v2_compare_stage")
    }

    private func stageLabel(before: BodyMetrics, after: BodyMetrics) -> String {
        "Photos from \(HomeV2PhotoDate.text(before.date)) and \(HomeV2PhotoDate.text(after.date))"
    }

    // MARK: - Under the photos

    private func change(before: BodyMetrics, after: BodyMetrics) -> some View {
        let weights = (formatters.weightValue(before), formatters.weightValue(after))
        let delta: Double? = if case (let first?, let last?) = weights { last - first } else { nil }
        let words = HomeV2PhotoCopy.change(delta, unit: formatters.weightUnit)
        return HStack(spacing: HomeV2Tokens.Space.tight) {
            dayButton(before.date, side: .first)
            VStack(spacing: 2) {
                if let words {
                    Text(words)
                        .scaledSystemFont(size: HomeV2Tokens.TypeSize.title, weight: .semibold, relativeTo: .body)
                        .foregroundStyle(HomeV2Tokens.Colors.ink)
                }
                Text(HomeV2PhotoCopy.days(days))
                    .scaledSystemFont(size: HomeV2Tokens.TypeSize.secondary, relativeTo: .subheadline)
                    .foregroundStyle(HomeV2Tokens.Colors.tertiary)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("home_v2_compare_deltas")
            dayButton(after.date, side: .second)
        }
        .padding(.horizontal, HomeV2Tokens.Space.inset - HomeV2Tokens.Header.iconInset)
    }

    private func dayButton(_ date: Date, side: HomeV2PhotoSide) -> some View {
        Button {
            onPick(side)
        } label: {
            HomeV2DateTile(date: date, style: side == .second ? .highlighted : .quiet)
                .jovieTouchTarget()
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(side == .first ? "First" : "Second") photo, \(HomeV2PhotoDate.text(date))")
        .accessibilityHint("Picks a different one")
        .accessibilityIdentifier("home_v2_compare_pick_\(side.rawValue)")
    }

    @ViewBuilder
    private func lastRow(before: BodyMetrics, after: BodyMetrics) -> some View {
        if let mismatch, mode != .slider {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: HomeV2Tokens.Space.tight) {
                    poseWords
                    Spacer(minLength: HomeV2Tokens.Space.tight)
                    poseButton(mismatch)
                }
                VStack(alignment: .leading, spacing: HomeV2Tokens.Space.tight) {
                    poseWords.fixedSize(horizontal: false, vertical: true)
                    poseButton(mismatch)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, HomeV2Tokens.Space.inset)
            .padding(.top, HomeV2Tokens.Space.tight)
        } else if mode == .overlay {
            HomeV2Fader(
                leading: HomeV2PhotoDate.month(before.date, against: after.date),
                trailing: HomeV2PhotoDate.month(after.date, against: before.date),
                value: $fade
            )
            .padding(.horizontal, HomeV2Tokens.Space.margin)
            .padding(.top, HomeV2Tokens.Space.tight)
        }
    }

    private var poseWords: some View {
        Text(HomeV2PhotoCopy.differentPoses)
            .scaledSystemFont(size: HomeV2Tokens.TypeSize.body, weight: .medium, relativeTo: .subheadline)
            .foregroundStyle(HomeV2Tokens.Colors.ink)
            .accessibilityIdentifier("home_v2_compare_pose_mismatch")
    }

    private func poseButton(_ viewpoint: BodyViewpoint) -> some View {
        HomeV2SmallButton(
            title: HomeV2PhotoCopy.pickMatching(viewpoint), style: .quiet, identifier: "home_v2_compare_pick_matching"
        ) { onPick(.first) }
    }

    // MARK: - Pose

    private func viewpoint(of metric: BodyMetrics) -> BodyViewpoint {
        metric.photoUrl.flatMap { SubjectPlateStore.shared.landmarkFrame(for: $0) }
            .map(BodyPhotoAlignmentPolicy.inferredViewpoint) ?? .unknown
    }

    private func resolvePose(before: BodyMetrics, after: BodyMetrics, stage: CGSize) async {
        alignment = nil
        guard let beforeURL = before.photoUrl, let afterURL = after.photoUrl else { return }
        let store = SubjectPlateStore.shared
        for url in [beforeURL, afterURL] where store.landmarkFrame(for: url) == nil {
            if let image = await ImageCacheService.shared.loadImage(from: url) {
                _ = await store.focus(for: url, image: image)
            }
            guard !Task.isCancelled else { return }
        }
        alignment = store.alignment(from: beforeURL, to: afterURL, stage: stage)
    }
}

enum HomeV2PosePolicy {
    /// How the newer photo stands, when the older one clearly stands another
    /// way. A photo nobody could read never counts as different.
    static func mismatch(before: BodyViewpoint, after: BodyViewpoint) -> BodyViewpoint? {
        guard before != .unknown, after != .unknown, before != after else { return nil }
        return after
    }
}

/// A thin line with a knob, from the first photo to the second.
struct HomeV2Fader: View {
    let leading: String
    let trailing: String
    @Binding var value: CGFloat

    var body: some View {
        HStack(spacing: HomeV2Tokens.Space.compact) {
            word(leading)
            GeometryReader { geometry in
                let travel = max(1, geometry.size.width - HomeV2PhotoLayout.fader)
                ZStack(alignment: .leading) {
                    HomeV2PhotoTrack(fraction: value)
                    Circle()
                        .fill(HomeV2Tokens.Colors.ink)
                        .frame(width: HomeV2PhotoLayout.fader, height: HomeV2PhotoLayout.fader)
                        .offset(x: travel * value)
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { touch in
                    value = min(max((touch.location.x - HomeV2PhotoLayout.fader / 2) / travel, 0), 1)
                })
            }
            .frame(height: JovieTokens.minimumHitTarget)
            word(trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Fade between photos")
        .accessibilityValue("\(Int(value * 100)) percent \(trailing)")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: value = min(value + 0.1, 1)
            case .decrement: value = max(value - 0.1, 0)
            @unknown default: break
            }
        }
        .accessibilityIdentifier("home_v2_compare_fader")
    }

    private func word(_ text: String) -> some View {
        Text(text)
            .scaledSystemFont(size: HomeV2Tokens.TypeSize.caption, relativeTo: .footnote)
            .foregroundStyle(HomeV2Tokens.Colors.secondary)
            .lineLimit(1)
            .fixedSize()
    }
}

/// How far along something is: a thin light line on a dark one.
struct HomeV2PhotoTrack: View {
    let fraction: CGFloat

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(HomeV2Tokens.Colors.floating)
                Capsule()
                    .fill(HomeV2Tokens.Colors.ink)
                    .frame(width: geometry.size.width * min(max(fraction, 0), 1))
            }
        }
        .frame(height: HomeV2PhotoLayout.track)
    }
}
