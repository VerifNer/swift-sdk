// Kept in step with the Flutter SDK's test/svg_test.dart.
import SwiftUI
import XCTest
@testable import VerifNer

private func assertRect(_ a: CGRect, _ b: CGRect, file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertEqual(a.minX, b.minX, accuracy: 0.01, file: file, line: line)
    XCTAssertEqual(a.minY, b.minY, accuracy: 0.01, file: file, line: line)
    XCTAssertEqual(a.maxX, b.maxX, accuracy: 0.01, file: file, line: line)
    XCTAssertEqual(a.maxY, b.maxY, accuracy: 0.01, file: file, line: line)
}

/// The outline's own bounds, without the control points of its curves.
private func bounds(_ p: Path) -> CGRect { p.cgPath.boundingBoxOfPath }

private func bounds(_ d: String) throws -> CGRect { bounds(try parsePathData(d)) }

// Niger's round flag from Circle Flags (MIT), as the CDN serves it.
private let niger = ##"<svg xmlns="http://www.w3.org/2000/svg" width="512" height="512" viewBox="0 0 512 512"><mask id="a"><circle cx="256" cy="256" r="256" fill="#fff"/></mask><g mask="url(#a)"><path fill="#eee" d="m0 144.7 255.3-36.5L512 144.7v222.6L250.5 407 0 367.3z"/><path fill="#ff9811" d="M0 0h512v144.7H0z"/><path fill="#6da544" d="M0 367.3h512V512H0z"/><circle cx="256" cy="256.1" r="89" fill="#ff9811"/></g></svg>"##

final class SvgTests: XCTestCase {
    func testPathCommandsAbsoluteAndRelativeWithImplicitRepeats() throws {
        assertRect(try bounds("M0 0H10V10H0Z"), CGRect(x: 0, y: 0, width: 10, height: 10))
        assertRect(try bounds("m2 3 4 0 0 5z"), CGRect(x: 2, y: 3, width: 4, height: 5))
        assertRect(try bounds("M1-1L.5.5l-.5-.5"), CGRect(x: 0, y: -1, width: 1, height: 1.5))
        assertRect(try bounds("M0 0h1e1v1E1"), CGRect(x: 0, y: 0, width: 10, height: 10))
    }

    func testArcsWithFlagsPackedAgainstTheirNumbers() throws {
        // A full circle of radius 10 around (10, 10), drawn as two half arcs.
        assertRect(try bounds("M0 10a10 10 0 1 0 20 0a10 10 0 1 0-20 0"), CGRect(x: 0, y: 0, width: 20, height: 20))
        assertRect(try bounds("M0 10a10 10 0 1020 0"), CGRect(x: 0, y: 10, width: 20, height: 10))
        // sweep 1 goes clockwise on screen: from left to right over the top.
        assertRect(try bounds("M0 10A10 10 0 0 1 20 10"), CGRect(x: 0, y: 0, width: 20, height: 10))
    }

    func testSmoothCurvesReflectTheLastControlPoint() throws {
        let b = try bounds("M0 0C0 10 10 10 10 0S20-10 20 0")
        XCTAssertLessThan(b.minY, -5)
        XCTAssertGreaterThan(b.maxY, 5)
    }

    func testABrokenPathIsRefusedNeverHalfDrawn() {
        for d in ["10 10", "M0", "M0 0Z 5 5", "M0 0A1 1 0 2 0 1 1", "X1"] {
            XCTAssertThrowsError(try parsePathData(d), d)
        }
    }

    func testColoursHexRgbNamesThemeVariablesAndCurrentColor() throws {
        XCTAssertEqual(parseSvgColor("#fff"), RGBA(rgb: 0xFFFFFF))
        XCTAssertEqual(parseSvgColor("#6DA544"), RGBA(rgb: 0x6DA544))
        XCTAssertEqual(try XCTUnwrap(parseSvgColor("rgba(0, 0, 0, .5)")).alpha, 0.5, accuracy: 0.01)
        XCTAssertEqual(parseSvgColor("white"), RGBA(rgb: 0xFFFFFF))
        XCTAssertNil(parseSvgColor("nope"))
        let acc = RGBA(rgb: 0x2E5BFF), text = RGBA(rgb: 0x111111)
        XCTAssertEqual(try SvgInk.parse("var(--vn-acc)").resolve(text, ["--vn-acc": acc]), acc)
        XCTAssertEqual(try SvgInk.parse("currentColor").resolve(text, [:]), text)
        XCTAssertNil(try SvgInk.parse("none").resolve(text, [:]))
        XCTAssertThrowsError(try SvgInk.parse("url(#gradient)"))
    }

    func testStylesAreInheritedFromTheRootAndGroups() throws {
        let d = try parseSvg(VnIcons.check)
        XCTAssertEqual(d.viewBox, CGRect(x: 0, y: 0, width: 24, height: 24))
        XCTAssertEqual(d.shapes.count, 1)
        let s = try XCTUnwrap(d.shapes.first)
        XCTAssertEqual(s.fill, .none)
        XCTAssertEqual(s.stroke, .currentColor)
        XCTAssertEqual(s.strokeWidth, 2)
        XCTAssertEqual(s.cap, .round)
    }

