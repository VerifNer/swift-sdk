// Synthetic pictures for the image tests: drawn here, never a photo.
import CoreGraphics
import Foundation
import ImageIO
import XCTest

/// A fresh folder of its own in the temporary directory, deleted when the
/// test ends.
func scratchFolder(_ test: XCTestCase) throws -> URL {
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("verifner-tests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    test.addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
    return dir
}

/// Writes a `width` × `height` JPEG (stored pixels, before any rotation)
/// whose pixel (x, y), from the top left, is `pixel(x, y)` as RGB, with
/// `orientation` as its EXIF orientation.
func writeJpeg(
    _ url: URL,
    width: Int,
    height: Int,
    orientation: Int = 1,
    quality: Double = 0.95,
    pixel: (Int, Int) -> (UInt8, UInt8, UInt8)
) throws {
    var rgba = [UInt8](repeating: 255, count: width * height * 4)
    for y in 0..<height {
        for x in 0..<width {
            let (r, g, b) = pixel(x, y)
            let i = (y * width + x) * 4
            rgba[i] = r
            rgba[i + 1] = g
            rgba[i + 2] = b
        }
    }
    let image = try XCTUnwrap(rgba.withUnsafeMutableBytes { raw -> CGImage? in
        CGContext(
            data: raw.baseAddress,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        )?.makeImage()
    })
    let dest = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, "public.jpeg" as CFString, 1, nil))
    let props: [CFString: Any] = [
        kCGImagePropertyOrientation: orientation,
        kCGImageDestinationLossyCompressionQuality: quality,
    ]
    CGImageDestinationAddImage(dest, image, props as CFDictionary)
    XCTAssertTrue(CGImageDestinationFinalize(dest))
}

/// The stored pixels of an image (no rotation applied), as RGBA rows.
func decodeRgba(_ data: Data) throws -> (rgba: [UInt8], width: Int, height: Int) {
    let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
    let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
    let w = image.width, h = image.height
    var rgba = [UInt8](repeating: 0, count: w * h * 4)
    let drawn = rgba.withUnsafeMutableBytes { raw -> Bool in
        guard let ctx = CGContext(
            data: raw.baseAddress,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return false }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return true
    }
    XCTAssertTrue(drawn)
    return (rgba, w, h)
}

/// The RGB of pixel (x, y) of `img`, from the top left.
func rgb(_ img: (rgba: [UInt8], width: Int, height: Int), _ x: Int, _ y: Int) -> [UInt8] {
    let i = (y * img.width + x) * 4
    return Array(img.rgba[i..<(i + 3)])
}

/// Repeatable noise: a JPEG of it is heavy.
struct Noise {
    private var state: UInt32

    init(seed: UInt32) {
        state = seed
    }

    mutating func next() -> UInt8 {
        state = state &* 1_664_525 &+ 1_013_904_223
        return UInt8(truncatingIfNeeded: state >> 24)
    }
}
