// The screens' decisions (UI/Screens.swift, UI/Photo.swift), from the
// Flutter SDK's test/flow_widget_test.dart and the React Native SDK's flow
// tests: the Flutter tests drive the whole flow by tapping; here the
// decisions each screen makes are checked directly, and each screen is
// drawn once on the simulator. What only the flow decides (the path, the
// steps reported, the session check) is in FlowWidgetTests.
import SwiftUI
import UIKit
import XCTest
@testable import VerifNer

private func brand(_ j: [String: Any]) -> Branding { Branding(json: j) }

/// Set from a callback on the main actor, read by the test.
@MainActor
private final class Flag {
    var set = false
}

private func result(_ verdict: String) -> VerificationResult {
    VerificationResult(json: [
        "id": "vrf_test", "verdict": verdict, "score": 0.97, "document_type": "passport",
        "latency_ms": 4200, "created_at": "2026-10-02T10:00:00.000Z",
    ])
}

/// `view` laid out and drawn at `size`, one pixel a point. With `until`,
/// the run loop turns until it holds (at most `timeout`), then `wait` more:
/// the first window of a run on a cold simulator can take seconds to come
/// up, so work started by the view is waited for, never timed.
@MainActor
func renderView<V: View>(
    _ view: V,
    _ size: CGSize,
    wait: TimeInterval = 0.05,
    until: (() -> Bool)? = nil,
    timeout: TimeInterval = 30
) -> UIImage {
    let host = UIHostingController(rootView: view.frame(width: size.width, height: size.height))
    host.view.frame = CGRect(origin: .zero, size: size)
    let window = UIWindow(frame: host.view.frame)
    window.rootViewController = host
    window.isHidden = false
    host.view.setNeedsLayout()
    host.view.layoutIfNeeded()
    if let until {
        let end = Date().addingTimeInterval(timeout)
        while !until(), Date() < end {
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
        XCTAssertTrue(until(), "the view's work did not happen within \(timeout) s")
    }
    RunLoop.main.run(until: Date().addingTimeInterval(wait))
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    let image = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
        host.view.layer.render(in: ctx.cgContext)
    }
    window.isHidden = true
    return image
}

final class ScreensTests: XCTestCase {
    // ── Welcome ──

    func testATestSessionSaysSoAndNothingShowsBeforeTheSessionIsKnown() {
        XCTAssertTrue(showsTestBadge(.test))
        XCTAssertFalse(showsTestBadge(.live))
        XCTAssertFalse(showsTestBadge(nil))
    }

    func testTheLanguageSwitchShowsTheLanguageAndOffersTheOther() {
        // flow_widget_test: tapping « FR » switches to English.
        XCTAssertEqual(languageSwitch(.fr).code, "FR")
        XCTAssertEqual(languageSwitch(.fr).label, "English")
        XCTAssertEqual(languageSwitch(.en).code, "EN")
        XCTAssertEqual(languageSwitch(.en).label, "Français")
    }

    func testTheWelcomeTakesTheOrganisationsTextsUnlessBlank() {
        let plain = welcomeTexts(nil, .fr)
        XCTAssertEqual(plain, WelcomeTexts(title: Copy.welcomeTitle.fr, help: Copy.welcomeHelp.fr, start: Copy.start.fr))
        let mine = welcomeTexts(
            brand(["texts": ["welcome_title": "Ouvrez votre compte", "welcome_help": "Deux minutes.", "start": "  "]]),
            .en
        )
        XCTAssertEqual(mine.title, "Ouvrez votre compte")
        XCTAssertEqual(mine.help, "Deux minutes.")
        XCTAssertEqual(mine.start, Copy.start.en, "a blank text keeps VerifNer's")
    }

    @MainActor
    func testTheWelcomesTitleAndButtonAreMediumAndItsLinesRegular() {
        let welcome = Welcome(mode: .test, training: false, brand: nil, selfie: true, onLang: {}, onStart: {})
        let all = texts(in: welcome)
        let words = welcomeTexts(nil, .fr)
        func weight(_ text: String) -> Font.Weight? { all.first { $0.text == text }?.weight }
        XCTAssertEqual(weight(words.title), .medium)
        XCTAssertEqual(weight(words.help), .regular)
        XCTAssertEqual(weight(words.start), .medium)
        XCTAssertEqual(weight(Copy.duration.fr), .regular)
        XCTAssertTrue(all.count > 5, "\(all.map(\.text))")
        XCTAssertEqual(Set(all.map(\.weight)), [.regular, .medium])
        // Without branding the illustration tops it, never the mark: the
        // mark is only in the « Sécurisé par VerifNer » line.
        let drawings = icons(in: welcome).map(\.xml)
        XCTAssertEqual(drawings.filter { $0 == welcomeIllustration }.count, 1)
        XCTAssertEqual(drawings.filter { $0 == mark }.count, 1)
        let branded = Welcome(
            mode: nil, training: false, brand: brand(["app_name": "Banque Exemple"]), selfie: false,
            onLang: {}, onStart: {}
        )
        XCTAssertFalse(icons(in: branded).contains { $0.xml == welcomeIllustration })
        XCTAssertTrue(texts(in: branded).contains { $0.text == "B" })
    }

