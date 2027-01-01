import UIKit
import Vision
import XCTest
@testable import LogYourBody

@MainActor
enum ShareCardRenderOracle {
    static let stepTitle = CGRect(x: 0.075, y: 0.553, width: 0.145, height: 0.026)
    static let stepUnit = CGRect(x: 0.075, y: 0.580, width: 0.145, height: 0.021)
    /// Where the square card's header draws its badge, read from the card's own layout so it moves with the design.
    static var avatarDisclosure: CGRect {
        let canvas = BodyScoreShareAspect.square.pixelSize
        let layout = ShareCardLayout(size: canvas, aspect: .square, includesMetrics: false)
        let line = UIFont.systemFont(ofSize: layout.badgeFontSize, weight: .medium).lineHeight
        let name = layout.brandFontSize * 0.9 + layout.headerTextSpacing
        let top = layout.topPadding + max(0, (layout.headerMinHeight - name - line) / 2) + name
        return CGRect(x: (layout.horizontalPadding - 12) / canvas.width, y: (top - 2) / canvas.height,
                      width: 0.33, height: (line + 10) / canvas.height)
    }
    private static let hero = CGRect(x: 0.02, y: 0.36, width: 0.57, height: 0.24)

    private static func pixels(_ region: CGRect, width: Int, height: Int) -> CGRect {
        CGRect(x: region.minX * CGFloat(width), y: region.minY * CGFloat(height),
               width: region.width * CGFloat(width), height: region.height * CGFloat(height)).integral
    }

    static func isolatedText(_ image: UIImage, in region: CGRect) throws -> String {
        let source = try XCTUnwrap(image.cgImage)
        let crop = try XCTUnwrap(source.cropping(to: pixels(region, width: source.width, height: source.height)))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let size = CGSize(width: crop.width * 2 + 32, height: crop.height * 2 + 32)
        let scaled = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.black.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            UIImage(cgImage: crop).draw(in: CGRect(x: 16, y: 16, width: crop.width * 2, height: crop.height * 2))
        }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["en-US"]
        request.usesLanguageCorrection = false
        try VNImageRequestHandler(cgImage: XCTUnwrap(scaled.cgImage), options: [:]).perform([request])
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: " ")
    }

    static func hasSeparatedStoryStepsLabels(_ image: UIImage) throws -> Bool {
        let title = try isolatedText(image, in: stepTitle)
        let unit = try isolatedText(image, in: stepUnit)
        return title.lowercased() == "steps" && unit.lowercased() == "steps"
    }

    static func hasSquareAvatarDisclosure(_ image: UIImage) throws -> Bool {
        try isolatedText(image, in: avatarDisclosure).lowercased() == "illustrative, not body fat"
    }

    static func removing(_ region: CGRect, from image: UIImage) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = image.scale
        return UIGraphicsImageRenderer(size: image.size, format: format).image { context in
            image.draw(at: .zero)
            UIColor.black.setFill()
            context.fill(pixels(region, width: Int(image.size.width), height: Int(image.size.height)))
        }
    }

    static func shiftedLeft(_ image: UIImage, by fraction: CGFloat) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = image.scale
        return UIGraphicsImageRenderer(size: image.size, format: format).image { context in
            UIColor.black.setFill()
            context.fill(CGRect(origin: .zero, size: image.size))
            image.draw(at: CGPoint(x: -fraction * image.size.width, y: 0))
        }
    }

    static func scoreBounds(_ image: UIImage) throws -> CGRect {
        try whiteBounds(image, in: hero)
    }

    /// Left edge of the white glyphs on the rows of a Vision line, whose box counts up from the bottom.
    /// Vision on iOS 27 pads the box around the hero digits past their drawn edge.
    static func inkMinX(_ image: UIImage, rowsOf box: CGRect) throws -> CGFloat {
        try whiteBounds(image, in: CGRect(x: 0, y: 1 - box.maxY, width: box.maxX, height: box.height)).minX
    }

    private static func whiteBounds(_ image: UIImage, in area: CGRect) throws -> CGRect {
        let source = try XCTUnwrap(image.cgImage)
        let region = pixels(area, width: source.width, height: source.height)
            .intersection(CGRect(x: 0, y: 0, width: source.width, height: source.height))
        let crop = try XCTUnwrap(source.cropping(to: region))
        let width = crop.width
        let height = crop.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        return try bytes.withUnsafeMutableBytes { buffer in
            let context = try XCTUnwrap(CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            context.draw(crop, in: CGRect(x: 0, y: 0, width: width, height: height))
            var minX = width
            var minY = height
            var maxX = -1
            var maxY = -1
            for y in 0..<height {
                for x in 0..<width {
                    let index = (y * width + x) * 4
                    guard buffer[index] >= 245, buffer[index + 1] >= 245, buffer[index + 2] >= 245 else { continue }
                    minX = min(minX, x)
                    minY = min(minY, y)
                    maxX = max(maxX, x)
                    maxY = max(maxY, y)
                }
            }
            let bounds = maxX >= minX && maxY >= minY ? CGRect(
                x: (region.minX + CGFloat(minX)) / CGFloat(source.width),
                y: (region.minY + CGFloat(minY)) / CGFloat(source.height),
                width: CGFloat(maxX - minX + 1) / CGFloat(source.width),
                height: CGFloat(maxY - minY + 1) / CGFloat(source.height)
            ) : nil
            return try XCTUnwrap(bounds, "No white hero glyphs in the render")
        }
    }

    static func matchesHeroParity(_ preview: CGRect, _ export: CGRect) -> Bool {
        abs(preview.midX - export.midX) <= 0.02 && abs(preview.midY - export.midY) <= 0.02 &&
            abs(preview.width - export.width) <= 0.025 && abs(preview.height - export.height) <= 0.02
    }
}
