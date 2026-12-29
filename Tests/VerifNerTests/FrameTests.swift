// Kept in step with the Flutter SDK's test/frame_test.dart. Its "camera
// plugin frames" group becomes the CVPixelBuffer tests at the end: the
// buffers AVFoundation hands over, built here.
import CoreGraphics
import CoreVideo
import XCTest
@testable import VerifNer

// A 4×2 sensor frame whose luma counts 0..7 row by row, with a row stride
// wider than the row, as cameras pad them.
private let w = 4
private let h = 2
private let stride = 6

private func yPlane() -> [UInt8] {
    var b = [UInt8](repeating: 0, count: stride * h)
    for y in 0..<h {
        for x in 0..<w {
            b[y * stride + x] = UInt8(y * w + x)
        }
    }
    return b
}

private func yuv(_ turns: Int, u: [UInt8]? = nil, v: [UInt8]? = nil, uvStride: Int = 1) -> CameraFrame {
    CameraFrame(
        width: w,
        height: h,
        layout: .yuv420,
        planes: [
            FramePlane(yPlane(), stride),
            FramePlane(u ?? [UInt8](repeating: 128, count: 8), 4, uvStride),
            FramePlane(v ?? [UInt8](repeating: 128, count: 8), 4, uvStride),
        ],
        quarterTurns: turns
    )
}

private func whole(_ f: CameraFrame) -> [UInt8]? {
    uprightGray(f, CGRect(origin: .zero, size: f.upright))?.gray
}

/// A camera buffer of `format`; `fill` writes plane `i` through its base
/// address and row stride.
private func pixelBuffer(
    _ format: OSType,
    _ width: Int,
    _ height: Int,
    fill: (_ plane: Int, _ base: UnsafeMutablePointer<UInt8>, _ rowStride: Int) -> Void
) throws -> CVPixelBuffer {
    var made: CVPixelBuffer?
    let attrs = [kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()] as CFDictionary
    XCTAssertEqual(CVPixelBufferCreate(nil, width, height, format, attrs, &made), kCVReturnSuccess)
    let pb = try XCTUnwrap(made)
    CVPixelBufferLockBaseAddress(pb, [])
    defer { CVPixelBufferUnlockBaseAddress(pb, []) }
    if CVPixelBufferIsPlanar(pb) {
        for i in 0..<CVPixelBufferGetPlaneCount(pb) {
            let base = try XCTUnwrap(CVPixelBufferGetBaseAddressOfPlane(pb, i))
            fill(i, base.assumingMemoryBound(to: UInt8.self), CVPixelBufferGetBytesPerRowOfPlane(pb, i))
        }
    } else {
        let base = try XCTUnwrap(CVPixelBufferGetBaseAddress(pb))
        fill(0, base.assumingMemoryBound(to: UInt8.self), CVPixelBufferGetBytesPerRow(pb))
    }
    return pb
}

final class FrameTests: XCTestCase {
    func testFramesAreReadUprightWhateverTheSensorOrientation() {
        // Sensor:  0 1 2 3
        //          4 5 6 7
        XCTAssertEqual(yuv(0).upright, CGSize(width: 4, height: 2))
        XCTAssertEqual(whole(yuv(0)), [0, 1, 2, 3, 4, 5, 6, 7])
        // A quarter turn clockwise: the left column becomes the top row.
        XCTAssertEqual(yuv(1).upright, CGSize(width: 2, height: 4))
        XCTAssertEqual(whole(yuv(1)), [4, 0, 5, 1, 6, 2, 7, 3])
        XCTAssertEqual(whole(yuv(2)), [7, 6, 5, 4, 3, 2, 1, 0])
        XCTAssertEqual(whole(yuv(3)), [3, 7, 2, 6, 1, 5, 0, 4])
    }

    func testARegionIsTakenInUprightCoordinatesAndSampledDown() throws {
        XCTAssertEqual(uprightGray(yuv(1), CGRect(x: 1, y: 1, width: 1, height: 2))?.gray, [1, 2])
        let g = try XCTUnwrap(uprightGray(yuv(0), CGRect(x: 0, y: 0, width: 4, height: 2), targetWidth: 2))
        XCTAssertEqual([g.width, g.height], [2, 1])
        XCTAssertEqual(g.gray, [0, 2])
        // A region past the frame is clamped to it.
        XCTAssertEqual(uprightGray(yuv(0), CGRect(x: 2, y: 1, width: 9, height: 9))?.gray, [6, 7])
        // One that misses it entirely reads nothing.
        XCTAssertNil(uprightGray(yuv(0), CGRect(x: 10, y: 10, width: 2, height: 2)))
    }

    func testBGRAFramesGiveTheSameLumaAsThePlatformFormula() throws {
        let b: [UInt8] = [
            0, 0, 255, 255, //   red
            0, 255, 0, 255, //   green
            255, 0, 0, 255, //   blue
            255, 255, 255, 255, // white
        ]
        let f = CameraFrame(width: 4, height: 1, layout: .bgra8888, planes: [FramePlane(b, 16)])
        XCTAssertEqual(whole(f), [76, 149, 28, 255])
        let rgba = try XCTUnwrap(uprightRgba(f))
        XCTAssertEqual(Array(rgba.rgba[0..<4]), [255, 0, 0, 255])
        XCTAssertEqual(Array(rgba.rgba[8..<12]), [0, 0, 255, 255])
    }

