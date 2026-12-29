// Kept in step with the Flutter SDK's test/system_test.dart. Where it stands
// in a method channel, the opener here stands in for UIApplication.
import UIKit
import XCTest
@testable import VerifNer

@MainActor
private final class Opener {
    var opened: [URL] = []
    var answer: (URL) -> Bool = { _ in true }

    func open(_ url: URL) -> Bool {
        opened.append(url)
        return answer(url)
    }
}

@MainActor
final class SystemTests: XCTestCase {
    func testOnlyAnHttpsLinkReachesTheNativeSide() async {
        let opener = Opener()
        let links = NativeSystemLinks { opener.open($0) }
        let ok = await links.openUrl("https://example.com/privacy")
        XCTAssertTrue(ok)
        for bad in [
            "http://example.com",
            "intent://scan#Intent;end",
            "javascript:alert(1)",
            "https://",
            "tel:123",
            "",
        ] {
            let opened = await links.openUrl(bad)
            XCTAssertFalse(opened, bad)
        }
        XCTAssertEqual(opener.opened.map(\.absoluteString), ["https://example.com/privacy"])
    }

    func testSettingsAndFalseWithoutANativeSide() async {
        let opener = Opener()
        opener.answer = { $0.absoluteString == UIApplication.openSettingsURLString }
        let links = NativeSystemLinks { opener.open($0) }
        let settings = await links.openAppSettings()
        XCTAssertTrue(settings)
        // iOS has no NFC switch: nothing is opened.
        let nfc = await links.openNfcSettings()
        XCTAssertFalse(nfc)
        XCTAssertEqual(opener.opened.count, 1)
        // Nothing could open it: false.
        opener.answer = { _ in false }
        let refused = await links.openAppSettings()
        XCTAssertFalse(refused)
    }

    func testAnHttpsLinkIsOneWithAHostWhateverTheCaseOfItsScheme() {
        XCTAssertTrue(isHttps("https://example.com"))
        XCTAssertTrue(isHttps("HTTPS://example.com/a?b=c"))
        XCTAssertTrue(isHttps(" https://example.com/privacy "))
        XCTAssertFalse(isHttps("https:///path"))
        XCTAssertFalse(isHttps("ftp://example.com"))
        XCTAssertFalse(isHttps("example.com"))
    }
}
