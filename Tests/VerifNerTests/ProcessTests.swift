// Kept in step with the React Native SDK's src/__tests__/process.test.ts and
// the Flutter SDK's test/process_test.dart.
import CoreGraphics
import Foundation
import XCTest
@testable import VerifNer

/// Native image work stood in for: each crop weighs what `weights` says, in
/// turn, and files are tracked so leaks show.
private actor FakeOps: ImageOps {
    struct Crop {
        let region: CGRect
        let output: CGSize
        let quality: Double
    }

    let shown: CGSize
    let weights: [Int]
    var crops: [Crop] = []
    var live: Set<URL> = []
    var discarded: [URL] = []
    var failOn: Int?
    var n = 0
    var encoded: [[Double]] = []

    init(shown: CGSize = CGSize(width: 4000, height: 3000), weights: [Int] = [100 * 1024], failOn: Int? = nil) {
        self.shown = shown
        self.weights = weights
        self.failOn = failOn
    }

    func crop(_ url: URL, region: CGRect, output: CGSize, quality: Double) async throws -> Cropped {
        if failOn == crops.count { throw ImageWorkError("crop failed") }
        crops.append(Crop(region: region, output: output, quality: quality))
        let p = URL(fileURLWithPath: "/cache/crop\(n).jpg")
        n += 1
        live.insert(p)
        let i = crops.count - 1
        return Cropped(
            url: p,
            width: Int(Double(output.width).rounded()),
            height: Int(Double(output.height).rounded()),
            bytes: weights[min(i, weights.count - 1)]
        )
    }

    func size(_ url: URL) async throws -> CGSize {
        if url.lastPathComponent == "unreadable" { throw ImageWorkError("not an image") }
        return shown
    }

    func encodeJpeg(_ rgba: [UInt8], width: Int, height: Int, quality: Double) async throws -> Data {
        XCTAssertEqual(rgba.count, width * height * 4)
        encoded.append([Double(width), Double(height), quality])
        return Data([1, 2, 3])
    }

    func discard(_ url: URL) async {
        live.remove(url)
        discarded.append(url)
    }
}

private let shot = ImageFile(url: URL(fileURLWithPath: "/camera/shot.jpg"))

final class ProcessTests: XCTestCase {
    func testALightEnoughCropIsSentAtTheFirstQuality() async throws {
        let ops = FakeOps()
        let out = try await prepareUpload(shot, ops)
        let crops = await ops.crops
        XCTAssertEqual(crops.count, 1)
        XCTAssertEqual(crops.first?.quality, 0.85)
        XCTAssertEqual(crops.first?.region, CGRect(x: 0, y: 0, width: 4000, height: 3000))
        XCTAssertEqual(crops.first?.output, CGSize(width: 1600, height: 1200))
        XCTAssertEqual([out.width, out.height], [1600, 1200])
        let discarded = await ops.discarded
        XCTAssertEqual(discarded, [], "a gallery photo is never deleted")
    }

    func testHeavyTriesStepDownTheQualityAndEachIsDeleted() async throws {
        let ops = FakeOps(weights: [900 * 1024, 500 * 1024, 200 * 1024])
        let out = try await prepareUpload(shot, ops, ownSource: true)
        let qualities = await ops.crops.map(\.quality)
        XCTAssertEqual(qualities, [0.85, 0.75, 0.65])
        let live = await ops.live
        XCTAssertEqual(live, [out.url], "only the upload is left")
        let discarded = await ops.discarded
        XCTAssertTrue(discarded.contains(shot.url), "the camera shot goes")
    }

    func testTheFloorIsSentEvenWhenStillHeavy() async throws {
        let ops = FakeOps(weights: [900 * 1024])
        let out = try await prepareUpload(shot, ops)
        let crops = await ops.crops
        XCTAssertEqual(crops.last?.quality, 0.6)
        XCTAssertEqual(crops.count, 4)
        let live = await ops.live
        XCTAssertEqual(live, [out.url])
    }

    func testADocumentIsCutToItsGuideWithTheMargin() async throws {
        let ops = FakeOps(shown: CGSize(width: 3000, height: 4000))
        let stage = CGSize(width: 300, height: 600)
        _ = try await prepareUpload(shot, ops, crop: CropGuide(stage: stage, guide: Guides.cni))
        let expected = cropRegion(stage, CGSize(width: 3000, height: 4000), Guides.cni)
        let crops = await ops.crops
        XCTAssertEqual(crops.count, 1)
        XCTAssertEqual(crops.first?.region, expected)
        XCTAssertEqual(crops.first?.output, fitWithin(expected.size, maxEdge))
    }

    func testAFailedTryLeavesNoFileBehindTheCameraShotIncluded() async throws {
        let ops = FakeOps(weights: [900 * 1024], failOn: 1)
        do {
            _ = try await prepareUpload(shot, ops, ownSource: true)
            XCTFail("the failure is passed on")
        } catch {
            XCTAssertEqual(error as? ImageWorkError, ImageWorkError("crop failed"))
        }
        let live = await ops.live
        XCTAssertEqual(live, [])
        let discarded = await ops.discarded
        XCTAssertTrue(discarded.contains(shot.url))
    }

