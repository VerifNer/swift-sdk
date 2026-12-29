// The kit's pure parts and the theme bridge (UI/Kit.swift,
// UI/ThemeBridge.swift). The Flutter SDK tests the same through its widget
// tests; these check the numbers directly, and draw a few views on the
// simulator to see the colours land.
import CoreText
import SwiftUI
import UIKit
import XCTest
@testable import VerifNer

private func brand(_ j: [String: Any]) -> Branding { Branding(json: j) }

private func light(_ b: Branding? = nil) -> Palette { palette(.light, systemDark: false, brand: b) }

private func channels(_ c: Color) -> (CGFloat, CGFloat, CGFloat, CGFloat) {
    var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
    UIColor(c).getRed(&r, green: &g, blue: &b, alpha: &a)
    return (r, g, b, a)
}

/// `view` drawn at `size`, one pixel a point.
@MainActor
private func render<V: View>(_ view: V, _ size: CGSize) -> UIImage {
    let host = UIHostingController(rootView: view.frame(width: size.width, height: size.height))
    host.view.frame = CGRect(origin: .zero, size: size)
    host.view.backgroundColor = .clear
    let window = UIWindow(frame: host.view.frame)
    window.rootViewController = host
    window.isHidden = false
    host.view.setNeedsLayout()
    host.view.layoutIfNeeded()
    // Let SwiftUI commit what it drew to the layers.
    RunLoop.main.run(until: Date().addingTimeInterval(0.05))
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
        host.view.layer.render(in: ctx.cgContext)
    }
}

/// `drawing` painted by the SVG painter into a bitmap of `size`.
private func draw(_ drawing: SvgDrawing, color: RGBA, vars: [String: RGBA], _ size: CGSize) -> UIImage {
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    format.opaque = false
    return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
        paint(drawing, in: ctx.cgContext, size: size, color: color, vars: vars)
    }
}

/// The colour of one pixel, 0 to 255 per channel.
private func pixel(_ image: UIImage, _ x: Int, _ y: Int) -> [Int] {
    guard let cg = image.cgImage else { return [] }
    var out = [UInt8](repeating: 0, count: 4)
    let ctx = CGContext(
        data: &out, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )
    ctx?.draw(cg, in: CGRect(x: -x, y: y - cg.height + 1, width: cg.width, height: cg.height))
    return out.map(Int.init)
}

private func near(_ a: [Int], _ b: [Int], _ tolerance: Int = 6) -> Bool {
    a.count == b.count && zip(a, b).allSatisfy { abs($0 - $1) <= tolerance }
}

final class KitTests: XCTestCase {
    func testAColourKeepsItsChannelsInSwiftUI() {
        let (r, g, b, a) = channels(RGBA(rgb: 0x2E5BFF, alpha: 0.5).color)
        XCTAssertEqual(r, 0x2E / 255, accuracy: 1e-3)
        XCTAssertEqual(g, 0x5B / 255, accuracy: 1e-3)
        XCTAssertEqual(b, 0xFF / 255, accuracy: 1e-3)
        XCTAssertEqual(a, 0.5, accuracy: 1e-3)
    }

    func testTheDrawingsGetTheThemesColours() {
        let dark = FlowScope(palette: palette(.dark, systemDark: false), lang: .fr)
        XCTAssertEqual(dark.vars["--vn-acc"], RGBA(rgb: 0x4D74FF))
        XCTAssertEqual(dark.vars["--vn-illo-1"], RGBA(rgb: 0x1D2026))
        XCTAssertEqual(dark.vars["--vn-illo-3"], RGBA(rgb: 0x4A505B))
        let branded = FlowScope(palette: light(brand(["color": "#123456"])), lang: .en)
        XCTAssertEqual(branded.vars["--vn-acc"], RGBA(rgb: 0x123456))
        XCTAssertEqual(branded.t(.back), Copy.back.en)
    }