    func testYUVTurnsIntoRGBWithInterleavedChromaReadByItsStride() throws {
        // Grey: no chroma.
        let grey = try XCTUnwrap(uprightRgba(yuv(0)))
        XCTAssertEqual(Array(grey.rgba[0..<4]), [0, 0, 0, 255])
        XCTAssertEqual(Array(grey.rgba[28..<32]), [7, 7, 7, 255])
        // Pure red in full-range BT.601 is about Y 76, U 85, V 255. Chroma
        // stored interleaved (pixel stride 2).
        let f = CameraFrame(
            width: 2,
            height: 2,
            layout: .yuv420,
            planes: [
                FramePlane([UInt8](repeating: 76, count: 4), 2),
                FramePlane([85, 255], 2, 2),
                FramePlane([255, 85], 2, 2),
            ]
        )
        let px = try XCTUnwrap(uprightRgba(f)).rgba
        XCTAssertGreaterThan(px[0], 250)
        XCTAssertLessThan(px[1], 5)
        XCTAssertLessThan(px[2], 5)
    }

    func testALivenessFrameIsAtMost320PxOnItsLongEdge() throws {
        let big = CameraFrame(
            width: 1280,
            height: 720,
            layout: .yuv420,
            planes: [
                FramePlane([UInt8](repeating: 0, count: 1280 * 720), 1280),
                FramePlane([UInt8](repeating: 0, count: 640 * 360), 640),
                FramePlane([UInt8](repeating: 0, count: 640 * 360), 640),
            ],
            quarterTurns: 1
        )
        let r = try XCTUnwrap(uprightRgba(big))
        XCTAssertEqual([r.width, r.height], [180, 320])
        XCTAssertEqual(r.rgba.count, 180 * 320 * 4)
    }

    func testIOSYUVBuffersAreCopiedThroughTheirRowStrideTurnsAndMirroringKept() throws {
        // The same 0..7 luma, grey chroma: CoreVideo picks its own row stride.
        let pb = try pixelBuffer(kCVPixelFormatType_420YpCbCr8BiPlanarFullRange, 4, 2) { plane, base, rowStride in
            if plane == 0 {
                for y in 0..<2 {
                    for x in 0..<4 {
                        base[y * rowStride + x] = UInt8(y * 4 + x)
                    }
                }
            } else {
                for i in 0..<rowStride {
                    base[i] = 128
                }
            }
        }
        let f = try XCTUnwrap(CameraFrame(pixelBuffer: pb))
        XCTAssertEqual([f.width, f.height], [4, 2])
        XCTAssertEqual(f.layout, .yuv420)
        XCTAssertEqual(f.planes[0].rowStride, CVPixelBufferGetBytesPerRowOfPlane(pb, 0))
        XCTAssertEqual([f.quarterTurns, f.mirrored ? 1 : 0], [0, 0])
        XCTAssertEqual(whole(f), [0, 1, 2, 3, 4, 5, 6, 7])
        let rgba = try XCTUnwrap(uprightRgba(f))
        XCTAssertEqual(Array(rgba.rgba[28..<32]), [7, 7, 7, 255])
        let turned = try XCTUnwrap(CameraFrame(pixelBuffer: pb, quarterTurns: 1, mirrored: true))
        XCTAssertEqual(whole(turned), [4, 0, 5, 1, 6, 2, 7, 3])
        XCTAssertTrue(turned.mirrored)

        // Red: Cb and Cr interleaved in one plane.
        let red = try pixelBuffer(kCVPixelFormatType_420YpCbCr8BiPlanarFullRange, 2, 2) { plane, base, rowStride in
            if plane == 0 {
                for y in 0..<2 {
                    base[y * rowStride] = 76
                    base[y * rowStride + 1] = 76
                }
            } else {
                base[0] = 85
                base[1] = 255
            }
        }
        let px = try XCTUnwrap(uprightRgba(try XCTUnwrap(CameraFrame(pixelBuffer: red)))).rgba
        XCTAssertGreaterThan(px[0], 250)
        XCTAssertLessThan(px[1], 5)
        XCTAssertLessThan(px[2], 5)
    }

    func testIOSBGRABuffersGiveTheSameLumaAsThePlatformFormula() throws {
        let colours: [[UInt8]] = [[0, 0, 255, 255], [0, 255, 0, 255], [255, 0, 0, 255], [255, 255, 255, 255]]
        let pb = try pixelBuffer(kCVPixelFormatType_32BGRA, 4, 1) { _, base, _ in
            for (i, c) in colours.enumerated() {
                for k in 0..<4 {
                    base[i * 4 + k] = c[k]
                }
            }
        }
        let f = try XCTUnwrap(CameraFrame(pixelBuffer: pb))
        XCTAssertEqual(f.layout, .bgra8888)
        XCTAssertEqual(whole(f), [76, 149, 28, 255])
        let rgba = try XCTUnwrap(uprightRgba(f))
        XCTAssertEqual(Array(rgba.rgba[0..<4]), [255, 0, 0, 255])
    }

    func testAFormatTheFlowDoesNotReadGivesNull() throws {
        let argb = try pixelBuffer(kCVPixelFormatType_32ARGB, 4, 2) { _, _, _ in }
        XCTAssertNil(CameraFrame(pixelBuffer: argb))
        // Video range: its luma does not span 0 to 255.
        let videoRange = try pixelBuffer(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, 4, 2) { _, _, _ in }
        XCTAssertNil(CameraFrame(pixelBuffer: videoRange))
    }
}
