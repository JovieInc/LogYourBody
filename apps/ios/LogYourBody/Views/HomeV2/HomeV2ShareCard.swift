//
// HomeV2ShareCard.swift
// LogYourBody
//
import ImageIO
import SwiftUI
import Vision

/// The picture that gets shared: two photos, the change, and how long it took.
/// Plain SwiftUI over loaded photos, so it looks the same on screen and saved.
struct HomeV2ShareCard: View {
    struct Side {
        let image: UIImage?
        /// The share of the photo's top that is left out.
        let removesTop: CGFloat
    }

    static let size = CGSize(width: 302, height: 430)
    static let footer: CGFloat = 84
    private static let gap: CGFloat = 2
    private static let radius: CGFloat = 22
    private static let numberSize: CGFloat = 34

    let before: Side
    let after: Side
    let number: String?
    let unit: String
    let detail: String

    var body: some View {
        let pane = CGSize(width: (Self.size.width - Self.gap) / 2, height: Self.size.height - Self.footer)
        return VStack(spacing: 0) {
            HStack(spacing: Self.gap) {
                photo(before, size: pane)
                photo(after, size: pane)
            }
            HStack(alignment: .lastTextBaseline, spacing: HomeV2Tokens.Space.tight) {
                if let number {
                    HStack(alignment: .lastTextBaseline, spacing: HomeV2Tokens.Space.tight / 2) {
                        Text(number)
                            .font(HomeV2Tokens.Editor.display(size: Self.numberSize, weight: .semibold, relativeTo: .largeTitle))
                            .monospacedDigit()
                            .foregroundStyle(HomeV2Tokens.Colors.ink)
                        Text(unit)
                            .font(.system(size: HomeV2Tokens.TypeSize.title))
                            .foregroundStyle(HomeV2Tokens.Colors.tertiary)
                    }
                }
                Spacer(minLength: HomeV2Tokens.Space.tight)
                Text(detail)
                    .font(.system(size: HomeV2Tokens.TypeSize.small))
                    .foregroundStyle(HomeV2Tokens.Colors.secondary)
            }
            .lineLimit(1)
            .padding(.horizontal, HomeV2Tokens.Space.inset)
            .frame(height: Self.footer)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background(HomeV2Tokens.Colors.card)
        .clipShape(RoundedRectangle(cornerRadius: Self.radius, style: .continuous))
        // A fixed-size picture. What VoiceOver reads for it carries the same words.
        .dynamicTypeSize(.large)
    }

    @ViewBuilder
    private func photo(_ side: Side, size: CGSize) -> some View {
        if let image = side.image {
            Image(uiImage: HomeV2ShareCropper.crop(image, to: size, removingTop: side.removesTop))
                .resizable()
                .frame(width: size.width, height: size.height)
        } else {
            HomeV2Tokens.Colors.elevated
                .frame(width: size.width, height: size.height)
        }
    }

    static func days(from first: Date, to last: Date, calendar: Calendar = .current) -> Int {
        calendar.dateComponents([.day], from: first, to: last).day ?? 0
    }

    /// The days themselves, or only how many passed between them.
    static func detail(from first: Date?, to last: Date?, showsDates: Bool, now: Date = Date()) -> String {
        guard let first, let last else { return "" }
        return showsDates
            ? "\(HomeV2PhotoDate.text(first, now: now)) to \(HomeV2PhotoDate.text(last, now: now))"
            : HomeV2PhotoCopy.days(days(from: first, to: last))
    }
}

/// The small button's look, for controls that bring their own press.
struct HomeV2SmallLabel: View {
    let title: String

    var body: some View {
        Text(title)
            .scaledSystemFont(size: HomeV2Tokens.TypeSize.body, weight: JovieTokens.actionLabelWeight, relativeTo: .subheadline)
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(HomeV2Tokens.Colors.ctaInk)
            .padding(.horizontal, HomeV2Tokens.Space.compact + 4)
            .frame(minHeight: JovieTokens.actionControlHeight)
            .background(HomeV2Tokens.Colors.ctaFill, in: Capsule())
            .frame(minHeight: JovieTokens.minimumHitTarget)
            .contentShape(Rectangle())
    }
}

/// Finds where a face ends, on this device, so a shared card can leave it out.
enum HomeV2FaceFinder {
    static func fraction(in image: UIImage) async -> CGFloat {
        guard let picture = image.cgImage else { return HomeV2ShareCropPolicy.topFraction }
        let orientation = TorsoFocusService.cgImagePropertyOrientation(of: image.imageOrientation)
        return await Task.detached(priority: .userInitiated) {
            find(in: picture, orientation: orientation)
        }.value
    }

    nonisolated private static func find(in picture: CGImage, orientation: CGImagePropertyOrientation) -> CGFloat {
        let faces = VNDetectFaceRectanglesRequest()
        let bodies = VNDetectHumanBodyPoseRequest()
        let handler = VNImageRequestHandler(cgImage: picture, orientation: orientation, options: [:])
        do {
            try handler.perform([faces, bodies])
        } catch {
            return HomeV2ShareCropPolicy.topFraction
        }
        // Vision measures from the bottom. The card removes from the top.
        let chin = (faces.results ?? []).map { 1 - $0.boundingBox.minY }.max()
        let body = bodies.results?.first
        let head: [VNHumanBodyPoseObservation.JointName] = [.nose, .leftEye, .rightEye, .leftEar, .rightEar]
        let hasHead = head.contains { joint($0, in: body) != nil }
        let neck = hasHead ? joint(.neck, in: body).map { 1 - $0.y } : nil
        return HomeV2ShareCropPolicy.fraction(chin: chin, neck: neck, foundBody: body != nil && !hasHead)
    }

    nonisolated private static func joint(
        _ name: VNHumanBodyPoseObservation.JointName, in body: VNHumanBodyPoseObservation?
    ) -> CGPoint? {
        guard let point = try? body?.recognizedPoint(name), point.confidence >= 0.3 else { return nil }
        return point.location
    }
}
