import CoreGraphics
import Foundation
import ImageIO

// Kept identical to the Flutter SDK (ios/Classes/VerifNerImage.swift, with
// lib/src/native/image_ops.dart for what the flow asks of it) and the React
// Native SDK (ios/VerifNerImage.swift).
//
// The photo work: cuts a region of a photo as displayed (EXIF orientation
// applied), scales it and writes a JPEG to the app's own temporary
// directory. ImageIO decodes a downscaled, upright copy first, so a 12 MP
// shot never sits whole in memory when the output is small.

/// A JPEG written by `ImageOps.crop`, in the app's temporary directory.
struct Cropped: Sendable, Equatable {
    /// Its location on the device: a file URL.
    let url: URL
    /// In pixels.
    let width: Int
    /// In pixels.
    let height: Int
    /// Its size on disk.
    let bytes: Int
}

/// Why photo work failed: what went wrong, never the path or the picture.
struct ImageWorkError: Error, Equatable, CustomStringConvertible {
    let reason: String

    init(_ reason: String) {
        self.reason = reason
    }

    var description: String { reason }
}

/// What the capture flow needs from the photo work; a fake in tests.
protocol ImageOps: Sendable {
    /// `region` of the photo at `url` as displayed, scaled to `output`, as a
    /// JPEG at `quality` (0 to 1).
    func crop(_ url: URL, region: CGRect, output: CGSize, quality: Double) async throws -> Cropped

    /// The size of the photo at `url` as displayed (EXIF rotation applied).
    func size(_ url: URL) async throws -> CGSize

    /// A JPEG of an RGBA buffer, in memory.
    func encodeJpeg(_ rgba: [UInt8], width: Int, height: Int, quality: Double) async throws -> Data

    /// Deletes a file the flow made. Never fails.
    func discard(_ url: URL) async
}

/// The photo work on ImageIO, off the main thread: one job at a time, in
/// order, so a `clear` asked first runs before any crop.
final class NativeImageOps: ImageOps {
    /// Where the crops are written.
    let directory: URL
    private let queue = DispatchQueue(label: "com.verifner.image")

    /// Crops written to `directory`, by default the SDK's folder in the
    /// app's temporary directory.
    init(directory: URL = NativeImage.defaultDirectory) {
        self.directory = directory
    }

    func crop(_ url: URL, region: CGRect, output: CGSize, quality: Double) async throws -> Cropped {
        let dir = directory
        return try await run {
            try NativeImage.crop(
                url,
                region: region,
                outWidth: Int(Double(output.width).rounded()),
                outHeight: Int(Double(output.height).rounded()),
                quality: quality,
                into: dir
            )
        }
    }

    func size(_ url: URL) async throws -> CGSize {
        try await run { try NativeImage.size(url) }
    }

    func encodeJpeg(_ rgba: [UInt8], width: Int, height: Int, quality: Double) async throws -> Data {
        try await run { try NativeImage.encodeJpeg(rgba, width: width, height: height, quality: quality) }
    }

    func discard(_ url: URL) async {
        // Already gone, or never written: nothing to do.
        try? FileManager.default.removeItem(at: url)
    }

    /// Deletes what an earlier run left in `directory`: its files are never
    /// needed again. Call it when a flow starts.
    func clear() async {
        let dir = directory
        _ = try? await run { NativeImage.clear(dir) }
    }

    private func run<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                continuation.resume(with: Result { try work() })
            }
        }
    }
}

