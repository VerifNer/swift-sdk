// Kept in step with the React Native SDK's src/__tests__/guides.test.ts and
// the Flutter SDK's test/guides_test.dart.
import CoreGraphics
import XCTest
@testable import VerifNer

final class GuidesTests: XCTestCase {
    func testTheGuideIsCentredAndSpansItsShareOfTheStageWidth() {
        let g = guideRect(CGSize(width: 300, height: 400), Guides.cni)
        XCTAssertEqual(g.width, 270)
        XCTAssertEqual(g.height, 270 / (85.6 / 54), accuracy: 1e-9)
        XCTAssertEqual(g.minX, 15)
        XCTAssertEqual(g.midY, 200, accuracy: 1e-9)
    }

    func testAGuideTooTallForTheStageShrinksToFitItsHeight() {
        let g = guideRect(CGSize(width: 400, height: 200), Guides.cniOld)
        XCTAssertLessThanOrEqual(g.height, 180 + 1e-9)
        XCTAssertEqual(g.width / g.height, Guides.cniOld.ratio, accuracy: 1e-9)
    }

    func testAPhotoWithTheStageAspectMapsByPlainScaling() {
        // 3:4 stage, 3:4 photo four times larger: no hidden band.
        let stage = CGSize(width: 300, height: 400)
        let r = cropRegion(stage, CGSize(width: 1200, height: 1600), Guides.cni, 0)
        let g = guideRect(stage, Guides.cni)
        XCTAssertEqual(r.minX, (g.minX * 4).rounded(.down))
        XCTAssertEqual(r.minY, (g.minY * 4).rounded(.down))
        XCTAssertLessThanOrEqual(abs(r.width - g.width * 4), 1)
        XCTAssertLessThanOrEqual(abs(r.height - g.height * 4), 1)
    }

    func testATallerPhotoIsCroppedByTheCoverFitTheHiddenTopBandIsSkipped() {
        // Stage 300×300, photo 1000×2000: scale 0.3, 500 px hidden above and
        // below.
        let stage = CGSize(width: 300, height: 300)
        let r = cropRegion(stage, CGSize(width: 1000, height: 2000), Guides.cni, 0)
        let g = guideRect(stage, Guides.cni)
        XCTAssertEqual(r.minX, (g.minX / 0.3).rounded(.down))
        XCTAssertEqual(r.minY, (500 + g.minY / 0.3).rounded(.down))
    }

    func testTheMarginGrowsTheCropAndNeverLeavesTheImage() {
        let stage = CGSize(width: 300, height: 400)
        let img = CGSize(width: 1200, height: 1600)
        // The paper card's guide is narrow enough for the full margin on every
        // side.
        let tight = cropRegion(stage, img, Guides.cniOld, 0)
        let loose = cropRegion(stage, img, Guides.cniOld)
        XCTAssertLessThanOrEqual(abs(loose.width - tight.width * (1 + 2 * cropMargin)), 2)
        XCTAssertLessThanOrEqual(abs(loose.height - tight.height * (1 + 2 * cropMargin)), 2)
        // The CNI spans 90 % of the width: the side margin stops at the image
        // edge.
        let card = cropRegion(stage, img, Guides.cni)
        XCTAssertEqual(card.minX, 0)
        XCTAssertEqual(card.width, 1200)
        let huge = cropRegion(stage, img, Guides.cni, 1)
        XCTAssertEqual(huge.minX, 0)
        XCTAssertEqual(huge.width, 1200)
        XCTAssertGreaterThanOrEqual(huge.minY, 0)
        XCTAssertLessThanOrEqual(huge.maxY, 1600)
    }

    func testTheVisibleRegionIsWhatTheCoverFitShows() {
        XCTAssertEqual(
            visibleRegion(CGSize(width: 300, height: 300), CGSize(width: 1000, height: 2000)),
            CGRect(x: 0, y: 500, width: 1000, height: 1000)
        )
    }

    func testTheFaceFrameIsWhatThePersonSeesOfACoverFittedImage() {
        // A 4:3 portrait photo on a taller stage: the sides are hidden.
        XCTAssertEqual(
            visibleRegion(CGSize(width: 300, height: 500), CGSize(width: 960, height: 1280)),
            CGRect(x: 96, y: 0, width: 768, height: 1280)
        )
        // A stage of the same shape: everything shows.
        XCTAssertEqual(
            visibleRegion(CGSize(width: 300, height: 400), CGSize(width: 960, height: 1280)),
            CGRect(x: 0, y: 0, width: 960, height: 1280)
        )
    }

    func testFitWithinScalesTheLongEdgeDownNeverUp() {
        XCTAssertEqual(fitWithin(CGSize(width: 4000, height: 3000), 1600), CGSize(width: 1600, height: 1200))
        XCTAssertEqual(fitWithin(CGSize(width: 800, height: 600), 1600), CGSize(width: 800, height: 600))
    }
}
