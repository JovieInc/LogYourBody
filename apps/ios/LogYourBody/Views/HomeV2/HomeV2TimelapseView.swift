//
// HomeV2TimelapseView.swift
// LogYourBody
//
import SwiftUI

/// The photos in order. A tap on the photo plays or pauses, the line scrubs,
/// and speed and repeat open in place of the controls.
struct HomeV2TimelapseView: View {
    private let photos: [BodyMetrics]
    private let usesBoundedPrefetch: Bool
    let onClose: () -> Void
    let onShare: () -> Void

    @State private var playback = HomeV2TimelapsePlaybackState()
    @State private var prepared = 0
    @State private var speed: Double = 1
    @State private var loops = false
    @State private var showsSettings = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The line, its dates and the controls under the photo.
    private static let below: CGFloat = 176

    @MainActor
    init(bodyMetrics: [BodyMetrics], onClose: @escaping () -> Void, onShare: @escaping () -> Void) {
        self.photos = HomeV2PhotoIndex.chronologicalPhotoIndices(in: bodyMetrics).map { bodyMetrics[$0] }
        self.onClose = onClose
        self.onShare = onShare
        self.usesBoundedPrefetch = HomeV2TimelapsePolicy.usesBoundedPrefetch()
    }

    private var current: BodyMetrics? {
        photos.indices.contains(playback.frame) ? photos[playback.frame] : nil
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            GeometryReader { geometry in
                let stage = HomeV2PhotoLayout.stage(
                    width: geometry.size.width, height: geometry.size.height, below: Self.below
                )
                VStack(spacing: 0) {
                    stageView(size: stage)
                    VStack(spacing: 0) {
                        if playback.isReady {
                            scrubber
                            if showsSettings { settings } else { controls }
                        } else {
                            waiting
                        }
                    }
                    .padding(.top, HomeV2Tokens.Space.compact)
                    Spacer(minLength: 0)
                }
            }
        }
        .readerWidth(.media)
        .background(Color.black.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .task(id: usesBoundedPrefetch ? "\(playback.frame)-\(loops)" : "legacy") { await prepare() }
        .task(id: "\(playback.isPlaying)-\(speed)-\(loops)") { await play() }
    }

    private var header: some View {
        HomeV2ScreenHeader(
            title: playback.isReady ? current.map { HomeV2PhotoDate.text($0.date) } : HomeV2PhotoCopy.timelapse,
            titleIdentifier: "home_v2_timelapse"
        ) {
            HomeV2HeaderIconButton(
                systemImage: "xmark", label: HomeV2PhotoCopy.close, identifier: "home_v2_timelapse_close", action: onClose
            )
        } trailing: {
            if playback.isReady {
                HomeV2HeaderIconButton(
                    systemImage: "square.and.arrow.up", label: HomeV2PhotoCopy.shareProgress,
                    identifier: "home_v2_timelapse_share", action: onShare
                )
            }
        }
    }

    @ViewBuilder
    private func stageView(size: CGSize) -> some View {
        if let current {
            Button(action: pressStage) {
                SubjectPlateView(urlString: current.photoUrl ?? "", size: size)
                    .opacity(playback.isReady ? 1 : HomeV2PhotoLayout.waiting)
            }
            .buttonStyle(.plain)
            .disabled(!playback.isReady)
            .accessibilityLabel("Timelapse, \(HomeV2PhotoDate.text(current.date))")
            .accessibilityHint(showsSettings ? "Closes speed and repeat" : playback.isPlaying ? "Pauses" : "Plays")
            .accessibilityIdentifier("home_v2_timelapse_stage")
        }
    }

    private func pressStage() {
        if showsSettings { toggleSettings() } else { togglePlayback() }
    }

    private func togglePlayback() {
        // Play at the end starts over instead of stopping right away.
        if !playback.isPlaying, playback.frame == photos.count - 1, !loops { playback.frame = 0 }
        playback.togglePlayback()
        HapticManager.shared.selection()
    }