    func testCornersFollowTheBranding() {
        XCTAssertEqual(light().radius, 12)
        XCTAssertEqual(cardRadius(light()), 18)
        XCTAssertEqual(fieldRadius(light()), 12)
        let square = light(brand(["radius": "square"]))
        XCTAssertEqual(cardRadius(square), 4)
        XCTAssertEqual(fieldRadius(square), 4)
        let soft = light(brand(["radius": "soft"]))
        XCTAssertEqual(soft.radius, 10)
        XCTAssertEqual(cardRadius(soft), 18)
        // A pill is a capsule at any height.
        let pill = CGFloat(light(brand(["radius": "pill"])).radius)
        XCTAssertEqual(clampedRadius(pill, in: CGSize(width: 320, height: 56)), 28)
        XCTAssertEqual(clampedRadius(pill, in: CGSize(width: 320, height: 80)), 40)
        XCTAssertEqual(clampedRadius(12, in: CGSize(width: 320, height: 56)), 12)
    }

    func testTextFollowsTheTextSizeUpToTheLargestTheLayoutsTake() {
        XCTAssertEqual(scaledSize(17, for: .large), 17, accuracy: 0.01)
        XCTAssertLessThan(scaledSize(17, for: .xSmall), 17)
        XCTAssertGreaterThan(scaledSize(17, for: .xxxLarge), 17)
        XCTAssertGreaterThan(scaledSize(17, for: .accessibility2), scaledSize(17, for: .xxxLarge))
        XCTAssertEqual(scaledSize(17, for: .accessibility5), scaledSize(17, for: largestTypeSize))
    }

    func testTheFlowsWeightsReachUIKit() {
        XCTAssertEqual(uiWeight(.regular), .regular)
        XCTAssertEqual(uiWeight(.medium), .medium)
        XCTAssertEqual(uiWeight(.semibold), .semibold)
        XCTAssertEqual(uiWeight(.bold), .bold)
    }

