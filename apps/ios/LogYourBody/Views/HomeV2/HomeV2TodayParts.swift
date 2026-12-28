//
// HomeV2TodayParts.swift
// LogYourBody
//
import SwiftUI
import UIKit

/// Today's header: the person's photo on the left (opens the side menu for
/// now), the offline cloud when there is no connection, and the calendar.
struct HomeV2TodayHeader: View {
    let avatarURL: URL?
    let initials: String
    var isOffline = false
    /// Behind the plans only the photo stays.
    var showsOnlyProfile = false
    var profileIdentifier = "home_v2_profile"
    let onProfile: () -> Void
    let onPhotos: () -> Void
    let onEntries: () -> Void
    var onSwipe: (DragGesture.Value) -> Void = { _ in }
    @State private var avatar: (url: URL, image: UIImage?)?

    var body: some View {
        HomeV2ScreenHeader {
            HomeV2ProfileButton(
                image: avatar?.url == avatarURL ? avatar?.image : nil,
                initials: initials,
                identifier: profileIdentifier,
                action: onProfile
            )
            .accessibilityHint(HomeV2TodayCopy.profileHint)
        } trailing: {
            if isOffline {
                HomeV2HeaderStatusIcon(
                    systemImage: "icloud.slash", label: HomeV2TodayCopy.offline, identifier: "home_v2_offline"
                )
            }
            if !showsOnlyProfile {
                HomeV2HeaderIconButton(
                    systemImage: "photo.on.rectangle", label: HomeV2TodayCopy.photos,
                    identifier: "home_v2_photos", action: onPhotos
                )
                .accessibilityHint(HomeV2TodayCopy.photosHint)
                HomeV2HeaderIconButton(
                    systemImage: "calendar", label: HomeV2TodayCopy.entries,
                    identifier: "home_v2_calendar", action: onEntries
                )
                .accessibilityHint(HomeV2TodayCopy.calendarHint)
            }
        }
        // A rightward drag between the controls still opens Progress.
        .background {
            Color.clear
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 30).onEnded(onSwipe))
                .accessibilityHidden(true)
        }
        .task(id: avatarURL) { await loadAvatar() }
    }

    private func loadAvatar() async {
        guard let avatarURL else { return }
        let image = await ImageCacheService.shared.loadThumbnail(from: avatarURL.absoluteString)
        guard !Task.isCancelled else { return }
        avatar = (avatarURL, image)
    }
}

/// This week's photo above the number. Nothing is drawn on it.
struct HomeV2TodayPhoto: View {
    let photo: HomeV2TodayContent.Photo
    var aspectRatio = HomeV2TodayLayout.photoAspectRatio
    let dateText: String
    let onOpen: () -> Void
    @State private var loaded: (url: String, image: UIImage?)?
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        RoundedRectangle(cornerRadius: HomeV2Tokens.photoSlotRadius, style: .continuous)
            .fill(HomeV2Tokens.Colors.card)
            .aspectRatio(aspectRatio, contentMode: .fit)
            .overlay {
                if let loaded, loaded.url == photo.url, let image = loaded.image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: HomeV2Tokens.photoSlotRadius, style: .continuous))
            .contentShape(Rectangle())
            .gesture(HomeV2TodayPhotoTap(onTap: onOpen))
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel("\(HomeV2TodayCopy.photoLabel), \(dateText)")
            .accessibilityHint(HomeV2TodayCopy.openPhoto)
            .accessibilityAction(.default) { onOpen() }
            .accessibilityIdentifier("home_v2_photo_stage")
            .task(id: photo.url) { await load() }
    }

    private func load() async {
        let points = CGSize(width: HomeV2TodayLayout.photoLoadWidth, height: HomeV2TodayLayout.photoLoadWidth)
        let pixels = ProgressPhotoImagePipeline.targetMaxPixelSize(points: points, scale: displayScale)
        let image = await ImageCacheService.shared.loadImage(from: photo.url, maxPixelSize: pixels)
        guard !Task.isCancelled else { return }
        loaded = (photo.url, image)
    }
}

/// One quiet sentence in the display face where a number will be.
struct HomeV2QuietHeadline: View {
    let text: String

    var body: some View {
        Text(text)
            .font(HomeV2Tokens.Editor.display(size: HomeV2TodayLayout.firstNumberSize, weight: .regular, relativeTo: .title2))
            .foregroundStyle(HomeV2Tokens.Colors.ink.opacity(0.82))
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: HomeV2TodayLayout.firstNumberWidth, alignment: .leading)
            .padding(.horizontal, HomeV2Tokens.Space.inset)
    }
}

/// The trend under the big number. Dragging along it shows each day's value;
/// a tap opens that day.
struct HomeV2TodayChart: View {
    let model: HomeV2TrendLineModel
    let readings: [HomeV2TrendReading]
    let accent: Color
    let title: String
    let unit: String
    var height: CGFloat = HomeV2Tokens.chartHeight
    var showsAxis = true
    @Binding var scrubIndex: Int?
    let onOpenDay: (Date) -> Void

    private var plotInset: CGFloat { HomeV2Tokens.Space.inset }