/// The ImageIO work itself, synchronous: `NativeImageOps` runs it off the
/// main thread, and the camera on its own queue.
enum NativeImage {
    /// The SDK's folder in the app's temporary directory.
    static var defaultDirectory: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("verifner", isDirectory: true)
    }

    /// `dir`, created when missing.
    static func outputDir(_ dir: URL = defaultDirectory) -> URL {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// Files from an earlier run are never needed again.
    static func clear(_ dir: URL = defaultDirectory) {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        for name in names {
            try? FileManager.default.removeItem(at: dir.appendingPathComponent(name))
        }
    }

    private static func source(_ url: URL) throws -> (CGImageSource, Int, Int, Int) {
        guard url.isFileURL,
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let rawW = props[kCGImagePropertyPixelWidth] as? Int,
              let rawH = props[kCGImagePropertyPixelHeight] as? Int
        else { throw ImageWorkError("cannot read the photo") }
        let orientation = (props[kCGImagePropertyOrientation] as? Int) ?? 1
        return (source, rawW, rawH, orientation)
    }

    /// The photo's size as displayed: width and height swap for orientations
    /// 5 to 8.
    static func size(_ url: URL) throws -> CGSize {
        let (_, rawW, rawH, orientation) = try source(url)
        return CGSize(width: orientation >= 5 ? rawH : rawW, height: orientation >= 5 ? rawW : rawH)
    }

    /// `region` of the photo at `url` as displayed, scaled to
    /// `outWidth` × `outHeight`, written as a JPEG at `quality` into `dir`.
    static func crop(
        _ url: URL,
        region: CGRect,
        outWidth requestedW: Int,
        outHeight requestedH: Int,
        quality q: Double,
        into dir: URL = defaultDirectory
    ) throws -> Cropped {
        let outW = max(1, requestedW)
        let outH = max(1, requestedH)
        let quality = min(1, max(0.01, q))
        let (source, rawW, rawH, orientation) = try source(url)
        let shownW = CGFloat(orientation >= 5 ? rawH : rawW)
        let shownH = CGFloat(orientation >= 5 ? rawW : rawH)

        // An upright copy just large enough for the output.
        let scale = min(1, max(CGFloat(outW) / region.width, CGFloat(outH) / region.height))
        let maxPixels = max(1, Int((max(shownW, shownH) * scale).rounded(.up)))
        let thumbOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ]
        guard let upright = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions as CFDictionary) else {
            throw ImageWorkError("cannot decode the photo")
        }

        let fx = CGFloat(upright.width) / shownW
        let fy = CGFloat(upright.height) / shownH
        let cut = CGRect(
            x: region.minX * fx,
            y: region.minY * fy,
            width: region.width * fx,
            height: region.height * fy
        )
        .integral
        .intersection(CGRect(x: 0, y: 0, width: upright.width, height: upright.height))
        guard !cut.isEmpty, let piece = upright.cropping(to: cut) else {
            throw ImageWorkError("empty region")
        }

        let data = try jpeg(draw: piece, width: outW, height: outH, quality: quality)
        let file = outputDir(dir).appendingPathComponent("crop-\(UUID().uuidString).jpg")
        try data.write(to: file, options: .atomic)
        return Cropped(url: file, width: outW, height: outH, bytes: data.count)
    }

    /// A JPEG of an RGBA buffer, kept in memory: the liveness frames, a few
    /// kilobytes each.
    static func encodeJpeg(_ rgba: [UInt8], width: Int, height: Int, quality: Double) throws -> Data {
        guard width > 0, height > 0, rgba.count >= width * height * 4,
              let provider = CGDataProvider(data: Data(rgba) as CFData),
              let image = CGImage(
                  width: width,
                  height: height,
                  bitsPerComponent: 8,
                  bitsPerPixel: 32,
                  bytesPerRow: width * 4,
                  space: CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                  provider: provider,
                  decode: nil,
                  shouldInterpolate: false,
                  intent: .defaultIntent
              )
        else { throw ImageWorkError("bad frame") }
        return try jpeg(draw: image, width: width, height: height, quality: quality)
    }

    private static func jpeg(draw image: CGImage, width: Int, height: Int, quality: Double) throws -> Data {
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { throw ImageWorkError("cannot scale the photo") }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let out = ctx.makeImage() else { throw ImageWorkError("cannot scale the photo") }
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil) else {
            throw ImageWorkError("cannot encode the photo")
        }
        CGImageDestinationAddImage(dest, out, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { throw ImageWorkError("cannot encode the photo") }
        return data as Data
    }
}
