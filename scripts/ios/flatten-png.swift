// Rewrite a fully opaque simulator PNG as RGB. App Store screenshots cannot
// carry alpha. Refuses transparent pixels or an unexpected size.
import CoreGraphics
import Foundation
import ImageIO

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("::error::\(message)\n".utf8))
    exit(1)
}

let arguments = CommandLine.arguments
guard arguments.count == 3 else { fail("Usage: flatten-png.swift INPUT OUTPUT") }
guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: arguments[1]) as CFURL, nil),
      let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { fail("Unreadable capture") }
guard image.width == 1_320, image.height == 2_868 else {
    fail("Capture is \(image.width)x\(image.height), expected 1320x2868")
}
let space = image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!

func draw(_ info: CGImageAlphaInfo) -> CGContext {
    guard let context = CGContext(
        data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
        bytesPerRow: image.width * 4, space: space, bitmapInfo: info.rawValue
    ) else { fail("Cannot create a bitmap context") }
    context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    return context
}

let checked = draw(.premultipliedLast)
let pixels = checked.data!.assumingMemoryBound(to: UInt8.self)
for offset in stride(from: 3, to: image.width * image.height * 4, by: 4) where pixels[offset] != 255 {
    fail("Capture has transparent pixels")
}
guard let opaque = draw(.noneSkipLast).makeImage(),
      let destination = CGImageDestinationCreateWithURL(
          URL(fileURLWithPath: arguments[2]) as CFURL, "public.png" as CFString, 1, nil
      ) else { fail("Cannot write the capture") }
CGImageDestinationAddImage(destination, opaque, nil)
guard CGImageDestinationFinalize(destination) else { fail("Cannot write the capture") }