    func testTheWelcomeListsTheSelfieOnlyWhenOneIsTaken() {
        XCTAssertEqual(welcomeSteps(selfie: false).map(\.title), [.stepDoc])
        XCTAssertEqual(welcomeSteps(selfie: true).map(\.title), [.stepDoc, .stepSelfie])
        XCTAssertEqual(welcomeSteps(selfie: true).map(\.sub), [.stepDocSub, .stepSelfieSub])
    }

    // ── Which document ──

    func testNigerOffersItsCardItsPaperCardThenThePassport() {
        // flow_widget_test: « a card: document, the language switch, back ».
        XCTAssertEqual(documentsOffered("NER", only: nil), [.cni, .cniOld, .passport])
        XCTAssertEqual(documentsOffered("SEN", only: nil), [.cni, .passport])
        XCTAssertEqual(documentsOffered("FRA", only: nil), [.passport])
        // A card asked for: no passport; a passport asked for: no card.
        XCTAssertEqual(documentsOffered("NER", only: .cni), [.cni, .cniOld])
        XCTAssertEqual(documentsOffered("MLI", only: .cni), [.cni])
        XCTAssertEqual(documentsOffered("NER", only: .passport), [.passport])
    }

    func testEachCountrysCardIsDescribedByItsName() {
        XCTAssertEqual(cardSub(.aes), .cniSubAes)
        XCTAssertEqual(cardSub(.ecowas), .cniSubEcowas)
        XCTAssertEqual(cardSub(.ghana), .cniSubGhana)
        XCTAssertEqual(cardSub(.ner), .cniSub)
        XCTAssertEqual(cardSub(nil), .cniSub)
        XCTAssertEqual(documentChoice(.cni, card: cardOf("GHA")), DocumentChoice(icon: VnIcons.card, title: .cni, sub: .cniSubGhana))
        XCTAssertEqual(documentChoice(.cniOld, card: .ner), DocumentChoice(icon: VnIcons.passport, title: .cniOld, sub: .cniOldSub))
        XCTAssertEqual(documentChoice(.passport, card: nil), DocumentChoice(icon: VnIcons.passport, title: .passport, sub: .passportSub))
    }

    func testACountryWhoseCardIsNotReadSaysOnlyThePassportIs() {
        XCTAssertTrue(showsPassportOnly("FRA", documentType: nil))
        XCTAssertFalse(showsPassportOnly("FRA", documentType: .passport))
        XCTAssertFalse(showsPassportOnly("NER", documentType: nil))
    }

    func testTheCountryRowTellsVoiceOverWhereItLeads() {
        XCTAssertEqual(countryRowLabel("DEU", .fr), "\(Copy.countryLabel.fr) : Allemagne. \(Copy.countryChange.fr)")
        XCTAssertEqual(countryRowLabel("DEU", .en), "\(Copy.countryLabel.en) : Germany. \(Copy.countryChange.en)")
    }

    // ── Prepare, flip, selfie ──

    func testThePreparationFollowsTheDocument() {
        let card = preparation(.cni)
        XCTAssertEqual(card.help, .prepHelpCni)
        XCTAssertEqual(card.shoot, .shootFront)
        XCTAssertEqual(card.name, .cni)
        XCTAssertEqual(card.icon, VnIcons.card)
        XCTAssertEqual(card.art, .cni)
        XCTAssertEqual(card.tips.map(\.line), [.tipLight, .tipFlat, .tipCorners, .tipGlare])

        let passport = preparation(.passport)
        XCTAssertEqual(passport.help, .prepHelpPassport)
        XCTAssertEqual(passport.shoot, .shootPassport)
        XCTAssertEqual(passport.art, .passport)
        // A passport or the paper card folds and is held in the hand.
        XCTAssertEqual(passport.tips.map(\.line), [.tipLight, .tipHold, .tipCorners, .tipGlare])

        let old = preparation(.cniOld)
        XCTAssertEqual(old.help, .prepHelpOld)
        XCTAssertEqual(old.shoot, .shootOld)
        XCTAssertEqual(old.name, .cniOld)
        XCTAssertEqual(old.icon, VnIcons.passport)
        XCTAssertEqual(old.art, .cniOld)
        XCTAssertEqual(old.tips[1].line, .tipHold)
    }