    var body: some View {
        HomeV2TrendLine(
            model: model, accent: accent, height: height, trailingInset: plotInset,
            showsAxis: showsAxis, accessibilityLabel: HomeV2TodayCopy.chartLabel(title)
        )
        .overlay(alignment: .top) {
            GeometryReader { geometry in
                ZStack(alignment: .topLeading) {
                    marker(in: geometry.size)
                    Color.clear
                        .contentShape(Rectangle())
                        .gesture(HomeV2TodayChartScrub(
                            onChange: { scrub(at: $0, width: geometry.size.width) },
                            onEnd: { scrubIndex = nil }
                        ))
                        .simultaneousGesture(SpatialTapGesture().onEnded { value in
                            open(at: value.location.x, width: geometry.size.width)
                        })
                }
            }
            .frame(height: height)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(HomeV2TodayCopy.chartLabel(title))
        .accessibilityValue(spokenValue)
        .accessibilityHint(HomeV2TodayCopy.chartHint)
        .accessibilityAdjustableAction { direction in
            let current = scrubIndex ?? readings.count - 1
            switch direction {
            case .increment: scrubIndex = min(current + 1, readings.count - 1)
            case .decrement: scrubIndex = max(current - 1, 0)
            @unknown default: break
            }
        }
        .accessibilityAction(named: Text(HomeV2TodayCopy.openDay)) {
            if let reading = reading(at: scrubIndex ?? readings.count - 1) { onOpenDay(reading.date) }
        }
        .accessibilityIdentifier("home_v2_today_chart")
    }

    @ViewBuilder
    private func marker(in size: CGSize) -> some View {
        if let scrubIndex, let unitPoint = point(at: scrubIndex) {
            let frame = CGRect(x: 0, y: 0, width: max(size.width - plotInset, 0), height: size.height)
            let center = HomeV2TrendLineStyle.point(unitPoint, in: frame)
            Circle()
                .strokeBorder(HomeV2Tokens.Colors.ink, lineWidth: 2)
                .background(Circle().fill(HomeV2Tokens.Colors.canvas))
                .frame(width: HomeV2TodayLayout.scrubDot, height: HomeV2TodayLayout.scrubDot)
                .position(center)
                .allowsHitTesting(false)
        }
    }

    private var spokenValue: String {
        guard let reading = reading(at: scrubIndex ?? readings.count - 1) else { return "" }
        let spokenUnit = unit == "%" ? HomeV2TodayCopy.percent : unit
        return "\(String(format: "%.1f", reading.value)) \(spokenUnit), \(reading.date.formatted(.dateTime.month(.wide).day()))"
    }

    private func reading(at index: Int) -> HomeV2TrendReading? {
        readings.indices.contains(index) ? readings[index] : nil
    }

    private func point(at index: Int) -> CGPoint? {
        if index == 0 { return model.start }
        let segment = index - 1
        return model.segments.indices.contains(segment) ? model.segments[segment].end : nil
    }

    private func nearestIndex(to x: CGFloat, width: CGFloat) -> Int? {
        let plotWidth = max(width - plotInset, 1)
        let fraction = min(max(x / plotWidth, 0), 1)
        let count = min(readings.count, model.segments.count + 1)
        guard count > 0 else { return nil }
        return (0..<count).min { lhs, rhs in
            abs((point(at: lhs)?.x ?? 0) - fraction) < abs((point(at: rhs)?.x ?? 0) - fraction)
        }
    }

    private func scrub(at x: CGFloat, width: CGFloat) {
        guard let index = nearestIndex(to: x, width: width), index != scrubIndex else { return }
        scrubIndex = index
        HapticManager.shared.selection()
    }

    private func open(at x: CGFloat, width: CGFloat) {
        guard let index = nearestIndex(to: x, width: width), let reading = reading(at: index) else { return }
        onOpenDay(reading.date)
    }
}

enum HomeV2TodayLayout {
    /// The weekly photo is a little wider than tall, as drawn.
    static let photoAspectRatio: CGFloat = 5.0 / 4.0
    static let searchEmptyTop: CGFloat = 120
    static let firstPhotoAspectRatio: CGFloat = 3.0 / 4.0
    static let photoLoadWidth: CGFloat = 400
    static let photoChartHeight: CGFloat = 44
    static let backdropChartHeight: CGFloat = 100
    static let scrubDot: CGFloat = 12
    static let brandNewTitle: CGFloat = 40
    static let firstNumberSize: CGFloat = 24
    static let firstNumberWidth: CGFloat = 300
    static let captionTop: CGFloat = 28
    static let chartTop: CGFloat = 28
    static let rowsTop: CGFloat = 20
}

/// Rejects vertical intent before recognizing so the page still scrolls.
private struct HomeV2TodayChartScrub: UIGestureRecognizerRepresentable {
    let onChange: (CGFloat) -> Void
    let onEnd: () -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let recognizer = UIPanGestureRecognizer()
        recognizer.maximumNumberOfTouches = 1
        recognizer.delegate = context.coordinator
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        switch recognizer.state {
        case .began, .changed: onChange(context.converter.localLocation.x)
        case .ended, .cancelled, .failed: onEnd()
        default: break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            let velocity = pan.velocity(in: pan.view)
            return abs(velocity.x) > abs(velocity.y)
        }
    }
}

/// A real tap recognizer fails on a hold or drag, so holding the photo never opens it.
private struct HomeV2TodayPhotoTap: UIGestureRecognizerRepresentable {
    let onTap: () -> Void

    func makeUIGestureRecognizer(context: Context) -> UITapGestureRecognizer {
        UITapGestureRecognizer()
    }

    func handleUIGestureRecognizerAction(_ recognizer: UITapGestureRecognizer, context: Context) {
        if recognizer.state == .ended { onTap() }
    }
}
