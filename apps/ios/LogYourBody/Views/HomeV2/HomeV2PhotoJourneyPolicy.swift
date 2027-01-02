//
// HomeV2PhotoJourneyPolicy.swift
// LogYourBody
//
import CoreGraphics
import Foundation

/// The words on the photo screens, as approved.
enum HomeV2PhotoCopy {
    static let photos = "Photos"
    static let tools = "Tools"
    static let photoTools = "Photo tools"
    static let close = "Close"
    static let back = "Back"
    static let comparePhotos = "Compare photos"
    static let browseTimeline = "Browse timeline"
    static let playTimelapse = "Play timelapse"
    static let allPhotos = "All photos"
    static let shareProgress = "Share progress"
    static let compare = "Compare"
    static let timelapse = "Timelapse"
    static let share = "Share"
    static let tryAgain = "Try again"
    static let didNotLoad = "This photo didn’t load"
    static let pickFirst = "Pick the first photo"
    static let pickSecond = "Pick the second photo"
    static let slide = "Slide"
    static let sideBySide = "Side by side"
    static let overlay = "Overlay"
    static let differentPoses = "These are two different poses"
    static let speed = "Speed"
    static let playAgain = "Play again when it ends"
    static let showNumbers = "Show my numbers"
    static let showDates = "Show dates"
    static let cropFace = "Crop out my face"
    static let makingCard = "Making your card"
    static let cardNotMade = "Your card isn’t ready"
    static let cardNotMadeDetail = "Free up some space on this device, then make it again."
    static let onePhotoDidNotLoad = "One photo didn’t load"
    static let onePhotoDidNotLoadDetail = "Check your connection, then make the card again."
    static let pickAnother = "Pick another photo"
    static let addPhoto = "Add a photo"
    static let onePhotoAWeek = "One photo\na week"
    static let sameSpot = "Same spot, same light."
    static let samePose = "Take it from the same spot, in the same pose."
    static let retryFraming = "Retry framing"

    static func oneMore(for tool: HomeV2PhotoTool) -> String {
        tool == .share ? "One more to share" : "One more to compare"
    }

    static func count(_ photos: Int) -> String {
        "\(photos) photo\(photos == 1 ? "" : "s")"
    }

    static func days(_ days: Int) -> String {
        "\(days) day\(days == 1 ? "" : "s")"
    }

    static func prepared(_ ready: Int, of total: Int) -> String {
        "\(min(ready, total)) of \(count(total))"
    }

    /// "Down 12.8 lb", or nothing when either day has no weight.
    static func change(_ delta: Double?, unit: String) -> String? {
        guard let delta, delta.isFinite else { return nil }
        guard abs(delta) >= 0.05 else { return "No change" }
        return "\(delta < 0 ? "Down" : "Up") \(String(format: "%.1f", abs(delta))) \(unit)"
    }

    /// The one to swap so both photos stand the same way.
    static func pickMatching(_ viewpoint: BodyViewpoint) -> String {
        switch viewpoint {
        case .front: return "Pick a front one"
        case .side: return "Pick a side one"
        case .unknown: return "Pick another"
        }
    }

    static func speedText(_ speed: Double) -> String {
        speed == speed.rounded() ? "\(Int(speed))×" : "\(speed)×"
    }

    /// "−12.8", "+0.4"; the design's minus is the true minus sign.
    static func signed(_ value: Double, decimals: Int = 1) -> String {
        let magnitude = String(format: "%.\(decimals)f", abs(value))
        return "\(value < 0 ? "−" : "+")\(magnitude)"
    }
}

/// Days on the photo screens: "Dec 23", with the year once it isn't this one.
enum HomeV2PhotoDate {
    static func text(
        _ date: Date, now: Date = Date(), calendar: Calendar = .current, locale: Locale = .current
    ) -> String {
        let style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
            .month(.abbreviated).day()
        let sameYear = calendar.isDate(date, equalTo: now, toGranularity: .year)
        return date.formatted(sameYear ? style : style.year())
    }

