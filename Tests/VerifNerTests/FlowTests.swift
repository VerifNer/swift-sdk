// Kept in step with the React Native SDK's src/__tests__/flow.test.ts and the
// Flutter SDK's test/flow_test.dart.
import XCTest
@testable import VerifNer

private let cni = DocumentType.cni
private let cniOld = DocumentType.cniOld
private let passport = DocumentType.passport

private func opts(
    showWelcome: Bool = true,
    documentType: DocumentType? = nil,
    doc: DocumentType = cni,
    selfie: Bool = true,
    chip: Bool = false
) -> PathOptions {
    PathOptions(showWelcome: showWelcome, documentType: documentType, doc: doc, selfie: selfie, chip: chip)
}

final class FlowTests: XCTestCase {
    func testACNIWithASelfieGoesThroughEveryScreen() {
        XCTAssertEqual(flowPath(opts()), [
            .welcome, .document, .prepare, .front, .flip, .back, .selfiePrep, .selfie, .sending,
        ])
    }

    func testAPassportAskedForSkipsThePickerAndTheBack() {
        XCTAssertEqual(flowPath(opts(documentType: passport, doc: passport)), [
            .welcome, .prepare, .front, .selfiePrep, .selfie, .sending,
        ])
    }

    func testThePaperCardHasOneSideNoSelfieNoWelcome() {
        XCTAssertEqual(flowPath(opts(showWelcome: false, doc: cniOld, selfie: false)), [
            .document, .prepare, .front, .sending,
        ])
    }

    func testTheProgressShareRunsFrom0To100() {
        XCTAssertEqual(progressShare(opts(), .welcome), 0)
        XCTAssertEqual(progressShare(opts(), .sending), 100)
        XCTAssertEqual(progressShare(opts(), .front), 38)
    }

    func testAfterEachPhoto() {
        XCTAssertEqual(nextAfter(.front, cni, selfie: true), .flip)
        XCTAssertEqual(nextAfter(.back, cni, selfie: true), .selfiePrep)
        XCTAssertEqual(nextAfter(.front, passport, selfie: true), .selfiePrep)
        XCTAssertEqual(nextAfter(.front, passport, selfie: false), .send)
        XCTAssertEqual(nextAfter(.selfie, cni, selfie: true), .send)
        XCTAssertEqual(firstScreen(passport), .prepare)
        XCTAssertEqual(firstScreen(cni), .document)
        XCTAssertEqual(firstScreen(nil), .document)
    }

    func testTheChipStepSitsAfterTheDocumentPhotosAndNeverForThePaperCNI() throws {
        XCTAssertEqual(flowPath(opts(showWelcome: false, documentType: passport, doc: passport, chip: true)), [
            .prepare, .front, .chip, .selfiePrep, .selfie, .sending,
        ])
        let card = flowPath(opts(showWelcome: false, chip: true))
        let flip = try XCTUnwrap(card.firstIndex(of: .flip))
        let chip = try XCTUnwrap(card.firstIndex(of: .chip))
        XCTAssertEqual(Array(card[flip...chip]), [.flip, .back, .chip])
        XCTAssertFalse(flowPath(opts(doc: cniOld, chip: true)).contains(.chip))
        XCTAssertFalse(flowPath(opts()).contains(.chip))
    }

    func testAConfirmedDocumentPhotoLeadsToTheChipStepWhenItIsOn() {
        XCTAssertEqual(nextAfter(.front, passport, selfie: true, chip: true), .chip)
        XCTAssertEqual(nextAfter(.front, cni, selfie: true, chip: true), .flip)
        XCTAssertEqual(nextAfter(.back, cni, selfie: true, chip: true), .chip)
        XCTAssertEqual(nextAfter(.front, cniOld, selfie: true, chip: true), .selfiePrep)
        XCTAssertEqual(nextAfter(.front, passport, selfie: false, chip: true), .chip)
        XCTAssertEqual(nextAfter(.selfie, passport, selfie: true, chip: true), .send)
        XCTAssertEqual(afterChip(selfie: true), .selfiePrep)
        XCTAssertEqual(afterChip(selfie: false), .send)
    }

    func testTheChipStepIsSkippedOnAPhoneWithNoReaderUnlessRequired() {
        XCTAssertFalse(wantsChipStep(.optional, .unavailable))
        XCTAssertTrue(wantsChipStep(.optional, .disabled))
        XCTAssertTrue(wantsChipStep(.optional, nil))
        XCTAssertTrue(wantsChipStep(.required, .unavailable))
        XCTAssertFalse(wantsChipStep(.off, .ready))
    }

    func testTheChipStepOpensOnReadingTurningNFCOnOrTheDeadEnd() {
        XCTAssertEqual(chipEntry(.optional, .ready), .read)
        XCTAssertEqual(chipEntry(.optional, .disabled), .enable)
        XCTAssertEqual(chipEntry(.required, .disabled), .enable)
        XCTAssertEqual(chipEntry(.optional, .unavailable), .skip)
        XCTAssertEqual(chipEntry(.required, .unavailable), .blocked)
    }
}
