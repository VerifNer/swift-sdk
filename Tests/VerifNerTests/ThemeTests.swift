// Kept in step with the React Native SDK's src/__tests__/theme.test.ts.
import XCTest
@testable import VerifNer

private let ink = RGBA(rgb: 0x0B0C0E)
private let white = RGBA(rgb: 0xFFFFFF)
private func hex(_ h: String) -> RGBA { parseHex(h)! }
private func brand(_ j: [String: Any]) -> Branding { Branding(json: j) }

private func light(brand: Branding? = nil, appearance: Appearance? = nil) -> Palette {
    palette(.light, systemDark: false, brand: brand, appearance: appearance)
}

final class ThemeTests: XCTestCase {
    func testLuminanceSpansBlackToWhite() {
        XCTAssertEqual(luminance(RGBA(rgb: 0x000000)), 0)
        XCTAssertEqual(luminance(white), 1, accuracy: 1e-9)
    }

    func testTextOnAColourIsWhicheverOfWhiteAndInkContrastsMore() {
        // Dark accents keep white, VerifNer's blue included.
        for c in ["#2e5bff", "#2563eb", "#7c3aed", "#e11d48", "#000000"] {
            XCTAssertEqual(textOn(hex(c)), white, c)
        }
        // Mid tones a fixed 0.55 cut-off gave white at about 2:1 get ink.
        for c in ["#f59e0b", "#f97316", "#16a34a", "#06b6d4", "#84cc16", "#ffffff"] {
            XCTAssertEqual(textOn(hex(c)), ink, c)
        }
    }

    func testAnOrangeAccentGetsInkFromTheConsoleOrTheApp() {
        XCTAssertEqual(light(brand: brand(["color": "#f97316"])).onAcc, ink)
        XCTAssertEqual(
            light(appearance: Appearance(colors: AppearanceColors(accent: hex("#f97316")))).onAcc,
            ink
        )
    }

    func testTheThemeFollowsTheOptionThenThePhoneABrandingWins() {
        XCTAssertTrue(palette(.auto, systemDark: true).dark)
        XCTAssertFalse(palette(.auto, systemDark: false).dark)
        XCTAssertFalse(palette(.light, systemDark: true).dark)
        XCTAssertTrue(light(brand: brand(["theme": "dark"])).dark)
    }

    func testABrandColourSetsTheAccentAndReadableTextOnIt() {
        let yellow = light(brand: brand(["color": "#ffd400"]))
        XCTAssertEqual(yellow.acc, hex("#ffd400"))
        XCTAssertEqual(yellow.onAcc, ink)
        let deep = light(brand: brand(["color": "#123456", "radius": "pill", "title_color": true]))
        XCTAssertEqual(deep.onAcc, white)
        XCTAssertEqual(deep.radius, 999)
        XCTAssertEqual(deep.titleColor, hex("#123456"))
        XCTAssertEqual(light(brand: brand(["color": "red"])).acc, hex("#2e5bff"))
    }

    func testTheAppsColoursApplyOverVerifNersAndTheConsolesPerTheme() {
        let a = Appearance(
            colors: AppearanceColors(accent: hex("#f5a524"), background: hex("#0c0d10"), text: hex("#eceef1")),
            darkColors: AppearanceColors(accent: hex("#ffb84d"))
        )
        let l = light(brand: brand(["color": "#123456"]), appearance: a)
        XCTAssertEqual(l.acc, hex("#f5a524"), "the app wins over the console")
        XCTAssertEqual(l.onAcc, ink, "the same contrast rule as the console")
        XCTAssertEqual(
            light(appearance: Appearance(colors: AppearanceColors(accent: hex("#f5a524"), onAccent: hex("#15120a"))))
                .onAcc,
            hex("#15120a"),
            "or the app says"
        )
        XCTAssertEqual(l.bg, hex("#0c0d10"))
        XCTAssertEqual(l.text, hex("#eceef1"))
        XCTAssertEqual(l.titleColor, hex("#eceef1"))
        XCTAssertEqual(l.surface, hex("#f5f5f7"), "one left out keeps the default")
        let d = palette(.dark, systemDark: false, appearance: a)
        XCTAssertEqual(d.acc, hex("#ffb84d"), "darkColors in the dark theme")
        XCTAssertEqual(d.bg, hex("#0b0c0e"), "darkColors replace colors")
        XCTAssertEqual(
            palette(.dark, systemDark: false, appearance: Appearance(colors: AppearanceColors(accent: hex("#00aa55"))))
                .acc,
            hex("#00aa55"),
            "colors serve both without darkColors"
        )
    }

    func testOnlyRRGGBBIsReadFromTheAPI() {
        XCTAssertEqual(parseHex("#0A7C66"), RGBA(rgb: 0x0A7C66))
        XCTAssertNil(parseHex("teal"))
        XCTAssertNil(parseHex("#fff"))
        XCTAssertNil(parseHex(nil))
    }
}