    /// "Sep" beside "Dec". Two days in one month need the day to tell them apart.
    static func month(
        _ date: Date, against other: Date, calendar: Calendar = .current, locale: Locale = .current
    ) -> String {
        let style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone).month(.abbreviated)
        let sameMonth = calendar.component(.month, from: date) == calendar.component(.month, from: other)
        return date.formatted(sameMonth ? style.day() : style)
    }
}

/// Measures from the approved photo drawings at 393 x 852.
enum HomeV2PhotoLayout {
    static let stageRatio: CGFloat = 3.0 / 4.0
    static let minimumStage: CGFloat = 200
    static let gridColumns = 3
    static let gridGap: CGFloat = 3
    static let monthRow: CGFloat = 48
    static let stripCell = CGSize(width: 28, height: 52)
    static let stripSelectedWidth: CGFloat = 40
    static let stripGap: CGFloat = 4
    static let stripRadius: CGFloat = 5
    static let stripQuiet: Double = 0.6
    static let track: CGFloat = 3
    static let fader: CGFloat = 20
    static let handle: CGFloat = 36
    static let handleRadius: CGFloat = 12
    static let toolRow: CGFloat = 56
    static let panelRadius: CGFloat = 26
    static let waiting: Double = 0.35

    /// As tall as the drawing's 3:4, or what's left above the controls.
    static func stage(width: CGFloat, height: CGFloat, below: CGFloat) -> CGSize {
        guard width.isFinite, width > 0, height.isFinite else { return .zero }
        return CGSize(width: width, height: min(width / stageRatio, max(minimumStage, height - below)))
    }
}

/// Empty Photos library, and the add action on Today's empty stage.
enum HomeV2EmptyPhotoLibrary {
    static let title = "Add progress photo"
    static let captureOrImport = "Take a photo or choose one from your library."

    static func showsEmptyState(photoCount: Int) -> Bool {
        photoCount <= 0
    }
}

/// The tools a photo opens (Pencil P8).
enum HomeV2PhotoTool: String, CaseIterable, Identifiable {
    case compare
    case timeline
    case timelapse
    case allPhotos
    case share

    var id: String { rawValue }

    var title: String {
        switch self {
        case .compare: return HomeV2PhotoCopy.comparePhotos
        case .timeline: return HomeV2PhotoCopy.browseTimeline
        case .timelapse: return HomeV2PhotoCopy.playTimelapse
        case .allPhotos: return HomeV2PhotoCopy.allPhotos
        case .share: return HomeV2PhotoCopy.shareProgress
        }
    }

    var systemImage: String {
        switch self {
        case .compare: return "rectangle.split.2x1"
        case .timeline: return "calendar"
        case .timelapse: return "play"
        case .allPhotos: return "photo.on.rectangle"
        case .share: return "square.and.arrow.up"
        }
    }

    var identifier: String {
        switch self {
        case .compare: return "compare"
        case .timeline: return "timeline"
        case .timelapse: return "timelapse"
        case .allPhotos: return "all_photos"
        case .share: return "share"
        }
    }
}

/// Geometry of the timeline ruler (Pencil P3): weekly ticks across the span
/// of photos, taller ticks at month starts, a tick per photo, one selected.
enum HomeV2PhotoRulerPolicy {
    static let minimumSpanDays = 56

    static func span(for dates: [Date], calendar: Calendar = .current, now: Date = Date()) -> DateInterval {
        let sorted = dates.sorted()
        let end = sorted.last ?? now
        let first = sorted.first ?? end
        // Pad short histories backward; the latest timestamp is never future axis space.
        let minimumStart = calendar.date(byAdding: .day, value: -minimumSpanDays, to: end) ?? first
        let start = calendar.startOfDay(for: min(first, minimumStart))
        return DateInterval(start: start, end: max(end, start.addingTimeInterval(1)))
    }

    static func fraction(of date: Date, in span: DateInterval) -> CGFloat {
        guard span.duration > 0 else { return 0 }
        let raw = date.timeIntervalSince(span.start) / span.duration
        return CGFloat(min(max(raw, 0), 1))
    }

    static func weekTicks(in span: DateInterval, calendar: Calendar = .current) -> [Date] {
        var ticks: [Date] = []
        var cursor = span.start
        while cursor <= span.end {
            ticks.append(cursor)
            guard let next = calendar.date(byAdding: .day, value: 7, to: cursor) else { break }
            cursor = next
        }
        return ticks
    }