    func testTheSelfieTipsInOrder() {
        XCTAssertEqual(selfieTips.map(\.line), [.tipFaceLight, .tipNoGlasses, .tipAlone, .tipLook])
        XCTAssertEqual(selfieTips.map(\.icon), [VnIcons.sun, VnIcons.glasses, VnIcons.user, VnIcons.eye])
    }

    func testTheGalleryTilesDashesFollowTheTheme() {
        XCTAssertEqual(uploadDashColor(palette(.light, systemDark: false)), RGBA(rgb: 0xB7B7B7))
        XCTAssertEqual(uploadDashColor(palette(.dark, systemDark: false)), RGBA(rgb: 0x4A505B))
    }

    // ── Review ──

    func testThePhotoCheckRunsForADocumentSideNeverForTheSelfie() {
        XCTAssertTrue(runsPrecheck(hasCheck: true, side: .front))
        XCTAssertTrue(runsPrecheck(hasCheck: true, side: .back))
        XCTAssertFalse(runsPrecheck(hasCheck: true, side: nil))
        XCTAssertFalse(runsPrecheck(hasCheck: false, side: .front))
    }

    func testAWarningMakesRetakingTheSuggestedAction() {
        XCTAssertFalse(retakeIsPrimary(waiting: true, check: nil), "while checking, confirming leads")
        XCTAssertFalse(retakeIsPrimary(waiting: false, check: nil), "no answer, nothing to say")
        XCTAssertFalse(retakeIsPrimary(waiting: false, check: .ok))
        for issue in PrecheckAnswer.allCases where issue != .ok {
            XCTAssertTrue(retakeIsPrimary(waiting: false, check: issue), "\(issue)")
        }
    }

    func testTheLineUnderThePhotoSaysWhatTheCheckSaw() {
        XCTAssertEqual(reviewNote(waiting: true, check: nil, side: .front), .checking)
        XCTAssertNil(reviewNote(waiting: false, check: nil, side: .front), "the check failed: no line")
        XCTAssertNil(reviewNote(waiting: false, check: nil, side: nil), "the selfie has none")
        XCTAssertEqual(reviewNote(waiting: false, check: .ok, side: .back), .ok)
        XCTAssertEqual(reviewNote(waiting: false, check: .glare, side: .front), .warn(.pcGlare))
        XCTAssertEqual(reviewNote(waiting: false, check: .wrongSide, side: .front), .warn(.pcWrongFront))
        XCTAssertEqual(reviewNote(waiting: false, check: .wrongSide, side: .back), .warn(.pcWrongBack))
    }

    func testTheRemindersUnderThePhoto() {
        XCTAssertEqual(reviewChecks(side: .front, moved: false), [.chkSharp, .chkCorners, .chkGlare])
        XCTAssertEqual(reviewChecks(side: .back, moved: true), [.chkSharp, .chkCorners, .chkGlare])
        XCTAssertEqual(reviewChecks(side: nil, moved: false), [.chkFace, .chkAlone])
        XCTAssertEqual(reviewChecks(side: nil, moved: true), [.chkFace, .chkAlone, .chkMoved])
    }

    func testThePhotosBoxTakesItsShapeOr4By3() {
        let url = URL(fileURLWithPath: "/tmp/x.jpg")
        XCTAssertEqual(reviewAspect(ImageFile(url: url, width: 1600, height: 1200)), 4 / 3, accuracy: 1e-9)
        XCTAssertEqual(reviewAspect(ImageFile(url: url, width: 900, height: 1600)), 0.5625, accuracy: 1e-9)
        XCTAssertEqual(reviewAspect(ImageFile(url: url)), 4 / 3, accuracy: 1e-9)
        XCTAssertEqual(reviewAspect(ImageFile(url: url, width: 0, height: 1200)), 4 / 3, accuracy: 1e-9)
    }

