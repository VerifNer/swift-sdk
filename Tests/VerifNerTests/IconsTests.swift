// Kept in step with the React Native SDK's
// src/__tests__/chip-illustration.test.ts and the Flutter SDK's
// test/icons_test.dart.
import XCTest
@testable import VerifNer

private let all = [false, true].flatMap { ios in
    [false, true].map { passport in chipIllustration(ios: ios, passport: passport) }
}

final class IconsTests: XCTestCase {
    func testTheChipIllustrationOnlyUsesTheThemeColoursSoDarkModeFollows() {
        let hex = try? NSRegularExpression(pattern: #"#[0-9a-f]{3,6}\b"#, options: .caseInsensitive)
        for xml in all {
            XCTAssertTrue(xml.hasPrefix(#"<svg viewBox="0 0 240 150""#))
            XCTAssertEqual(hex?.numberOfMatches(in: xml, range: NSRange(xml.startIndex..., in: xml)), 0)
            XCTAssertTrue(xml.contains("var(--vn-acc)"))
        }
    }

    func testTheReaderIsInTheMiddleOfAnAndroidPhoneAndAtTheTopOfAnIPhone() {
        XCTAssertTrue(chipIllustration(ios: false, passport: false).contains(#"cx="120" cy="80" r="20""#))
        XCTAssertTrue(chipIllustration(ios: true, passport: false).contains(#"cx="120" cy="68" r="12""#))
        XCTAssertFalse(chipIllustration(ios: true, passport: false).contains(#"r="20""#))
    }

    func testAPassportIsDrawnClosedWithTheChipSymbolOnItsCover() {
        XCTAssertTrue(chipIllustration(ios: false, passport: true).contains(#"r="3.6""#))
        XCTAssertFalse(chipIllustration(ios: false, passport: false).contains(#"r="3.6""#))
    }

    func testTheIllustrationsMatchTheReactNativeSdkNumberForNumber() {
        // Integer coordinates, as JavaScript prints them.
        XCTAssertTrue(documentIllustration(.cni).contains(#"<rect x="44" y="27" width="152" height="96" rx="9""#))
        XCTAssertTrue(documentIllustration(.passport).contains(#"<rect x="45" y="22" width="150" height="106" rx="6""#))
        XCTAssertTrue(documentIllustration(.cniOld).contains(#"<rect x="72" y="12" width="96" height="126" rx="5""#))
        XCTAssertFalse(documentIllustration(.back).contains(#".0""#))
        XCTAssertTrue(chipIllustration(passport: true).contains(#"<circle cx="120" cy="106.5" r="3.6""#))
    }
}