    static func monthStarts(in span: DateInterval, calendar: Calendar = .current) -> [Date] {
        var starts: [Date] = []
        var components = calendar.dateComponents([.year, .month], from: span.start)
        components.day = 1
        guard var cursor = calendar.date(from: components) else { return [] }
        if cursor < span.start, let next = calendar.date(byAdding: .month, value: 1, to: cursor) {
            cursor = next
        }
        while cursor <= span.end {
            starts.append(cursor)
            guard let next = calendar.date(byAdding: .month, value: 1, to: cursor) else { break }
            cursor = next
        }
        return starts
    }

    /// The photo nearest a scrub position.
    static func nearestIndex(to fraction: CGFloat, dates: [Date], span: DateInterval) -> Int? {
        guard !dates.isEmpty else { return nil }
        let target = span.start.addingTimeInterval(Double(fraction) * span.duration)
        return dates.indices.min { abs(dates[$0].timeIntervalSince(target)) < abs(dates[$1].timeIntervalSince(target)) }
    }
}

/// Where the photos under the viewer sit, and which one a finger is on. The
/// strip owns no selection of its own.
enum HomeV2FilmstripPolicy {
    struct Layout {
        let count: Int
        let width: CGFloat
        let visibleCount: Int
        let stripWidth: CGFloat

        init?(count: Int, width: CGFloat) {
            guard count > 0, width.isFinite, width > 0 else { return nil }
            self.count = count
            self.width = width
            let slot = HomeV2PhotoLayout.stripCell.width + HomeV2PhotoLayout.stripGap
            visibleCount = min(count, Int(min(14, max(1, width / slot))))
            stripWidth = min(width, CGFloat(visibleCount) * slot)
        }

        var cellWidth: CGFloat { stripWidth / CGFloat(visibleCount) }
        private var travel: CGFloat { stripWidth - cellWidth }

        /// Bound image work for long histories, retaining both endpoints.
        var indices: [Int] {
            guard visibleCount > 1 else { return [0] }
            return (0..<visibleCount).map {
                Int((Double($0) * Double(count - 1) / Double(visibleCount - 1)).rounded())
            }
        }

        func center(for index: Int, rightToLeft: Bool) -> CGFloat {
            guard count > 1 else { return width / 2 }
            let fraction = CGFloat(min(max(index, 0), count - 1)) / CGFloat(count - 1)
            return (width - travel) / 2 + (rightToLeft ? 1 - fraction : fraction) * travel
        }

        func index(at position: CGFloat, rightToLeft: Bool) -> Int? {
            guard position.isFinite else { return nil }
            guard travel > 0 else { return 0 }
            let fraction = min(max((position - (width - travel) / 2) / travel, 0), 1)
            return Int(((rightToLeft ? 1 - fraction : fraction) * CGFloat(count - 1)).rounded())
        }
    }
}

enum HomeV2TimelapsePolicy {
    static let speeds: [Double] = [0.5, 1, 2]
    static let baseFrameSeconds = 0.6
    static let prefetchGateKey = "home_v2_timelapse_bounded_prefetch_v1"
    static let prefetchFixtureArgument = "-lybUITestTimelapseBoundedPrefetch"

    @MainActor
    static func usesBoundedPrefetch(
        arguments: [String] = ProcessInfo.processInfo.arguments,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        isGateEnabled: ((String) -> Bool)? = nil
    ) -> Bool {
        #if DEBUG
        if arguments.filter({ $0 == prefetchFixtureArgument }).count == 1,
           arguments.contains("-lybUITestPhotoTimelineHUDFixture"),
           arguments.contains(HomeV2Policy.photoFixtureArgument),
           !arguments.contains(HomeV2Policy.rollbackFixtureArgument),
           UUID(uuidString: environment["XCTestSessionIdentifier"] ?? "") != nil,
           environment["XCTestBundlePath"]?.hasSuffix("/LogYourBodyUITests.xctest") == true {
            return true
        }
        #endif
        let check = isGateEnabled ?? { AppServicePorts.analyticsTracker.isFeatureEnabled(flagKey: $0) }
        return check(prefetchGateKey)
    }