    func testAPhotoIsDecodedUprightAtTheSizeShownNeverFullSize() throws {
        let dir = try scratchFolder(self)
        let file = dir.appendingPathComponent("shot.jpg")
        // 1200 × 800 stored, EXIF orientation 6: an upright 800 × 1200.
        try writeJpeg(file, width: 1200, height: 800, orientation: 6) { x, _ in x < 600 ? (255, 0, 0) : (0, 0, 255) }
        let copy = try XCTUnwrap(displayImage(file, maxPixels: 300))
        XCTAssertEqual(copy.width, 200)
        XCTAssertEqual(copy.height, 300)
        XCTAssertNil(displayImage(dir.appendingPathComponent("none.jpg"), maxPixels: 300))
        XCTAssertNil(displayImage(URL(string: "https://example.com/a.jpg")!, maxPixels: 300), "files only")
        XCTAssertEqual(photoPixels(scale: 3), 1440)
        XCTAssertEqual(photoPixels(scale: 0), 480)
    }

    // ── Sending ──

    func testSendingThePhotosThenTheAnalysis() {
        XCTAssertTrue(sendingStates(progress: 0) == (.now, .todo))
        XCTAssertTrue(sendingStates(progress: 0.99) == (.now, .todo))
        XCTAssertTrue(sendingStates(progress: 1) == (.done, .now))
        XCTAssertEqual(retryLine(.busy), .busy)
        XCTAssertEqual(retryLine(.network), .network)
        XCTAssertNil(retryLine(nil))
    }

    // ── Result ──

    func testTheVerdictStaysHiddenByDefault() {
        // flow_widget_test: « passport from the gallery … sent ».
        for verdict in ["verified", "review", "rejected"] {
            let look = resultLook(result(verdict), showVerdict: false, appName: nil, lang: .fr)
            XCTAssertEqual(look, ResultLook(tone: .ok, icon: VnIcons.check, title: .doneTitle, help: Copy.doneHelp.fr))
        }
    }

    func testShowVerdictShowsTheVerdictNeverTheReasons() {
        // flow_widget_test: « showVerdict shows the verdict, never the reasons ».
        XCTAssertEqual(
            resultLook(result("verified"), showVerdict: true, appName: nil, lang: .fr),
            ResultLook(tone: .ok, icon: VnIcons.check, title: .verified, help: Copy.verifiedHelp.fr)
        )
        XCTAssertEqual(
            resultLook(result("review"), showVerdict: true, appName: "Banque Exemple", lang: .en),
            ResultLook(tone: .warn, icon: VnIcons.hourglass, title: .review, help: Copy.reviewHint.en)
        )
        XCTAssertEqual(
            resultLook(result("rejected"), showVerdict: true, appName: nil, lang: .fr),
            ResultLook(tone: .bad, icon: VnIcons.alert, title: .rejected, help: Copy.rejectedHelp.fr)
        )
        // A verdict this version does not know, or a lost answer: only sent.
        XCTAssertEqual(resultLook(result("escalated"), showVerdict: true, appName: nil, lang: .fr).title, .doneTitle)
        XCTAssertEqual(resultLook(nil, showVerdict: true, appName: nil, lang: .fr).title, .doneTitle)
    }

    func testTheLastScreenNamesTheOrganisationThatWillAnswer() {
        let look = resultLook(nil, showVerdict: false, appName: " Banque Exemple ", lang: .fr)
        XCTAssertEqual(look.help, Copy.doneHelpApp.fr.replacingOccurrences(of: "{app}", with: "Banque Exemple"))
        XCTAssertFalse(look.help.contains("{app}"))
        XCTAssertEqual(resultLook(nil, showVerdict: false, appName: "  ", lang: .en).help, Copy.doneHelp.en)
    }

    // ── Errors ──

    func testEachFailureGetsItsDiscAndItsActions() {
        // flow_widget_test: an expired session has no retry, only the close
        // button the flow adds.
        let expired = failureFor("session_expired")
        XCTAssertNil(expired.retry)
        XCTAssertEqual(errorIcon(expired), VnIcons.alert)
        XCTAssertNil(failureFor("session_completed").retry)
        let network = failureFor("network")
        XCTAssertEqual(network.retry, .send)
        XCTAssertEqual(errorIcon(network), VnIcons.retry)
        XCTAssertEqual(errorIcon(failureFor("unreadable")), VnIcons.retry)
        // Only a refused camera opens the settings.
        XCTAssertTrue(offersSettings(failureFor("camera_denied")))
        XCTAssertFalse(offersSettings(failureFor("camera_unavailable")))
        XCTAssertFalse(offersSettings(network))
    }

    // ── Every screen draws ──

