// Lays a simulator recording's frames out on PNG sheets, so the picture branch can carry them.
// swift film-strips.swift <video> <folder>
import AVFoundation
import ImageIO
import UniformTypeIdentifiers

let video = AVURLAsset(url: URL(fileURLWithPath: CommandLine.arguments[1]))
let folder = CommandLine.arguments[2]
let (columns, rows, width, height, rate) = (8, 4, 400, 869, 20.0)
let duration = try await video.load(.duration).seconds
let generator = AVAssetImageGenerator(asset: video)
generator.maximumSize = CGSize(width: width, height: height)
generator.requestedTimeToleranceBefore = CMTime(seconds: 0.05, preferredTimescale: 600)
generator.requestedTimeToleranceAfter = .zero
let frames = Int(duration * rate)
print("seconds \(duration) frames \(frames)")
let perSheet = columns * rows
for sheet in 0..<min(55, (frames + perSheet - 1) / perSheet) {
    let context = CGContext(data: nil, width: columns * width, height: rows * height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    for slot in 0..<perSheet where sheet * perSheet + slot < frames {
        let time = CMTime(seconds: Double(sheet * perSheet + slot) / rate, preferredTimescale: 600)
        guard let image = try? await generator.image(at: time).image else { continue }
        context.draw(image, in: CGRect(x: slot % columns * width, y: (rows - 1 - slot / columns) * height,
                                       width: width, height: height))
    }
    let url = URL(fileURLWithPath: "\(folder)/iphone-6.9-strip-\(String(format: "%02d", sheet)).png")
    let file = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(file, context.makeImage()!, nil)
    CGImageDestinationFinalize(file)
}
