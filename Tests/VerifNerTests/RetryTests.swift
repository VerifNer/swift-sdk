// Kept in step with the React Native SDK's src/__tests__/retry.test.ts.
import XCTest
@testable import VerifNer

final class RetryTests: XCTestCase {
    func testA4xxIsFinalThePersonMustAct() {
        XCTAssertEqual(nextStep(status: 422, attempt: 1), .stop)
        XCTAssertEqual(nextStep(status: 402, attempt: 1), .stop)
    }

    func testADroppedConnectionOrA5xxIsRetriedWithADoublingWait() {
        XCTAssertEqual(nextStep(status: nil, attempt: 1), .retryAfter(.network, 1))
        XCTAssertEqual(nextStep(status: 500, attempt: 2), .retryAfter(.network, 2))
        XCTAssertEqual(nextStep(status: 502, attempt: 3), .stop)
    }

    func testA503BusyIsWaitedOutForAbout30sWithJitter() {
        XCTAssertEqual(nextStep(status: 503, attempt: 1, random: { 0 }), .retryAfter(.busy, 4))
        XCTAssertEqual(nextStep(status: 503, attempt: 1, random: { 1 }), .retryAfter(.busy, 6))
        // Five waits of about 5 s between six tries.
        XCTAssertNotEqual(nextStep(status: 503, attempt: busyAttempts - 1), .stop)
        XCTAssertEqual(nextStep(status: 503, attempt: busyAttempts), .stop)
    }

    func testTheLimitsAndDelaysCanBeChanged() {
        XCTAssertEqual(nextStep(status: nil, attempt: 1, maxNetworkAttempts: 1), .stop)
        XCTAssertEqual(nextStep(status: nil, attempt: 2, firstNetworkDelay: 0.01), .retryAfter(.network, 0.02))
        XCTAssertEqual(nextStep(status: 503, attempt: 2, maxBusyAttempts: 2), .stop)
    }
}