    @MainActor
    func testEveryScreenLaysOutAndPaintsItsBackground() throws {
        let dir = try scratchFolder(self)
        let file = dir.appendingPathComponent("shot.jpg")
        try writeJpeg(file, width: 160, height: 120) { _, _ in (40, 40, 40) }
        let shot = ImageFile(url: file, width: 160, height: 120)
        let screens: [(String, AnyView)] = [
            ("welcome", AnyView(Welcome(mode: .test, training: true, brand: nil, selfie: true, onLang: {}, onStart: {}))),
            ("document", AnyView(ChooseDocument(
                share: 20, onBack: {}, doc: .cni, docs: documentsOffered("NER", only: nil), country: "NER",
                flags: nil, onCountry: {}, passportOnly: false, training: false, onPick: { _ in }, onContinue: {}
            ))),
            ("prepare", AnyView(Prepare(share: 30, onBack: {}, doc: .cniOld, country: "NER", flags: nil, onShoot: {}, onUpload: {}))),
            ("flip", AnyView(Flip(share: 50, onBack: {}, onShoot: {}, onUpload: {}))),
            ("selfie", AnyView(SelfieTips(share: 70, onBack: {}, training: true, onShoot: {}))),
            ("review", AnyView(Review(
                share: 40, side: .front, image: shot, moved: false, precheck: { .glare }, onRetake: {}, onConfirm: {}
            ))),
            ("processing", AnyView(Processing(share: 40))),
            ("sending", AnyView(Sending(progress: 0.4, retrying: .busy))),
            ("result", AnyView(ResultScreen(result: result("review"), showVerdict: true, appName: nil, onClose: {}))),
            ("error", AnyView(ErrorScreen(failure: failureFor("camera_denied"), onRetry: {}, onSettings: {}, onClose: {}))),
            ("picker", AnyView(CountryPicker(share: 20, countries: countryCodes, current: "NER", flags: nil, onPick: { _ in }))),
        ]
        let scope = FlowScope(palette: palette(.dark, systemDark: false), lang: .en)
        for (name, screen) in screens {
            let image = renderView(screen.environment(\.flow, scope), CGSize(width: 390, height: 844))
            XCTAssertEqual(image.size, CGSize(width: 390, height: 844), name)
        }
    }

    @MainActor
    func testAWarningLightsRetakeInTheAccent() throws {
        let dir = try scratchFolder(self)
        let file = dir.appendingPathComponent("shot.jpg")
        try writeJpeg(file, width: 160, height: 120) { _, _ in (40, 40, 40) }
        let shot = ImageFile(url: file, width: 160, height: 120)
        let p = palette(.light, systemDark: false)
        let scope = FlowScope(palette: p, lang: .fr, showSecured: false)
        func buttons(_ answer: PrecheckAnswer?) -> (retake: [Int], confirm: [Int]) {
            let asked = Flag()
            let view = Review(
                share: 40, side: .front, image: shot, moved: false,
                precheck: {
                    asked.set = true
                    return answer
                },
                onRetake: {}, onConfirm: {}
            )
            // Once the check has answered, a moment for the screen to show it.
            let image = renderView(
                view.environment(\.flow, scope), CGSize(width: 390, height: 844),
                wait: 0.5, until: { asked.set }
            )
            // The two buttons share the foot's row: found from the bottom,
            // then sampled 10 points above their lower edge, below the
            // labels, near each one's outer side.
            let bg = screenPixel(image, 4, 843)
            let bottom = stride(from: 843, to: 500, by: -1).first { y in
                !close(screenPixel(image, 40, y), bg, 2) || !close(screenPixel(image, 350, y), bg, 2)
            } ?? 0
            return (screenPixel(image, 40, bottom - 10), screenPixel(image, 350, bottom - 10))
        }
        let acc = [p.acc.red, p.acc.green, p.acc.blue].map { Int(($0 * 255).rounded()) }
        let warned = buttons(.glare)
        XCTAssertTrue(close(warned.retake, acc), "\(warned)")
        XCTAssertFalse(close(warned.confirm, acc), "\(warned)")
        let fine = buttons(.ok)
        XCTAssertFalse(close(fine.retake, acc), "\(fine)")
        XCTAssertTrue(close(fine.confirm, acc), "\(fine)")
    }
}

/// The RGB of one pixel of `image`, 0 to 255.
func screenPixel(_ image: UIImage, _ x: Int, _ y: Int) -> [Int] {
    guard let cg = image.cgImage else { return [] }
    var out = [UInt8](repeating: 0, count: 4)
    let ctx = CGContext(
        data: &out, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )
    ctx?.draw(cg, in: CGRect(x: -x, y: y - cg.height + 1, width: cg.width, height: cg.height))
    return out.prefix(3).map(Int.init)
}

private func close(_ a: [Int], _ b: [Int], _ tolerance: Int = 8) -> Bool {
    a.count == b.count && zip(a, b).allSatisfy { abs($0 - $1) <= tolerance }
}