    func testTransformsMoveTheShapesAndOpacityMultipliesDown() throws {
        let d = try parseSvg(
            #"<svg viewBox="0 0 10 10"><g transform="translate(5 0)" opacity=".5">"#
                + #"<rect width="2" height="2" opacity=".5" transform="rotate(90 1 1)"/></g></svg>"#
        )
        XCTAssertEqual(d.shapes.count, 1)
        let s = try XCTUnwrap(d.shapes.first)
        assertRect(bounds(s.path), CGRect(x: 5, y: 0, width: 2, height: 2))
        XCTAssertEqual(s.fillOpacity, 0.25, accuracy: 1e-9)
    }

    func testARoundFlagReadsClippedToItsCircle() throws {
        let d = try parseSvg(niger)
        XCTAssertEqual(d.viewBox, CGRect(x: 0, y: 0, width: 512, height: 512))
        XCTAssertEqual(d.shapes.count, 4)
        for s in d.shapes {
            XCTAssertEqual(s.clip.count, 1)
            assertRect(bounds(try XCTUnwrap(s.clip.first)), CGRect(x: 0, y: 0, width: 512, height: 512))
        }
        XCTAssertEqual(d.shapes[1].fill.fixed, RGBA(rgb: 0xFF9811))
    }

    func testWhatIsNotAnSvgThisReaderDrawsThrows() {
        for x in ["", "<html></html>", "<svg><g></svg>", #"<svg viewBox="0 0 0 0"/>"#] {
            XCTAssertThrowsError(try parseSvg(x), x)
        }
    }

    func testEveryIconAndIllustrationOfTheSdkReads() throws {
        var all = [
            VnIcons.back, VnIcons.globe, VnIcons.clock, VnIcons.card, VnIcons.passport,
            VnIcons.face, VnIcons.shield, VnIcons.sun, VnIcons.flat, VnIcons.corners,
            VnIcons.sparkle, VnIcons.glasses, VnIcons.user, VnIcons.eye, VnIcons.camera,
            VnIcons.upload, VnIcons.image, VnIcons.check, VnIcons.retry, VnIcons.flip,
            VnIcons.chevron, VnIcons.alert, VnIcons.scan, VnIcons.hourglass,
            mark, selfieIllustration, flipIllustration, welcomeIllustration,
        ]
        all += DocumentArt.allCases.map(documentIllustration)
        for ios in [true, false] {
            for passport in [true, false] { all.append(chipIllustration(ios: ios, passport: passport)) }
        }
        for x in all {
            let d = try parseSvg(x)
            XCTAssertFalse(d.shapes.isEmpty, x)
            for s in d.shapes {
                let b = bounds(s.path)
                XCTAssertTrue(b.minX.isFinite && b.minY.isFinite && b.maxX.isFinite && b.maxY.isFinite, x)
            }
        }
    }

    // Flutter cuts the dashes itself; SwiftUI's stroke does, so the pattern
    // only has to reach it, scaled like the line.
    func testDashesCutALineIntoPieces() throws {
        let d = try parseSvg(selfieIllustration)
        XCTAssertEqual(d.shapes.first?.dashes, [8, 7])
        let scaled = try parseSvg(
            ##"<svg viewBox="0 0 30 10"><g transform="scale(2)"><path d="M0 0H15" stroke="#000" stroke-dasharray="4 3"/></g></svg>"##
        )
        XCTAssertEqual(scaled.shapes.first?.dashes, [8, 6])
        XCTAssertEqual(scaled.shapes.first?.strokeWidth, 2)
    }

    // Not in the Flutter SDK: the drawing is fitted to its box, centred.
    func testADrawingIsFittedToItsBoxCentred() {
        let t = fitTransform(CGRect(x: 0, y: 0, width: 240, height: 150), in: CGSize(width: 250, height: 156))
        let box = CGRect(x: 0, y: 0, width: 240, height: 150).applying(t)
        XCTAssertEqual(box.width / box.height, 240 / 150, accuracy: 1e-6)
        XCTAssertEqual(box.midX, 125, accuracy: 1e-6)
        XCTAssertEqual(box.midY, 78, accuracy: 1e-6)
        let mark = fitTransform(CGRect(x: 8, y: 6.5, width: 32, height: 35.5), in: CGSize(width: 14, height: 16))
        let origin = CGPoint(x: 8, y: 6.5).applying(mark)
        XCTAssertGreaterThanOrEqual(origin.x, 0)
        XCTAssertGreaterThanOrEqual(origin.y, -1e-9)
    }

    @MainActor
    func testADrawingIsParsedOnceAndKept() throws {
        let a = try drawingOf(VnIcons.check)
        let b = try drawingOf(VnIcons.check)
        XCTAssertEqual(a, b)
        XCTAssertThrowsError(try drawingOf("<html></html>"))
    }
}
