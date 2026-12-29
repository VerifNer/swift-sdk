// Kept in step with the React Native SDK's src/__tests__/quality.test.ts and
// the Flutter SDK's test/quality_test.dart: the gates must agree.
import XCTest
@testable import VerifNer

private let w = 64
private let h = 48

private func gray(_ fn: (Int, Int) -> Double) -> [UInt8] {
    var g = [UInt8](repeating: 0, count: w * h)
    for y in 0..<h {
        for x in 0..<w {
            g[y * w + x] = UInt8(min(255, max(0, fn(x, y).rounded())))
        }
    }
    return g
}

private func q(_ problem: FrameProblem?) -> FrameQuality {
    FrameQuality(sharpness: 50, glare: 0, brightness: 120, problem: problem)
}

final class QualityTests: XCTestCase {
    func testAFlatFrameHasNoSharpnessACheckerboardHasALotASoftGradientIsInBetween() {
        XCTAssertEqual(sharpness(gray { _, _ in 128 }, width: w, height: h), 0)
        XCTAssertGreaterThan(sharpness(gray { x, y in (x + y) % 2 == 1 ? 255 : 0 }, width: w, height: h), 10000)
        let gradient = sharpness(gray { x, _ in Double(x) / Double(w) * 255 }, width: w, height: h)
        XCTAssertGreaterThanOrEqual(gradient, 0)
        XCTAssertLessThanOrEqual(gradient, 50)
    }

    func testGlareIsTheFractionOfBlownOutPixels() {
        XCTAssertEqual(glare(gray { x, _ in Double(x) < Double(w) / 4 ? 255 : 100 }), 0.25, accuracy: 0.001)
        XCTAssertEqual(glare(gray { _, _ in 200 }), 0)
    }

    func testAssessNamesTheWorstProblemDarkFirst() {
        XCTAssertEqual(assess(gray { _, _ in 10 }, width: w, height: h).problem, .dark)
        XCTAssertEqual(assess(gray { x, _ in Double(x) < Double(w) / 2 ? 255 : 128 }, width: w, height: h).problem, .glare)
        XCTAssertEqual(assess(gray { _, _ in 128 }, width: w, height: h).problem, .blur)
        let sharp = assess(gray { x, y in (x + y) % 2 == 1 ? 200 : 60 }, width: w, height: h)
        XCTAssertNil(sharp.problem)
        XCTAssertGreaterThan(sharp.brightness, 100)
    }

    func testToGrayWeightsRGBLikeLuma() {
        let g = toGray([255, 0, 0, 255, 0, 255, 0, 255, 0, 0, 255, 255, 255, 255, 255, 255], width: 4, height: 1)
        XCTAssertEqual(g, [76, 149, 28, 255])
        XCTAssertEqual(brightness(g), 127)
    }

    func testStabilityNeedsConsecutiveCleanFrames() {
        let s = Stability(3)
        XCTAssertFalse(s.push(q(nil)))
        XCTAssertFalse(s.push(q(nil)))
        XCTAssertFalse(s.push(q(.blur)))
        XCTAssertFalse(s.push(q(nil)))
        XCTAssertFalse(s.push(q(nil)))
        XCTAssertTrue(s.push(q(nil)))
        XCTAssertEqual(s.count, 3)
        s.reset()
        XCTAssertEqual(s.count, 0)
    }
}