    func testThePhotoCheckCopyIsTheWholePhotoAt1024PxAnd06() async throws {
        let ops = FakeOps()
        let c = await precheckCopy(shot, ops)
        let crops = await ops.crops
        XCTAssertEqual(crops.count, 1)
        XCTAssertEqual(crops.first?.region, CGRect(x: 0, y: 0, width: 4000, height: 3000))
        XCTAssertEqual(crops.first?.output, CGSize(width: 1024, height: 768))
        XCTAssertEqual(crops.first?.quality, 0.6)
        XCTAssertEqual(c?.width, 1024)
        let unreadable = await precheckCopy(ImageFile(url: URL(fileURLWithPath: "/camera/unreadable")), ops)
        XCTAssertNil(unreadable)
    }

    func testALivenessFrameIsEncodedUprightAt320Px() async throws {
        let f = CameraFrame(
            width: 640,
            height: 480,
            layout: .yuv420,
            planes: [
                FramePlane([UInt8](repeating: 0, count: 640 * 480), 640),
                FramePlane([UInt8](repeating: 0, count: 320 * 240), 320),
                FramePlane([UInt8](repeating: 0, count: 320 * 240), 320),
            ],
            quarterTurns: 1
        )
        let ops = FakeOps()
        let b64 = await livenessFrame(f, ops)
        XCTAssertEqual(b64, "AQID", "base64 of the JPEG")
        let encoded = await ops.encoded
        XCTAssertEqual(encoded, [[240, 320, 0.7]])
        let live = await ops.live
        XCTAssertEqual(live, [], "nothing written to disk")
    }

    func testAFrameThatCannotBeReadIsUnknownNeverBad() async {
        let broken = CameraFrame(
            width: 640,
            height: 480,
            layout: .yuv420,
            planes: [FramePlane([0, 0, 0, 0], 640)]
        )
        XCTAssertNil(probeQuality(broken, stage: CGSize(width: 300, height: 600), guide: Guides.cni))
        // Nor a liveness frame, nor a crash.
        let none = await livenessFrame(broken, FakeOps())
        XCTAssertNil(none)
        let noPlanes = CameraFrame(width: 640, height: 480, layout: .bgra8888, planes: [])
        XCTAssertNil(probeQuality(noPlanes, stage: CGSize(width: 300, height: 600), guide: Guides.cni))
    }

    func testAFlatFrameIsScoredAndTheDarkOneSaysSo() throws {
        let dark = CameraFrame(
            width: 640,
            height: 480,
            layout: .yuv420,
            planes: [FramePlane([UInt8](repeating: 10, count: 640 * 480), 640)],
            quarterTurns: 1
        )
        let q = try XCTUnwrap(probeQuality(dark, stage: CGSize(width: 300, height: 600), guide: Guides.cni))
        XCTAssertEqual(q.brightness, 10, accuracy: 0.01)
        XCTAssertEqual(q.problem, .dark)
    }

    // On real ImageIO, with a picture drawn here.
    func testARealPhotoIsCutScaledAndReEncodedLeavingOnlyTheUpload() async throws {
        let dir = try scratchFolder(self)
        let src = dir.appendingPathComponent("shot.jpg")
        // Noise, so the first tries are too heavy; stored landscape, shown
        // upright (EXIF 6), as an iPhone writes a portrait photo.
        var noise = Noise(seed: 1)
        try writeJpeg(src, width: 2400, height: 1800, orientation: 6, quality: 1) { _, _ in
            (noise.next(), noise.next(), noise.next())
        }
        let out = dir.appendingPathComponent("out", isDirectory: true)
        let ops = NativeImageOps(directory: out)
        let stage = CGSize(width: 300, height: 400)
        let upload = try await prepareUpload(
            ImageFile(url: src),
            ops,
            crop: CropGuide(stage: stage, guide: Guides.passport),
            ownSource: true
        )
        let region = cropRegion(stage, CGSize(width: 1800, height: 2400), Guides.passport)
        let size = fitWithin(region.size, maxEdge)
        XCTAssertEqual(upload.width, Int(size.width))
        XCTAssertEqual(upload.height, Int(size.height))
        XCTAssertFalse(upload.mirrored)
        XCTAssertEqual(try NativeImage.size(upload.url), size)
        XCTAssertFalse(FileManager.default.fileExists(atPath: src.path), "the camera shot goes")
        let left = try FileManager.default.contentsOfDirectory(atPath: out.path)
        XCTAssertEqual(left, [upload.url.lastPathComponent], "only the upload is left")

        let maybeCopy = await precheckCopy(upload, ops)
        let copy = try XCTUnwrap(maybeCopy)
        XCTAssertEqual(max(copy.width ?? 0, copy.height ?? 0), Int(min(precheckEdge, max(size.width, size.height))))
    }
}
