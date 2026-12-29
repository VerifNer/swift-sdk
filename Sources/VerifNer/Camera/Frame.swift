import CoreGraphics
import CoreVideo

// Kept identical to the Flutter SDK (lib/src/camera/frame.dart, with the
// iOS half of lib/src/camera/adapter.dart). The React Native SDK takes
// preview snapshots instead; what the checks read is the same.
//
// A camera preview frame, copied out of the camera's buffer. `Camera` asks
// AVFoundation for upright, unmirrored frames, so on iOS `quarterTurns` is 0
// and `mirrored` false; both are kept so the same reader serves any
// orientation. Everything the flow asks of a frame is in upright
// coordinates; these functions read the sensor's pixels through that
// rotation, so no frame is ever rotated or decoded whole.

/// How a frame's bytes are laid out.
enum PixelLayout: Sendable, Equatable {
    /// A Y plane, then U and V planes, each with its strides. A biplanar
    /// buffer gives its one CbCr plane twice, at offsets 0 and 1.
    case yuv420
    /// One plane, four bytes per pixel, blue first.
    case bgra8888
}

/// One plane of a frame.
struct FramePlane: Sendable, Equatable {
    /// Its bytes.
    let bytes: [UInt8]
    /// Bytes from one row to the next.
    let rowStride: Int
    /// Bytes from one pixel to the next (1, or 2 for interleaved chroma).
    let pixelStride: Int
    /// Where its first pixel is in `bytes`: 1 for the V of interleaved
    /// CbCr.
    let offset: Int

    /// One plane of a frame.
    init(_ bytes: [UInt8], _ rowStride: Int, _ pixelStride: Int = 1, offset: Int = 0) {
        self.bytes = bytes
        self.rowStride = rowStride
        self.pixelStride = pixelStride
        self.offset = offset
    }

    /// Whether `width` × `height` pixels of `bytesPerPixel` fit in it.
    func holds(width: Int, height: Int, bytesPerPixel: Int = 1) -> Bool {
        guard width > 0, height > 0, rowStride > 0, pixelStride > 0, offset >= 0 else { return false }
        let last = offset + (height - 1) * rowStride + (width - 1) * max(pixelStride, bytesPerPixel)
        return last + bytesPerPixel <= bytes.count
    }
}

/// A preview frame.
struct CameraFrame: Sendable, Equatable {
    /// In the sensor's orientation.
    let width: Int
    /// In the sensor's orientation.
    let height: Int
    /// How `planes` are laid out.
    let layout: PixelLayout
    /// The frame's bytes.
    let planes: [FramePlane]
    /// Quarter turns clockwise that make the frame upright.
    let quarterTurns: Int
    /// Flipped left to right compared with a photo: the liveness challenge
    /// is then sent as the frames show it.
    let mirrored: Bool

    /// A preview frame.
    init(
        width: Int,
        height: Int,
        layout: PixelLayout,
        planes: [FramePlane],
        quarterTurns: Int = 0,
        mirrored: Bool = false
    ) {
        self.width = width
        self.height = height
        self.layout = layout
        self.planes = planes
        self.quarterTurns = quarterTurns
        self.mirrored = mirrored
    }

    private var q: Int { ((quarterTurns % 4) + 4) % 4 }

    /// The frame as seen upright.
    var upright: CGSize {
        q % 2 == 1 ? CGSize(width: height, height: width) : CGSize(width: width, height: height)
    }

    /// The sensor pixel behind upright pixel (`u`, `v`): `(x, y)`.
    func sensorPixel(_ u: Int, _ v: Int) -> (Int, Int) {
        switch q {
        case 1: (v, height - 1 - u)
        case 2: (width - 1 - u, height - 1 - v)
        case 3: (width - 1 - v, u)
        default: (u, v)
        }
    }

    /// Whether the luma of every pixel can be read: a short or missing plane
    /// makes the frame unreadable, never a crash.
    var lumaReadable: Bool {
        guard let p = planes.first else { return false }
        return p.holds(width: width, height: height, bytesPerPixel: layout == .bgra8888 ? 4 : 1)
    }

