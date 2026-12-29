// Kept in step with the Flutter SDK's test/luma_test.dart.
import CoreGraphics
import XCTest
@testable import VerifNer

final class LumaTests: XCTestCase {
    func testAYPlaneIsReadThroughItsRowStrideInTheRegionAsked() {
        // 4×3 image stored with 6-byte rows: the last two bytes of each row are
        // padding that must never be read.
        let plane: [UInt8] = [
            1, 2, 3, 4, 99, 99,
            5, 6, 7, 8, 99, 99,
            9, 10, 11, 12, 99, 99,
        ]
        let g = lumaFromPlane(plane, rowStride: 6, region: CGRect(x: 1, y: 1, width: 3, height: 2))
        XCTAssertEqual([g.width, g.height], [3, 2])
        XCTAssertEqual(g.gray, [6, 7, 8, 10, 11, 12])
    }

    func testALargeRegionIsSampledDownToTheTargetWidthNeverUp() {
        // Byte i is (i % 2000) / 8: every row is the same.
        let row = (0..<2000).map { UInt8($0 / 8) }
        var plane: [UInt8] = []
        plane.reserveCapacity(2000 * 1000)
        for _ in 0..<1000 {
            plane += row
        }
        let g = lumaFromPlane(
            plane, rowStride: 2000, region: CGRect(x: 0, y: 0, width: 2000, height: 1000), targetWidth: 200
        )
        XCTAssertEqual([g.width, g.height], [200, 100])
        XCTAssertEqual(g.gray.first, 0)
        XCTAssertEqual(g.gray[199], UInt8(1990 / 8))
        let small = lumaFromPlane(
            plane, rowStride: 2000, region: CGRect(x: 0, y: 0, width: 100, height: 50), targetWidth: 200
        )
        XCTAssertEqual([small.width, small.height], [100, 50])
    }

    func testColourFramesWeighRGBLikeLumaInBGRAOrRGBAOrder() {
        let red: [UInt8] = [255, 0, 0, 255]
        let blue: [UInt8] = [0, 0, 255, 255]
        let one = CGRect(x: 0, y: 0, width: 1, height: 1)
        XCTAssertEqual(lumaFromColor(red, rowStride: 4, region: one, bgra: false).gray, [76])
        // The same bytes read as BGRA are blue.
        XCTAssertEqual(lumaFromColor(red, rowStride: 4, region: one, bgra: true).gray, [28])
        XCTAssertEqual(lumaFromColor(blue, rowStride: 4, region: one, bgra: true).gray, [76])
    }
}
