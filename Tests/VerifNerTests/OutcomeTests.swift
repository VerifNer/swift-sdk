// Kept in step with the React Native SDK's src/__tests__/outcome.test.ts.
import XCTest
@testable import VerifNer

final class OutcomeTests: XCTestCase {
    func testEveryAPIErrorSaysWhatToDoNext() {
        XCTAssertEqual(failureFor("unreadable").retry, .retake)
        XCTAssertEqual(failureFor("not_an_image").retry, .retake)
        XCTAssertNil(failureFor("session_expired").retry)
        XCTAssertEqual(failureFor("session_completed").title, .errExpiredTitle)
        XCTAssertEqual(failureFor("insufficient_balance").title, .errUnavailableTitle)
        XCTAssertEqual(failureFor("network").retry, .send)
        XCTAssertEqual(failureFor("camera_denied").retry, .camera)
        XCTAssertEqual(failureFor("rate_limited").title, .errFailedTitle)
        XCTAssertEqual(failureFor("business_verification_required").title, .errUnavailableTitle)
        XCTAssertNil(failureFor("insecure_api_url").retry)
    }

    func testAServiceStillBusyAfterTheWaitsKeepsThePhotosForAnotherTry() {
        let f = failureFor("service_busy")
        XCTAssertEqual(f.text, .errBusy)
        XCTAssertEqual(f.retry, .send)
    }

    func testTheWrongSideReadsDifferentlyForEachSide() {
        XCTAssertEqual(precheckMessage(.wrongSide, .front), .pcWrongFront)
        XCTAssertEqual(precheckMessage(.wrongSide, .back), .pcWrongBack)
        XCTAssertEqual(precheckMessage(.glare, .front), .pcGlare)
        XCTAssertNil(precheckMessage(.ok, .front))
    }

    func testFrenchAndEnglishBothSaySomething() {
        for code in [
            "unreadable",
            "session_expired",
            "insufficient_balance",
            "service_busy",
            "network",
            "camera_denied",
            "capture_failed",
            "file_unreadable",
            "whatever",
        ] {
            let f = failureFor(code)
            for lang in Lang.allCases {
                XCTAssertFalse(f.title.of(lang).isEmpty, code)
                XCTAssertFalse(f.text.of(lang).isEmpty, code)
            }
        }
    }

    func testEveryLineOfTheCopyExistsInBothLanguages() {
        for c in Copy.allCases {
            XCTAssertFalse(c.fr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, c.rawValue)
            XCTAssertFalse(c.en.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, c.rawValue)
        }
    }

    // Swift only: the client's outcome and errors reach the same table.

    func testAFailedUploadOrAThrownErrorGetsTheScreenOfItsCode() {
        XCTAssertNil(failureFor(VerifyOutcome.sent(nil)))
        let refused = VerifyOutcome.failed(status: 422, error: APIError(code: "unreadable", message: "unreadable"))
        XCTAssertEqual(failureFor(refused), failureFor("unreadable"))
        XCTAssertEqual(failureFor(VerifNerError.network(timedOut: true) as any Error), failureFor("network"))
        XCTAssertEqual(
            failureFor(VerifNerError.api(code: "session_expired", status: 410, message: "expired") as any Error),
            failureFor("session_expired")
        )
        XCTAssertNil(failureFor(VerifNerError.aborted as any Error), "the flow went away")
        XCTAssertEqual(failureFor(CocoaError(.fileReadUnknown) as any Error), failureFor("network"))
    }
}
