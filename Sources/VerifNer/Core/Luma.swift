import CoreGraphics

// Kept identical to the Flutter SDK (lib/src/core/luma.dart). The React
// Native SDK decodes a small JPEG instead (src/core/pixels.ts); what comes out,
// the small grayscale image, is the same.
//
// From a camera frame to the small grayscale image `Quality.swift` and the
// face finder score. The camera streams YUV or BGRA frames: the Y plane is
// already luma, so nothing is decoded. Each function reads a region of the
// frame and samples it down to about `targetWidth` pixels wide, nearest
// neighbour, which is all a sharpness score needs.

/// A small grayscale image.
struct GrayImage: Sendable, Equatable {
    /// One byte per pixel, row-major.
    let gray: [UInt8]
    /// In pixels.
    let width: Int
    /// In pixels.
    let height: Int
}

/// The size `region` is sampled down to: `targetWidth` wide at most, never
/// up.
func sampledSize(_ region: CGRect, targetWidth: Int) -> CGSize {
    let w = Int(Double(region.size.width).rounded())
    let h = Int(Double(region.size.height).rounded())
    if w <= targetWidth { return CGSize(width: w, height: h) }
    let scale = Double(targetWidth) / Double(w)
    return CGSize(width: targetWidth, height: max(1, Int((Double(h) * scale).rounded())))
}

/// Samples `region` of a one-byte-per-pixel plane (a YUV frame's Y plane)
/// whose rows are `rowStride` bytes apart.
func lumaFromPlane(
    _ plane: UnsafeBufferPointer<UInt8>,
    rowStride: Int,
    region: CGRect,
    targetWidth: Int = 320
) -> GrayImage {
    sample(region, targetWidth) { out, columns, w, h, y0, sy in
        for y in 0..<h {
            let row = (y0 + Int((Double(y) * sy).rounded(.down))) * rowStride
            for x in 0..<w {
                out[y * w + x] = plane[row + columns[x]]
            }
        }
    }
}

/// Samples `region` of a one-byte-per-pixel plane held in an array.
func lumaFromPlane(_ plane: [UInt8], rowStride: Int, region: CGRect, targetWidth: Int = 320) -> GrayImage {
    plane.withUnsafeBufferPointer {
        lumaFromPlane($0, rowStride: rowStride, region: region, targetWidth: targetWidth)
    }
}

/// Samples `region` of a four-bytes-per-pixel frame: `bgra` on iOS, `rgba`
/// otherwise.
func lumaFromColor(
    _ bytes: UnsafeBufferPointer<UInt8>,
    rowStride: Int,
    region: CGRect,
    bgra: Bool,
    targetWidth: Int = 320
) -> GrayImage {
    let r = bgra ? 2 : 0
    let b = bgra ? 0 : 2
    return sample(region, targetWidth) { out, columns, w, h, y0, sy in
        for y in 0..<h {
            let row = (y0 + Int((Double(y) * sy).rounded(.down))) * rowStride
            for x in 0..<w {
                let p = row + columns[x] * 4
                let v = (Int(bytes[p + r]) * 77 + Int(bytes[p + 1]) * 150 + Int(bytes[p + b]) * 29) >> 8
                out[y * w + x] = UInt8(truncatingIfNeeded: v)
            }
        }
    }
}

/// Samples `region` of a four-bytes-per-pixel frame held in an array.
func lumaFromColor(
    _ bytes: [UInt8],
    rowStride: Int,
    region: CGRect,
    bgra: Bool,
    targetWidth: Int = 320
) -> GrayImage {
    bytes.withUnsafeBufferPointer {
        lumaFromColor($0, rowStride: rowStride, region: region, bgra: bgra, targetWidth: targetWidth)
    }
}

/// The sampling grid shared by both readers: the output size, the source
/// column of each output column (worked out once, not per pixel), the first
/// source row and the row step. `fill` writes every output byte.
private func sample(
    _ region: CGRect,
    _ targetWidth: Int,
    _ fill: (
        _ out: inout UnsafeMutableBufferPointer<UInt8>,
        _ columns: [Int],
        _ w: Int,
        _ h: Int,
        _ y0: Int,
        _ sy: Double
    ) -> Void
) -> GrayImage {
    let size = sampledSize(region, targetWidth: targetWidth)
    let w = Int(size.width)
    let h = Int(size.height)
    let x0 = Int(Double(region.origin.x).rounded(.down))
    let y0 = Int(Double(region.origin.y).rounded(.down))
    let sx = Double(region.size.width) / Double(w)
    let sy = Double(region.size.height) / Double(h)
    var columns = [Int](repeating: 0, count: w)
    for x in 0..<w {
        columns[x] = x0 + Int((Double(x) * sx).rounded(.down))
    }
    let gray = [UInt8](unsafeUninitializedCapacity: w * h) { out, count in
        fill(&out, columns, w, h, y0, sy)
        count = w * h
    }
    return GrayImage(gray: gray, width: w, height: h)
}