    @MainActor
    func testWithoutAFamilyTheFlowUsesTheFigtreeItShips() throws {
        // What the flow passes when the app gives no `Appearance.fontFamily`.
        XCTAssertNil(FlowScope(palette: light(), lang: .fr).fontFamily)
        for family in [nil, ""] {
            let regular = flowFont(family: family, size: 16, weight: .regular)
            XCTAssertEqual(regular.familyName, "Figtree")
            XCTAssertEqual(regular.fontName, "Figtree-Regular")
            XCTAssertEqual(regular.pointSize, 16)
            XCTAssertEqual(flowFont(family: family, size: 16, weight: .medium).fontName, "Figtree-Medium")
        }
        // The two faces travel with their licence.
        for (name, ext) in [("Figtree-Regular", "ttf"), ("Figtree-Medium", "ttf"), ("OFL", "txt")] {
            XCTAssertNotNil(Bundle.module.url(forResource: name, withExtension: ext, subdirectory: "Fonts"), name)
        }
        // Registering them again (an app that ships Figtree too) changes
        // nothing.
        let url = try XCTUnwrap(Bundle.module.url(forResource: "Figtree-Medium", withExtension: "ttf", subdirectory: "Fonts"))
        XCTAssertFalse(CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil))
        XCTAssertEqual(flowFont(family: nil, size: 16, weight: .medium).fontName, "Figtree-Medium")
    }

    @MainActor
    func testTheAppsFamilyWinsAndOneItDidNotRegisterFallsBackToTheSystemFont() {
        // A family iOS has: its face nearest the weight.
        let medium = flowFont(family: "Helvetica Neue", size: 16, weight: .medium)
        XCTAssertEqual(medium.familyName, "Helvetica Neue")
        XCTAssertEqual(medium.fontName, "HelveticaNeue-Medium")
        let regular = flowFont(family: "Helvetica Neue", size: 16, weight: .regular)
        XCTAssertEqual(regular.fontName, "HelveticaNeue")
        let system = UIFont.systemFont(ofSize: 16, weight: .medium)
        let unknown = flowFont(family: "No Such Family", size: 16, weight: .medium)
        XCTAssertEqual(unknown.familyName, system.familyName)
        XCTAssertEqual(unknown.pointSize, 16)
    }

    @MainActor
    func testTitlesAndButtonsAreMediumAndEverythingElseRegular() {
        // Two steps thinner than before: bold is medium, semibold and
        // medium are regular.
        let headline = texts(in: Headline(title: "Titre", help: "Aide"))
        XCTAssertEqual(headline.map(\.text), ["Titre", "Aide"])
        XCTAssertEqual(headline.map(\.weight), [.medium, .regular])
        let button = texts(in: ActionButton(label: "Continuer", onTap: {}))
        XCTAssertEqual(Set(button.map(\.text)), ["Continuer"])
        XCTAssertEqual(Set(button.map(\.weight)), [.medium])
        XCTAssertEqual(texts(in: SectionLabel("Pays")).map(\.weight), [.medium])
        let secured = texts(in: Secured())
        XCTAssertEqual(secured.map(\.text), [Copy.secured.fr, "VerifNer"])
        XCTAssertEqual(secured.map(\.weight), [.regular, .medium])
    }

    func testTheWelcomeShowsTheIllustrationUnlessTheBrandingHasALogoOrAName() {
        XCTAssertEqual(logoArt(uri: nil, name: nil), .illustration)
        XCTAssertEqual(logoArt(uri: "http://example.com/logo.png", name: "  "), .illustration)
        XCTAssertEqual(logoArt(uri: nil, name: " banque Exemple"), .initial("B"))
        XCTAssertEqual(logoArt(uri: "javascript:alert(1)", name: "Banque"), .initial("B"))
        XCTAssertEqual(
            logoArt(uri: "https://example.com/logo.png", name: "Banque"),
            .image(.remote(URL(string: "https://example.com/logo.png")!))
        )
    }

    @MainActor
    func testTheIllustrationTakesTheMarksPlaceWithoutACardAndTheBrandingKeepsItsOwn() {
        let plain = icons(in: Logo())
        XCTAssertEqual(plain.map(\.xml), [welcomeIllustration])
        XCTAssertEqual(plain.first?.width, 224)
        XCTAssertEqual(plain.first?.height, 140)
        // No card behind it, unlike the other screens' `Illustration`.
        XCTAssertFalse(viewParts(Logo()).contains { $0 is Illustration })
        let initial = Logo(name: "Banque Exemple")
        XCTAssertTrue(icons(in: initial).isEmpty)
        XCTAssertEqual(texts(in: initial).map(\.text), ["B"])
        XCTAssertEqual(texts(in: initial).map(\.weight), [.medium])
        XCTAssertTrue(icons(in: Logo(uri: "data:image/png;base64,AAEC", name: "Banque")).isEmpty)
        // The « Sécurisé par VerifNer » line keeps the mark.
        XCTAssertEqual(icons(in: Secured()).map(\.xml), [mark])
    }

    func testTheConsentLineNamesTheOrganisationAndOnlyLinksHttps() {
        let plain = consentLine(lang: .fr, training: false, brand: nil)
        XCTAssertEqual(plain.text, Copy.consent.fr)
        XCTAssertNil(plain.link)
        let training = consentLine(lang: .en, training: true, brand: nil)
        XCTAssertEqual(training.text, Copy.consentTraining.en)
        XCTAssertEqual(training.link?.label, Copy.learnMore.en)
        XCTAssertEqual(training.link?.url, trainingUrl)
        let branded = consentLine(
            lang: .fr, training: true,
            brand: brand(["app_name": " Banque Exemple ", "privacy_url": "https://example.com/privacy"])
        )
        XCTAssertEqual(
            branded.text,
            Copy.consentBrand.fr.replacingOccurrences(of: "{app}", with: "Banque Exemple") + " " + Copy.trainingExtra.fr
        )
        XCTAssertEqual(branded.link?.label, Copy.privacyPolicy.fr)
        XCTAssertEqual(branded.link?.url, "https://example.com/privacy")
        let insecure = consentLine(
            lang: .fr, training: true,
            brand: brand(["app_name": "Banque Exemple", "privacy_url": "http://example.com/privacy"])
        )
        XCTAssertNil(insecure.link)
        // A blank name is no branding.
        XCTAssertEqual(consentLine(lang: .fr, training: false, brand: brand(["app_name": "  "])), plain)
    }

    func testALogoIsADataUrlOrAnHttpsLinkNothingElse() {
        XCTAssertEqual(logoSource("data:image/png;base64,AAEC"), .data(Data([0, 1, 2])))
        XCTAssertNil(logoSource("data:image/png;base64,%%%"))
        XCTAssertNil(logoSource("data:image/png,AAEC"))
        XCTAssertNil(logoSource("data:text/html;base64,AAEC"))
        XCTAssertEqual(logoSource("https://example.com/logo.png"), .remote(URL(string: "https://example.com/logo.png")!))
        XCTAssertNil(logoSource("http://example.com/logo.png"))
        XCTAssertNil(logoSource("javascript:alert(1)"))
        XCTAssertNil(logoSource(""))
        XCTAssertNil(logoSource(nil))
    }

    func testAFieldKeepsDigitsForTheNumberPadAndNoMoreThanItsLength() {
        XCTAssertEqual(fieldFilter("12a3٤", digits: true, maxLength: nil), "123")
        XCTAssertEqual(fieldFilter("ABCDEFGHIJ", digits: false, maxLength: 9), "ABCDEFGHI")
        XCTAssertEqual(fieldFilter("12345", digits: true, maxLength: 4), "1234")
        XCTAssertEqual(fieldFilter("é", digits: false, maxLength: nil), "é")
    }

    func testTheProgressBarStaysBetweenEmptyAndFull() {
        XCTAssertEqual(barFill(-10), 0)
        XCTAssertEqual(barFill(0), 0)
        XCTAssertEqual(barFill(42), 0.42, accuracy: 1e-9)
        XCTAssertEqual(barFill(140), 1)
    }

    func testADiscTakesItsTonesColours() {
        let p = light()
        XCTAssertEqual(toneColors(.ok, p).fg, p.ok)
        XCTAssertEqual(toneColors(.warn, p).bg, p.warnTint)
        XCTAssertEqual(toneColors(.bad, p).fg, p.bad)
    }

    func testAnIllustrationIsDrawnInTheThemesColours() throws {
        // A square filled with the accent, then a stroke in currentColor.
        let xml = #"<svg viewBox="0 0 10 10"><rect width="10" height="10" fill="var(--vn-acc)"/>"#
            + #"<path d="M0 2H10" stroke="currentColor" stroke-width="2"/></svg>"#
        let acc = RGBA(rgb: 0x2E5BFF), ink = RGBA(rgb: 0xFF0000)
        let image = draw(try parseSvg(xml), color: ink, vars: ["--vn-acc": acc], CGSize(width: 40, height: 40))
        // y grows downwards, as in SVG: the line is near the top.
        XCTAssertTrue(near(pixel(image, 20, 8), [255, 0, 0, 255]), "\(pixel(image, 20, 8))")
        XCTAssertTrue(near(pixel(image, 20, 30), [0x2E, 0x5B, 0xFF, 255]), "\(pixel(image, 20, 30))")
    }

    func testAFlagIsClippedToItsCircleAndAnUnknownVariablePaintsNothing() throws {
        let flag = ##"<svg viewBox="0 0 10 10"><mask id="m"><circle cx="5" cy="5" r="5" fill="#fff"/></mask>"##
            + ##"<rect width="10" height="10" fill="#ff9811" mask="url(#m)"/><rect width="10" height="10" fill="var(--nope)"/></svg>"##
        let image = draw(try parseSvg(flag), color: RGBA(rgb: 0), vars: [:], CGSize(width: 40, height: 40))
        XCTAssertTrue(near(pixel(image, 20, 20), [0xFF, 0x98, 0x11, 255]), "\(pixel(image, 20, 20))")
        XCTAssertTrue(near(pixel(image, 1, 1), [0, 0, 0, 0]), "\(pixel(image, 1, 1))")
    }

    @MainActor
    func testAScreenLaysOutItsPartsAndPaintsTheBackground() {
        let scope = FlowScope(palette: palette(.dark, systemDark: false), lang: .fr)
        let screen = Screen(share: 40, onBack: {}, title: "Titre", help: "Aide") {
            Tips(items: [(VnIcons.sun, .back)])
            Illustration(documentIllustration(.cni))
        } foot: {
            ActionButton(label: "Continuer", onTap: {}, loading: true)
            Consent(training: true, brand: nil)
        }
        let image = render(screen.environment(\.flow, scope), CGSize(width: 390, height: 844))
        // The dark background, in a corner nothing else covers.
        XCTAssertTrue(near(pixel(image, 389, 300), [0x0B, 0x0C, 0x0E, 255]), "\(pixel(image, 389, 300))")
    }
}