    private func toggleSettings() {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: JovieTokens.subtleDuration)) { showsSettings.toggle() }
    }

    private var waiting: some View {
        VStack(alignment: .leading, spacing: HomeV2Tokens.Space.row) {
            HomeV2PhotoTrack(fraction: photos.isEmpty ? 0 : CGFloat(prepared) / CGFloat(photos.count))
            Text(HomeV2PhotoCopy.prepared(prepared, of: photos.count))
                .scaledSystemFont(size: HomeV2Tokens.TypeSize.caption, relativeTo: .footnote)
                .monospacedDigit()
                .foregroundStyle(HomeV2Tokens.Colors.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, HomeV2Tokens.Space.inset)
        .padding(.top, HomeV2Tokens.Space.compact)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Getting photos ready, \(HomeV2PhotoCopy.prepared(prepared, of: photos.count))")
        .accessibilityIdentifier("home_v2_timelapse_waiting")
    }

    private var progress: CGFloat {
        guard photos.count > 1 else { return 1 }
        return CGFloat(playback.frame) / CGFloat(photos.count - 1)
    }

    private var scrubber: some View {
        VStack(spacing: 0) {
            GeometryReader { geometry in
                HomeV2PhotoTrack(fraction: progress)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0).onChanged { touch in
                        scrub(to: touch.location.x / max(geometry.size.width, 1))
                    })
            }
            .frame(height: HomeV2Tokens.Space.margin + HomeV2Tokens.Space.tight)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Position")
            .accessibilityValue(current.map { HomeV2PhotoDate.text($0.date) } ?? "")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: select(playback.frame + 1)
                case .decrement: select(playback.frame - 1)
                @unknown default: break
                }
            }
            .accessibilityIdentifier("home_v2_timelapse_scrubber")
            HStack {
                Text(photos.first.map { HomeV2PhotoDate.text($0.date) } ?? "")
                Spacer(minLength: HomeV2Tokens.Space.tight)
                Text(photos.last.map { HomeV2PhotoDate.text($0.date) } ?? "")
            }
            .scaledSystemFont(size: HomeV2Tokens.TypeSize.small, relativeTo: .caption)
            .foregroundStyle(HomeV2Tokens.Colors.tertiary)
            .accessibilityHidden(true)
        }
        .padding(.horizontal, HomeV2Tokens.Space.inset)
    }

    private func scrub(to fraction: CGFloat) {
        guard fraction.isFinite, photos.count > 1 else { return }
        select(Int((min(max(fraction, 0), 1) * CGFloat(photos.count - 1)).rounded()))
    }

    private func select(_ frame: Int) {
        guard photos.indices.contains(frame), frame != playback.frame else { return }
        playback.select(frame, needsPreparation: usesBoundedPrefetch)
        HapticManager.shared.selection()
    }

    private var controls: some View {
        HStack(spacing: 0) {
            Button(action: toggleSettings) {
                Text(HomeV2PhotoCopy.speedText(speed))
                    .scaledSystemFont(size: HomeV2Tokens.TypeSize.body, relativeTo: .subheadline)
                    .foregroundStyle(HomeV2Tokens.Colors.secondary)
                    .lineLimit(1)
                    .fixedSize()
                    .frame(minWidth: JovieTokens.minimumHitTarget, minHeight: JovieTokens.minimumHitTarget, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Speed and repeat, \(HomeV2PhotoCopy.speedText(speed))")
            .accessibilityIdentifier("home_v2_timelapse_settings")
            .frame(maxWidth: .infinity, alignment: .leading)

            Button(action: togglePlayback) {
                Image(systemName: playback.isPlaying ? "pause" : "play")
                    .font(.system(size: 28, weight: .regular))
                    .foregroundStyle(HomeV2Tokens.Colors.ink)
                    .jovieTouchTarget()
            }
            .buttonStyle(.plain)
            .accessibilityLabel(playback.isPlaying ? "Pause" : "Play")
            .accessibilityIdentifier("home_v2_timelapse_play")

            Button {
                loops.toggle()
                HapticManager.shared.selection()
            } label: {
                Image(systemName: "repeat")
                    .font(.system(size: HomeV2Tokens.Header.glyph, weight: .regular))
                    .foregroundStyle(loops ? HomeV2Tokens.Colors.ink : HomeV2Tokens.Colors.tertiary)
                    .frame(minWidth: JovieTokens.minimumHitTarget, minHeight: JovieTokens.minimumHitTarget, alignment: .trailing)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(HomeV2PhotoCopy.playAgain)
            .accessibilityAddTraits(loops ? .isSelected : [])
            .accessibilityIdentifier("home_v2_timelapse_repeat")
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, HomeV2Tokens.Space.inset)
        .padding(.top, HomeV2Tokens.Space.tight)
    }

    private var settings: some View {
        HomeV2PhotoPanel {
            HomeV2PanelChoice(
                title: HomeV2PhotoCopy.speed, options: HomeV2TimelapsePolicy.speeds, selection: $speed,
                label: HomeV2PhotoCopy.speedText, identifier: "home_v2_timelapse_speed"
            )
            HomeV2PanelSwitch(title: HomeV2PhotoCopy.playAgain, isOn: $loops, identifier: "home_v2_timelapse_loop")
        }
        .padding(.top, HomeV2Tokens.Space.row)
        .accessibilityAction(.escape, toggleSettings)
    }

    private func prepare() async {
        if usesBoundedPrefetch {
            let selected = playback.frame
            await HomeV2TimelapsePolicy.prepareWindow(
                from: selected, count: photos.count, loops: loops,
                load: prepareFrame,
                currentReady: { playback.prepared(frame: selected, count: photos.count) }
            )
        } else {
            for index in photos.indices {
                guard !Task.isCancelled else { return }
                await prepareFrame(index)
                prepared = index + 1
            }
            guard !Task.isCancelled else { return }
            playback.prepared(frame: playback.frame, count: photos.count)
        }
    }

    private func prepareFrame(_ index: Int) async {
        guard !Task.isCancelled, photos.indices.contains(index),
              let urlString = photos[index].photoUrl else { return }
        if SubjectPlateStore.shared.cachedPlate(for: urlString) != nil { return }
        guard let image = await ImageCacheService.shared.loadImage(from: urlString),
              !Task.isCancelled else { return }
        _ = await SubjectPlateStore.shared.plate(for: urlString, image: image)
    }

    private func play() async {
        guard playback.isPlaying else { return }
        while playback.isPlaying, !Task.isCancelled {
            try? await Task.sleep(for: .seconds(HomeV2TimelapsePolicy.frameInterval(speed: speed)))
            guard playback.isPlaying, !Task.isCancelled else { return }
            let previous = playback.frame
            guard let next = HomeV2TimelapsePolicy.next(after: previous, count: photos.count, loops: loops) else {
                playback.isPlaying = false
                return
            }
            if usesBoundedPrefetch {
                // Keep the current photo visible while an uncached successor loads.
                await prepareFrame(next)
            }
            guard playback.isPlaying, !Task.isCancelled, playback.frame == previous else { return }
            playback.frame = next
        }
    }
}
