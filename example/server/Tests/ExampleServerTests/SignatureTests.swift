// The Flutter example's server/test/signature_test.dart, with the same cases.
import ExampleServer
import Foundation
import XCTest

final class SignatureTests: XCTestCase {
    let secret = "whsec_example"
    let body = Data(#"{"id":"evt_example","type":"verification.completed"}"#.utf8)
    let now = Date(timeIntervalSince1970: 1_798_459_200) // 2026-12-28T12:00:00Z
    var t: Int { Int(now.timeIntervalSince1970) }

    func testASignatureMadeWithTheSecretPasses() {
        let header = "t=\(t),v1=\(sign(secret, t, body))"
        XCTAssertTrue(signatureOk(header, body, secret, now: now))
        XCTAssertTrue(signatureOk(" t=\(t) , v1=\(sign(secret, t, body)) ", body, secret, now: now),
                      "spaces around the parts")
    }

    func testAnotherBodyAnotherSecretOrNoSecretFails() {
        let header = "t=\(t),v1=\(sign(secret, t, body))"
        XCTAssertFalse(signatureOk(header, body + Data(" ".utf8), secret, now: now))
        XCTAssertFalse(signatureOk(header, body, "whsec_other", now: now))
        XCTAssertFalse(signatureOk(header, body, nil, now: now))
        XCTAssertFalse(signatureOk(nil, body, secret, now: now))
    }

    func testAnOldOrFutureSignatureFails() {
        for s in [-301, 301] {
            let at = t + s
            XCTAssertFalse(signatureOk("t=\(at),v1=\(sign(secret, at, body))", body, secret, now: now))
        }
        let ok = t - 300
        XCTAssertTrue(signatureOk("t=\(ok),v1=\(sign(secret, ok, body))", body, secret, now: now),
                      "the edge of the tolerance")
    }

    func testAMalformedHeaderFails() {
        for h in ["", "v1=abc", "t=abc,v1=abc", "t=\(t)", "t=\(t),v1="] {
            XCTAssertFalse(signatureOk(h, body, secret, now: now), h)
        }
    }

    /// The HMAC itself, against a value computed elsewhere
    /// (`printf '1798459200.{}' | openssl dgst -sha256 -hmac whsec_example`).
    func testTheHmacIsTheStandardOne() {
        XCTAssertEqual(sign(secret, t, Data("{}".utf8)), "cf76ac4eb2da1d1dbc720b5859603d66c0817871c97b2e3918de97ff88f9eedf")
    }
}
