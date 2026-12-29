// Kept in step with the React Native SDK's src/__tests__/face.test.ts and the
// Flutter SDK's test/face_test.dart.
import XCTest
@testable import VerifNer

private let w = 180.0
private let h = 240.0
// The selfie guide's oval (Guides.selfie in the other SDKs).
private let ovalSpan = 0.7
private let ovalRatio = 0.78

private func face(_ r: Double, _ c: Double, _ s: Double, _ q: Double = faceScore + 10) -> Detection {
    Detection(row: r, col: c, size: s, score: q)
}

private func problem(_ f: [Detection]) -> FaceProblem? {
    faceProblem(f, width: w, height: h, span: ovalSpan, ratio: ovalRatio)
}

/// Writes `value` as a little-endian Float32 at `offset`.
private func setFloat32(_ data: inout Data, _ offset: Int, _ value: Float) {
    let bits = value.bitPattern
    for i in 0..<4 {
        data[data.startIndex + offset + i] = UInt8(truncatingIfNeeded: bits >> (8 * UInt32(i)))
    }
}

private func int32(_ data: Data, _ offset: Int) -> Int {
    let b = [UInt8](data[(data.startIndex + offset)..<(data.startIndex + offset + 4)])
    return Int(Int32(bitPattern: UInt32(b[0]) | UInt32(b[1]) << 8 | UInt32(b[2]) << 16 | UInt32(b[3]) << 24))
}

final class FaceTests: XCTestCase {
    func testOneWellPlacedFaceIsFineTheRestSaysWhatToFix() {
        let ovalW = w * ovalSpan
        XCTAssertNil(problem([face(h / 2, w / 2, ovalW * 0.7)]))
        XCTAssertEqual(problem([]), .noFace)
        XCTAssertEqual(problem([face(h / 2, w / 2, ovalW * 0.7, faceScore - 1)]), .noFace, "weak hits do not count")
        XCTAssertEqual(problem([face(h / 2, w / 2, ovalW * 0.7), face(40, 40, 50)]), .manyFaces)
        XCTAssertEqual(problem([face(h / 2, w / 2, ovalW * 0.3)]), .faceFar)
        XCTAssertEqual(problem([face(h / 2, w / 2, ovalW * 1.2)]), .faceClose)
        XCTAssertEqual(problem([face(h / 2, w / 2 + ovalW * 0.3, ovalW * 0.7)]), .faceOffCenter)
        XCTAssertEqual(problem([face(h / 2 - ovalW, w / 2, ovalW * 0.7)]), .faceOffCenter)
    }

    func testClusteringMergesOverlappingHitsAndSumsTheirScoresMemorySpansFrames() {
        let merged = cluster([
            face(100, 100, 50, 10),
            face(102, 101, 52, 12),
            face(30, 30, 20, 5),
        ])
        XCTAssertEqual(merged.count, 2)
        XCTAssertEqual(merged.first?.score, 22)
        var m = DetectionMemory(3)
        m.push([face(1, 1, 1, 1)])
        m.push([])
        XCTAssertEqual(m.push([face(2, 2, 2, 2)]).count, 2)
        XCTAssertEqual(m.push([]).count, 1, "the oldest frame drops out")
    }

    func testTheCascadeInThePackageUnpacksAndRunsWithNoDownload() async throws {
        let bytes = try XCTUnwrap(builtinCascade())
        XCTAssertEqual(bytes.count, 239632)
        XCTAssertNoThrow(try unpackCascade(bytes))
        let finder = await loadFaceFinder()
        XCTAssertNotNil(finder, "the built-in detector loads")
        let again = await loadFaceFinder()
        XCTAssertTrue(finder === again, "once")
        // A flat grey frame holds no face.
        let grey = [UInt8](repeating: 128, count: 180 * 240)
        XCTAssertEqual(finder?.detect(grey, width: 180, height: 240), [])
        let off = await loadFaceFinder(model: .off)
        XCTAssertNil(off, "no detector when face checks are off")
    }

    func testADownloadThatStallsGivesUpAndTheNextSelfieTriesAgain() async throws {
        let url = try XCTUnwrap(URL(string: "https://example.test/stalled-facefinder"))
        let t = FakeTransport([
            .drive { _, _ in try await forever() },
            .drive { _, _ in try await forever() },
        ])
        let quick: TimeInterval = 0.02
        let first = await loadFaceFinder(model: .url(url), timeout: quick, transport: t)
        XCTAssertNil(first)
        XCTAssertEqual(t.sent.first?.aborted, true, "the request is aborted")
        let second = await loadFaceFinder(model: .url(url), timeout: quick, transport: t)
        XCTAssertNil(second)
        XCTAssertEqual(t.sent.count, 2, "a failure is not kept")
    }

    func testADownloadedCascadeIsCheckedAPageServedInsteadOfTheFileGivesNil() async throws {
        let url = try XCTUnwrap(URL(string: "https://example.test/not-a-cascade"))
        let t = FakeTransport([.drive { _, _ in (200, Data("<html>not found</html>".utf8)) }])
        let finder = await loadFaceFinder(model: .url(url), transport: t)
        XCTAssertNil(finder)
        XCTAssertThrowsError(try unpackCascade(Data("<html>not found</html>".utf8))) {
            XCTAssertEqual($0 as? CascadeError, .notACascade)
        }
        let whole = try XCTUnwrap(builtinCascade())
        XCTAssertThrowsError(try unpackCascade(whole.prefix(whole.count - 1))) {
            XCTAssertEqual($0 as? CascadeError, .truncated)
        }
    }

    // The slow one: every window runs through all 468 trees, about 100
    // million node tests. Some 18 s in a Debug build with coverage on a
    // simulator, under 2 s optimised.
    func testEveryWindowScoresExactlyAsInTheReactNativeSDKFractionalSizesIncluded() throws {
        // With every early-exit threshold disabled, each window runs through
        // all the trees, so the scores check the whole cascade. The reference
        // was computed by the React Native SDK's face.ts on the same synthetic
        // image (no face, no person).
        var bytes = try XCTUnwrap(builtinCascade())
        let pow2 = 1 << int32(bytes, 8)
        var p = 16
        for _ in 0..<int32(bytes, 12) {
            p += 4 * pow2 - 4 + 4 * pow2
            setFloat32(&bytes, p, -1e6)
            p += 4
        }
        let w = 96, h = 72
        var g = [UInt8](repeating: 0, count: w * h)
        for y in 0..<h {
            for x in 0..<w {
                g[y * w + x] = UInt8((x * 37 + y * 91 + ((x * y) % 13) * 17) % 256)
            }
        }
        let cascade = try unpackCascade(bytes)
        let dets = runCascade(
            g,
            rows: h,
            cols: w,
            cascade: cascade,
            ScanParams(shiftFactor: 0.1, minSize: 11, maxSize: 72, scaleFactor: 1.1)
        )
        let text = dets.map { String(format: "%.4f", $0.score) }.joined(separator: ",")
        var f: UInt32 = 0x811c9dc5
        for ch in text.utf8 {
            f = (f ^ UInt32(ch)) &* 0x01000193
        }
        XCTAssertEqual(dets.count, 37014)
        XCTAssertEqual(text.utf8.count, 444167)
        XCTAssertEqual(String(f, radix: 16), "efaa4586")
    }
}
