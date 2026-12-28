//
// HomeV2ChartScrub.swift
// LogYourBody
//
import SwiftUI

/// Which readings a finger can land on. Readings closer together than a finger can tell apart
/// share a stop, so a slow drag over a year steps from reading to reading instead of flickering.
enum HomeV2ChartStops {
    static let spacing: CGFloat = 6
    /// How much nearer the next stop has to be before the finger leaves the one it is on.
    static let slack: CGFloat = 2

    /// `positions` run left to right, in points. The `keep` indexes always stay reachable.
    static func stops(_ positions: [CGFloat], keep: [Int]) -> [Int] {
        let kept = keep.filter(positions.indices.contains).sorted()
        var stops = [Int]()
        for index in positions.indices {
            if kept.contains(index) {
                if stops.last != index { stops.append(index) }
                continue
            }
            let x = positions[index]
            if let last = stops.last, x - positions[last] < spacing { continue }
            if let next = kept.first(where: { $0 > index }), positions[next] - x < spacing { continue }
            stops.append(index)
        }
        return stops
    }

    static func nearest(to x: CGFloat, positions: [CGFloat], stops: [Int], current: Int?) -> Int? {
        guard let near = stops.min(by: { abs(positions[$0] - x) < abs(positions[$1] - x) }) else { return nil }
        guard let current, stops.contains(current) else { return near }
        return abs(positions[current] - x) - abs(positions[near] - x) > slack ? near : current
    }
}

/// A light tick on each new reading, a firmer one on the low and on the newest.
@MainActor
final class HomeV2ChartHaptics {
    private lazy var tick = UISelectionFeedbackGenerator()
    private lazy var landmark = UIImpactFeedbackGenerator(style: .medium)

    func land(isLandmark: Bool) {
        if isLandmark {
            landmark.impactOccurred()
        } else {
            tick.selectionChanged()
        }
        // Ready before the next reading, so the tick lands with it instead of after it.
        tick.prepare()
        landmark.prepare()
    }
}

/// Reading a chart by touch. A sideways drag reads it and an up or down drag still scrolls the page.
/// Where nothing else answers a tap, resting a finger on the chart reads it too.
struct HomeV2ChartTouch: ViewModifier {
    var readsOnHold = false
    let onMove: (CGFloat) -> Void
    let onEnd: () -> Void

    func body(content: Content) -> some View {
        if readsOnHold {
            content
                .gesture(HomeV2ChartPan(onMove: onMove, onEnd: onEnd))
                .gesture(HomeV2ChartHold(onMove: onMove, onEnd: onEnd))
        } else {
            content.gesture(HomeV2ChartPan(onMove: onMove, onEnd: onEnd))
        }
    }
}

private struct HomeV2ChartPan: UIGestureRecognizerRepresentable {
    let onMove: (CGFloat) -> Void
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
        case .began, .changed: onMove(context.converter.localLocation.x)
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

private struct HomeV2ChartHold: UIGestureRecognizerRepresentable {
    let onMove: (CGFloat) -> Void
    let onEnd: () -> Void

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let recognizer = UILongPressGestureRecognizer()
        recognizer.minimumPressDuration = 0.2
        recognizer.allowableMovement = 4 // Anything further is a scroll or a drag.
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        switch recognizer.state {
        case .began, .changed: onMove(context.converter.localLocation.x)
        case .ended, .cancelled, .failed: onEnd()
        default: break
        }
    }
}

/// The soft line and dot on the chosen reading, there only while the chart is touched.
struct HomeV2ChartGuide: View {
    let point: CGPoint?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geometry in
            if let point {
                ZStack(alignment: .topLeading) {
                    Rectangle()
                        .fill(LinearGradient(
                            colors: [.clear, HomeV2Tokens.Colors.ink.opacity(0.28), HomeV2Tokens.Colors.ink.opacity(0.28)],
                            startPoint: .top, endPoint: .bottom
                        ))
                        .frame(width: 1, height: geometry.size.height)
                        .position(x: point.x, y: geometry.size.height / 2)
                    Circle()
                        .fill(HomeV2Tokens.Colors.ink)
                        .frame(width: HomeV2TrendLineStyle.dotDiameter, height: HomeV2TrendLineStyle.dotDiameter)
                        .padding(HomeV2Tokens.Space.tight / 4)
                        .background(HomeV2Tokens.Colors.canvas, in: Circle())
                        .position(point)
                }
                .animation(reduceMotion ? nil : .easeOut(duration: HomeV2ChartGuide.glide), value: point)
                .transition(reduceMotion ? .identity : .opacity)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Short enough to stay under the finger.
    static let glide = 0.09
    static let release = 0.15
    /// How long a finger holds still before the slower parts of the page catch up.
    static let rest = Duration.milliseconds(180)

    /// Letting go eases back to the newest reading. Nothing moves with Reduce Motion on.
    static func releaseAnimation(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .easeOut(duration: release)
    }
}
