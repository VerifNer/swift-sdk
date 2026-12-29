// Kept in step with the helpers' tests of the React Native SDK's
// src/__tests__/nfc.test.ts (« chip step ») and the Flutter SDK's
// test/chip_step_test.dart (« helpers »).
import XCTest
@testable import VerifNer

// The ICAO 9303 specimen: no real document.
private let key = try! MrzKey(documentNumber: "L898902C3", dateOfBirth: "740812", dateOfExpiry: "120415")

/// A reader that answers what it is told, as the flow will see one.
private struct FakeReader: ChipReading {
    let availability: NfcState
    let answer: Result<ChipData, ChipReadError>

    func read(
        _ key: MrzKey,
        readPortrait: Bool,
        onProgress: (@Sendable (ChipReadProgress) -> Void)?
    ) async throws -> ChipData {
        onProgress?(ChipReadProgress(readPortrait ? .dg2 : .dg1, 1))
        return try answer.get()
    }
}

private final class Seen: @unchecked Sendable {
    // `@unchecked`: only the test's own task touches it, one call at a time.
    var steps: [ChipReadStep] = []
}

final class ChipStepTests: XCTestCase {
    func testProgressIsMostlyThePortraitAndOnlyMovesForward() {
        let steps = [
            chipProgress(nil),
            chipProgress(ChipReadProgress(.waiting, 0)),
            chipProgress(ChipReadProgress(.access, 1)),
            chipProgress(ChipReadProgress(.sod, 1)),
            chipProgress(ChipReadProgress(.dg1, 1)),
            chipProgress(ChipReadProgress(.dg2, 0.5)),
            chipProgress(ChipReadProgress(.done, 1)),
        ]
        XCTAssertEqual(steps, steps.sorted())
        XCTAssertEqual(steps.first, 0)
        XCTAssertEqual(steps.last, 1)
        XCTAssertEqual(steps[5], 0.6, accuracy: 1e-9)
        XCTAssertEqual(chipProgress(ChipReadProgress(.dg2, 7)), 1, "a fraction past 1 is clamped")
    }

    func testOnlyARefusedKeySendsThePersonBackToTheForm() {
        XCTAssertEqual(chipFailure(.accessDenied), ChipFailure(text: .chipDenied, askKey: true))
        XCTAssertEqual(chipFailure(.tagLost), ChipFailure(text: .chipLost, askKey: false))
        XCTAssertEqual(chipFailure(.cancelled), ChipFailure(text: nil, askKey: false))
        XCTAssertEqual(chipFailure(.notADocumentChip).text, .chipNotDoc)
        XCTAssertEqual(chipFailure(.failed).text, .chipFailed)
        for code in ChipReadError.Code.allCases where code != .accessDenied {
            XCTAssertFalse(chipFailure(code).askKey, code.rawValue)
        }
    }

    func testTheErrorCodesAreTheOtherSDKsNames() {
        XCTAssertEqual(ChipReadError.Code.allCases.map(\.rawValue), [
            "tagLost", "accessDenied", "notADocumentChip", "cancelled", "unavailable", "busy", "failed",
        ])
        XCTAssertEqual(ChipReadStep.allCases.map(\.rawValue), ["waiting", "access", "sod", "dg1", "dg2", "done"])
        XCTAssertEqual(
            "\(ChipReadError(.tagLost, "Tag connection lost"))",
            "ChipReadError(tagLost): Tag connection lost"
        )
    }

    func testAReaderReadsThePortraitByDefault() async throws {
        let chip = ChipData(sod: "AQID", dg1: "BAU=")
        let reader = FakeReader(availability: .ready, answer: .success(chip))
        let seen = Seen()
        let got = try await reader.read(key) { p in seen.steps.append(p.step) }
        XCTAssertEqual(got, chip)
        XCTAssertEqual(seen.steps, [.dg2])
        _ = try await reader.read(key, readPortrait: false) { p in seen.steps.append(p.step) }
        XCTAssertEqual(seen.steps, [.dg2, .dg1])
    }

    func testAReaderThrowsAChipReadError() async {
        let reader = FakeReader(availability: .unavailable, answer: .failure(ChipReadError(.unavailable, "x")))
        XCTAssertEqual(reader.availability, .unavailable)
        do {
            _ = try await reader.read(key)
            XCTFail("expected an error")
        } catch let e as ChipReadError {
            XCTAssertEqual(e.code, .unavailable)
        } catch {
            XCTFail("unexpected \(error)")
        }
    }
}
