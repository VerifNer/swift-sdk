// The ImageIO work of Sources/VerifNer/Native/ImageOps.swift, on pictures
// drawn here. The other SDKs test this through their fakes only.
import CoreGraphics
import Foundation
import XCTest
@testable import VerifNer

/// Left half red, right half blue, as stored.
private func halves(_ x: Int, _ width: Int) -> (UInt8, UInt8, UInt8) {
    x < width / 2 ? (255, 0, 0) : (0, 0, 255)
}

private func isRed(_ p: [UInt8]) -> Bool { p[0] > 200 && p[2] < 60 }
private func isBlue(_ p: [UInt8]) -> Bool { p[2] > 200 && p[0] < 60 }

final class ImageOpsTests: XCTestCase {
    func testTheSizeIsAsDisplayedWidthAndHeightSwapForOrientations5To8() throws {
        let dir = try scratchFolder(self)
        let plain = dir.appendingPathComponent("plain.jpg")
        let turned = dir.appendingPathComponent("turned.jpg")
        try writeJpeg(plain, width: 40, height: 30) { _, _ in (128, 128, 128) }
        try writeJpeg(turned, width: 40, height: 30, orientation: 6) { _, _ in (128, 128, 128) }
        XCTAssertEqual(try NativeImage.size(plain), CGSize(width: 40, height: 30))
        XCTAssertEqual(try NativeImage.size(turned), CGSize(width: 30, height: 40))
    }

    func testACropIsCutFromThePhotoAsDisplayedAndScaledToTheSizeAsked() throws {
        let dir = try scratchFolder(self)
        let src = dir.appendingPathComponent("shot.jpg")
        // Stored 400 × 300, shown a quarter turn clockwise (EXIF 6): the
        // stored left half, red, is the top half as displayed.
        try writeJpeg(src, width: 400, height: 300, orientation: 6) { x, _ in halves(x, 400) }
        let out = dir.appendingPathComponent("out", isDirectory: true)

        let top = try NativeImage.crop(
            src, region: CGRect(x: 0, y: 0, width: 300, height: 200), outWidth: 150, outHeight: 100, quality: 0.9,
            into: out
        )
        XCTAssertEqual([top.width, top.height], [150, 100])
        XCTAssertEqual(top.url.deletingLastPathComponent().standardizedFileURL, out.standardizedFileURL)
        XCTAssertEqual(top.url.pathExtension, "jpg")
        let data = try Data(contentsOf: top.url)
        XCTAssertEqual(top.bytes, data.count)
        let img = try decodeRgba(data)
        XCTAssertEqual([img.width, img.height], [150, 100])
        XCTAssertTrue(isRed(rgb(img, 75, 50)))
        XCTAssertTrue(isRed(rgb(img, 5, 5)))

        let bottom = try NativeImage.crop(
            src, region: CGRect(x: 0, y: 200, width: 300, height: 200), outWidth: 60, outHeight: 40, quality: 0.9,
            into: out
        )
        let b = try decodeRgba(try Data(contentsOf: bottom.url))
        XCTAssertEqual([b.width, b.height], [60, 40])
        XCTAssertTrue(isBlue(rgb(b, 30, 20)))
        XCTAssertNotEqual(top.url, bottom.url)
    }

    func testALowerQualityWeighsLess() throws {
        let dir = try scratchFolder(self)
        let src = dir.appendingPathComponent("noise.jpg")
        var noise = Noise(seed: 7)
        try writeJpeg(src, width: 400, height: 300, quality: 1) { _, _ in (noise.next(), noise.next(), noise.next()) }
        let whole = CGRect(x: 0, y: 0, width: 400, height: 300)
        let high = try NativeImage.crop(src, region: whole, outWidth: 400, outHeight: 300, quality: 0.85, into: dir)
        let low = try NativeImage.crop(src, region: whole, outWidth: 400, outHeight: 300, quality: 0.6, into: dir)
        XCTAssertLessThan(low.bytes, high.bytes)
    }