    /// Whether its colours can be read too.
    var colourReadable: Bool {
        guard lumaReadable else { return false }
        if layout == .bgra8888 { return true }
        guard planes.count >= 3 else { return false }
        let cw = (width + 1) / 2
        let ch = (height + 1) / 2
        return planes[1].holds(width: cw, height: ch) && planes[2].holds(width: cw, height: ch)
    }

    fileprivate func luma(_ x: Int, _ y: Int) -> Int {
        let p = planes[0]
        if layout == .bgra8888 {
            let i = p.offset + y * p.rowStride + x * 4
            let b = p.bytes
            return (Int(b[i + 2]) * 77 + Int(b[i + 1]) * 150 + Int(b[i]) * 29) >> 8
        }
        return Int(p.bytes[p.offset + y * p.rowStride + x * p.pixelStride])
    }
}

extension CameraFrame {
    /// A copy of a camera buffer: `kCVPixelFormatType_420YpCbCr8BiPlanarFullRange`
    /// or `kCVPixelFormatType_32BGRA`. Nil for any other format. The copy
    /// lets AVFoundation have its buffer back at once.
    init?(pixelBuffer: CVPixelBuffer, quarterTurns: Int = 0, mirrored: Bool = false) {
        let format = CVPixelBufferGetPixelFormatType(pixelBuffer)
        guard format == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange || format == kCVPixelFormatType_32BGRA
        else { return nil }
        guard CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }

        func copy(_ base: UnsafeMutableRawPointer?, _ count: Int) -> [UInt8]? {
            guard let base, count > 0 else { return nil }
            return [UInt8](UnsafeRawBufferPointer(start: base, count: count))
        }

        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        if format == kCVPixelFormatType_32BGRA {
            let stride = CVPixelBufferGetBytesPerRow(pixelBuffer)
            guard let bytes = copy(CVPixelBufferGetBaseAddress(pixelBuffer), stride * height) else { return nil }
            self.init(
                width: width,
                height: height,
                layout: .bgra8888,
                planes: [FramePlane(bytes, stride)],
                quarterTurns: quarterTurns,
                mirrored: mirrored
            )
            return
        }
        guard CVPixelBufferGetPlaneCount(pixelBuffer) >= 2 else { return nil }
        let yStride = CVPixelBufferGetBytesPerRowOfPlane(pixelBuffer, 0)
        let cStride = CVPixelBufferGetBytesPerRowOfPlane(pixelBuffer, 1)
        guard
            let y = copy(
                CVPixelBufferGetBaseAddressOfPlane(pixelBuffer, 0),
                yStride * CVPixelBufferGetHeightOfPlane(pixelBuffer, 0)
            ),
            let c = copy(
                CVPixelBufferGetBaseAddressOfPlane(pixelBuffer, 1),
                cStride * CVPixelBufferGetHeightOfPlane(pixelBuffer, 1)
            )
        else { return nil }
        // Cb and Cr interleaved: the same bytes, one apart. The array is
        // shared, not copied again.
        self.init(
            width: width,
            height: height,
            layout: .yuv420,
            planes: [FramePlane(y, yStride), FramePlane(c, cStride, 2), FramePlane(c, cStride, 2, offset: 1)],
            quarterTurns: quarterTurns,
            mirrored: mirrored
        )
    }
}

