// Kept in step with the Flutter SDK's test/mrz_key_test.dart.
import XCTest
@testable import VerifNer

// The ICAO 9303 specimens: no real document.
private let td3 = [
    "P<UTOERIKSSON<<ANNA<MARIA<<<<<<<<<<<<<<<<<<<",
    "L898902C36UTO7408122F1204159ZE184226B<<<<<10",
]
private let td1 = [
    "I<UTOD231458907<<<<<<<<<<<<<<<",
    "7408122F1204159UTO<<<<<<<<<<<6",
    "ERIKSSON<<ANNA<MARIA<<<<<<<<<<",
]

final class MrzKeyTests: XCTestCase {
    func testFromAPassportTD3() throws {
        XCTAssertEqual(
            try MrzKey.fromMrz(td3),
            try MrzKey(documentNumber: "L898902C3", dateOfBirth: "740812", dateOfExpiry: "120415")
        )
    }

    func testFromAnIDCardTD1() throws {
        XCTAssertEqual(
            try MrzKey.fromMrz(td1),
            try MrzKey(documentNumber: "D23145890", dateOfBirth: "740812", dateOfExpiry: "120415")
        )
    }

    func testFromAnIDCardWithALongDocumentNumber() throws {
        let k = try MrzKey.fromMrz([
            "I<UTO987654321<012345679<<<<<<",
            "9001011F3501014UTO<<<<<<<<<<<0",
            "SPECIMEN<<TEST<<<<<<<<<<<<<<<<",
        ])
        XCTAssertEqual(k.documentNumber, "98765432101234567")
    }

    func testOtherShapesAndDatesNotInYYMMDDAreRefused() {
        XCTAssertThrowsError(try MrzKey.fromMrz(["too short"])) {
            XCTAssertEqual($0 as? MrzKeyError, .unknownShape)
        }
        XCTAssertThrowsError(
            try MrzKey(documentNumber: "L898902C3", dateOfBirth: "1974-08-12", dateOfExpiry: "120415")
        ) {
            XCTAssertEqual($0 as? MrzKeyError, .invalidField("dateOfBirth"))
        }
    }

    func testNeverPrintsItsValues() throws {
        let key = try MrzKey.fromMrz(td3)
        for text in ["\(key)", String(reflecting: key), dumped(key)] {
            XCTAssertFalse(text.contains("L898902C3"), text)
        }
        let chip = ChipData(sod: "AQID", dg1: "BAU=")
        for text in ["\(chip)", String(reflecting: chip), dumped(chip)] {
            XCTAssertFalse(text.contains("AQID"), text)
        }
    }
}

private func dumped(_ value: Any) -> String {
    var s = ""
    dump(value, to: &s)
    return s
}