    func testWhatCannotBeReadOrCutFailsWithoutSayingWhichFile() throws {
        let dir = try scratchFolder(self)
        let src = dir.appendingPathComponent("shot.jpg")
        try writeJpeg(src, width: 40, height: 30) { _, _ in (0, 0, 0) }
        let missing = dir.appendingPathComponent("missing.jpg")
        XCTAssertThrowsError(try NativeImage.size(missing)) { e in
            XCTAssertEqual(e as? ImageWorkError, ImageWorkError("cannot read the photo"))
            XCTAssertFalse(String(describing: e).contains("missing"))
        }
        XCTAssertThrowsError(try NativeImage.size(try XCTUnwrap(URL(string: "https://example.com/a.jpg"))))
        let notAnImage = dir.appendingPathComponent("text.jpg")
        try Data("not a photo".utf8).write(to: notAnImage)
        XCTAssertThrowsError(try NativeImage.size(notAnImage))
        XCTAssertThrowsError(
            try NativeImage.crop(
                src, region: CGRect(x: 100, y: 100, width: 10, height: 10), outWidth: 10, outHeight: 10, quality: 0.8,
                into: dir
            )
        ) { e in
            XCTAssertEqual(e as? ImageWorkError, ImageWorkError("empty region"))
        }
    }

    func testAnRgbaBufferIsEncodedAsAJpegInMemory() throws {
        var rgba: [UInt8] = []
        for _ in 0..<(16 * 8) {
            rgba += [255, 0, 0, 255]
        }
        let data = try NativeImage.encodeJpeg(rgba, width: 16, height: 8, quality: 0.7)
        XCTAssertEqual(Array(data.prefix(2)), [0xFF, 0xD8])
        let img = try decodeRgba(data)
        XCTAssertEqual([img.width, img.height], [16, 8])
        XCTAssertTrue(isRed(rgb(img, 8, 4)))
        XCTAssertThrowsError(try NativeImage.encodeJpeg([0, 0, 0], width: 16, height: 8, quality: 0.7))
        XCTAssertThrowsError(try NativeImage.encodeJpeg([], width: 0, height: 0, quality: 0.7))
    }

    func testClearEmptiesTheFolderOfAnEarlierRunAndDiscardNeverFails() async throws {
        let dir = try scratchFolder(self)
        let ops = NativeImageOps(directory: dir)
        for name in ["crop-a.jpg", "photo-b.jpg"] {
            try Data([1]).write(to: dir.appendingPathComponent(name))
        }
        await ops.clear()
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path), [])
        // Clearing a folder that is not there is nothing either.
        await NativeImageOps(directory: dir.appendingPathComponent("none")).clear()
        await ops.discard(dir.appendingPathComponent("never-written.jpg"))
    }

    func testTheNativeOpsRunTheSameWorkOffTheCaller() async throws {
        let dir = try scratchFolder(self)
        let src = dir.appendingPathComponent("shot.jpg")
        try writeJpeg(src, width: 400, height: 300, orientation: 6) { x, _ in halves(x, 400) }
        let ops = NativeImageOps(directory: dir.appendingPathComponent("out"))
        let shown = try await ops.size(src)
        XCTAssertEqual(shown, CGSize(width: 300, height: 400))
        let c = try await ops.crop(
            src, region: CGRect(x: 0, y: 0, width: 300, height: 200), output: CGSize(width: 30, height: 20),
            quality: 0.8
        )
        XCTAssertEqual([c.width, c.height], [30, 20])
        XCTAssertTrue(FileManager.default.fileExists(atPath: c.url.path))
        await ops.discard(c.url)
        XCTAssertFalse(FileManager.default.fileExists(atPath: c.url.path))
        let jpeg = try await ops.encodeJpeg([UInt8](repeating: 200, count: 4 * 4 * 4), width: 4, height: 4, quality: 0.7)
        XCTAssertFalse(jpeg.isEmpty)
    }
}