    /// Current photo plus two successors, well below the rendered-plate cache limit.
    static func prefetchFrames(from index: Int, count: Int, loops: Bool) -> [Int] {
        guard (0..<max(0, count)).contains(index) else { return [] }
        var frames = [index]
        while frames.count < min(3, count),
              let following = next(after: frames[frames.count - 1], count: count, loops: loops) {
            frames.append(following)
        }
        return frames
    }

    /// Publish readiness before warming successors. Shared image loads may finish
    /// after cancellation, so never start another load or publish stale readiness.
    @MainActor
    static func prepareWindow(
        from index: Int,
        count: Int,
        loops: Bool,
        load: (Int) async -> Void,
        currentReady: () -> Void
    ) async {
        for frame in prefetchFrames(from: index, count: count, loops: loops) {
            guard !Task.isCancelled else { return }
            await load(frame)
            guard !Task.isCancelled else { return }
            if frame == index { currentReady() }
        }
    }

    static func frameInterval(speed: Double) -> TimeInterval {
        baseFrameSeconds / max(speed, 0.1)
    }

    /// The frame after `index`; nil when the run ends and does not loop.
    static func next(after index: Int, count: Int, loops: Bool) -> Int? {
        guard count >= 1 else { return nil }
        if index + 1 < count { return index + 1 }
        return loops ? 0 : nil
    }
}

/// Preparation must not override a pause or scrub while a shared load finishes.
struct HomeV2TimelapsePlaybackState {
    var frame = 0
    var isPlaying = false
    private(set) var isReady = false
    private var allowsInitialAutoplay = true

    mutating func select(_ selected: Int, needsPreparation: Bool = true) {
        if needsPreparation, frame != selected { isReady = false }
        frame = selected
        isPlaying = false
        allowsInitialAutoplay = false
    }

    mutating func prepared(frame preparedFrame: Int, count: Int) {
        guard preparedFrame == frame else { return }
        isReady = count >= 1
        if allowsInitialAutoplay {
            allowsInitialAutoplay = false
            isPlaying = count > 1
        }
    }

    mutating func togglePlayback() {
        guard isReady else { return }
        allowsInitialAutoplay = false
        isPlaying.toggle()
    }
}

/// Which two photos a share or compare is about.
struct HomeV2PhotoPair: Identifiable, Equatable {
    let before: Int
    let after: Int
    var id: String { "\(before)-\(after)" }
}

/// Removes the top portion before aspect-filling the pane. Scaling the
/// remaining image avoids the empty strip left by translating a fitted image.
enum HomeV2ShareCropPolicy {
    /// What comes off when nobody could be found in the photo.
    static let topFraction: CGFloat = 0.22
    static let chinRoom: CGFloat = 0.02
    static let mostRemoved: CGFloat = 0.6

    /// Everything down to just under the chin. Face and neck come from Vision,
    /// as distances from the top of the photo. A body with no head in the
    /// picture has nothing to remove.
    static func fraction(chin: CGFloat?, neck: CGFloat?, foundBody: Bool) -> CGFloat {
        let lowest = [chin.map { $0 + chinRoom }, neck].compactMap { $0 }.filter(\.isFinite).max()
        guard let lowest else { return foundBody ? 0 : topFraction }
        return min(max(lowest, 0), mostRemoved)
    }

    static func drawRect(imageSize: CGSize, in target: CGSize, removingTop fraction: CGFloat) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0, target.width > 0, target.height > 0 else {
            return CGRect(origin: .zero, size: target)
        }
        let removedHeight = imageSize.height * min(max(fraction, 0), mostRemoved)
        let remainingHeight = imageSize.height - removedHeight
        let scale = max(target.width / imageSize.width, target.height / remainingHeight)
        return CGRect(
            x: (target.width - imageSize.width * scale) / 2,
            y: (target.height - remainingHeight * scale) / 2 - removedHeight * scale,
            width: imageSize.width * scale,
            height: imageSize.height * scale
        )
    }
}