/// `region` of the upright frame, sampled down to `targetWidth` pixels wide
/// at most, in grey: what the quality checks and the face finder read. Nil
/// when the frame cannot be read or the region misses it.
func uprightGray(_ f: CameraFrame, _ region: CGRect, targetWidth: Int = 320) -> GrayImage? {
    guard f.lumaReadable else { return nil }
    let all = CGRect(origin: .zero, size: f.upright)
    let r = region.intersection(all)
    guard !r.isNull, r.width > 0, r.height > 0 else { return nil }
    let size = sampledSize(r, targetWidth: targetWidth)
    let w = max(1, Int(size.width))
    let h = max(1, Int(size.height))
    // Upright and plain (what `Camera` streams): the shared readers.
    if f.quarterTurns % 4 == 0, Int(size.width) >= 1, Int(size.height) >= 1 {
        let p = f.planes[0]
        return p.bytes.withUnsafeBufferPointer { buffer in
            let bytes = UnsafeBufferPointer(rebasing: buffer[p.offset...])
            switch f.layout {
            case .bgra8888:
                return lumaFromColor(bytes, rowStride: p.rowStride, region: r, bgra: true, targetWidth: targetWidth)
            case .yuv420 where p.pixelStride == 1:
                return lumaFromPlane(bytes, rowStride: p.rowStride, region: r, targetWidth: targetWidth)
            case .yuv420:
                return turned(f, r, w, h)
            }
        }
    }
    return turned(f, r, w, h)
}

/// The general reader, through the rotation.
private func turned(_ f: CameraFrame, _ r: CGRect, _ w: Int, _ h: Int) -> GrayImage {
    let u0 = Int(Double(r.minX).rounded(.down))
    let v0 = Int(Double(r.minY).rounded(.down))
    let su = Double(r.width) / Double(w)
    let sv = Double(r.height) / Double(h)
    var out = [UInt8](repeating: 0, count: w * h)
    for y in 0..<h {
        let v = v0 + Int((Double(y) * sv).rounded(.down))
        for x in 0..<w {
            let (sx, sy) = f.sensorPixel(u0 + Int((Double(x) * su).rounded(.down)), v)
            out[y * w + x] = UInt8(truncatingIfNeeded: f.luma(sx, sy))
        }
    }
    return GrayImage(gray: out, width: w, height: h)
}

/// The whole frame, upright, at most `maxEdge` pixels on its long edge, as
/// RGBA: a liveness frame before it is encoded. Nil when the frame cannot be
/// read.
func uprightRgba(_ f: CameraFrame, maxEdge: Int = 320) -> (rgba: [UInt8], width: Int, height: Int)? {
    guard f.colourReadable else { return nil }
    let up = f.upright
    let uw = Double(up.width), uh = Double(up.height)
    let scale = min(1, Double(maxEdge) / max(uw, uh))
    let w = max(1, Int((uw * scale).rounded()))
    let h = max(1, Int((uh * scale).rounded()))
    var out = [UInt8](repeating: 0, count: w * h * 4)
    let su = uw / Double(w)
    let sv = uh / Double(h)
    let p0 = f.planes[0]
    for y in 0..<h {
        let v = Int((Double(y) * sv).rounded(.down))
        for x in 0..<w {
            let (sx, sy) = f.sensorPixel(Int((Double(x) * su).rounded(.down)), v)
            let o = (y * w + x) * 4
            if f.layout == .bgra8888 {
                let i = p0.offset + sy * p0.rowStride + sx * 4
                out[o] = p0.bytes[i + 2]
                out[o + 1] = p0.bytes[i + 1]
                out[o + 2] = p0.bytes[i]
            } else {
                // Full-range BT.601, what the camera is asked for.
                let yy = Double(f.luma(sx, sy))
                let pu = f.planes[1]
                let pv = f.planes[2]
                let cu = Double(Int(pu.bytes[pu.offset + (sy >> 1) * pu.rowStride + (sx >> 1) * pu.pixelStride]) - 128)
                let cv = Double(Int(pv.bytes[pv.offset + (sy >> 1) * pv.rowStride + (sx >> 1) * pv.pixelStride]) - 128)
                out[o] = clampByte(yy + 1.402 * cv)
                out[o + 1] = clampByte(yy - 0.344136 * cu - 0.714136 * cv)
                out[o + 2] = clampByte(yy + 1.772 * cu)
            }
            out[o + 3] = 255
        }
    }
    return (rgba: out, width: w, height: h)
}

private func clampByte(_ v: Double) -> UInt8 {
    UInt8(min(255, max(0, v.rounded())))
}
