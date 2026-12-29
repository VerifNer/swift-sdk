// Kept in step with the helpers' tests of the React Native SDK's
// src/__tests__/nfc.test.ts (« chip step ») and the Flutter SDK's
// test/chip_step_test.dart (« helpers », and « widget » through the step's
// model and, where it decides without a screen, the view itself).
import SwiftUI
import UIKit
import XCTest
@testable import VerifNer

// The ICAO 9303 specimen: no real document.
private let key = try! MrzKey(documentNumber: "L898902C3", dateOfBirth: "740812", dateOfExpiry: "120415")

/// A reader that answers what it is told, as the flow will see one.
private struct FakeReader: ChipReading {
    let availability: NfcState
    let answer: Result<ChipData, ChipReadError>

    init(availability: NfcState, answer: Result<ChipData, ChipReadError> = .failure(ChipReadError(.failed, "x"))) {
        self.availability = availability
        self.answer = answer
    }

    func read(
        _ key: MrzKey,
        readPortrait: Bool,
        onProgress: (@Sendable (ChipReadProgress) -> Void)?
    ) async throws -> ChipData {
        onProgress?(ChipReadProgress(readPortrait ? .dg2 : .dg1, 1))
        return try answer.get()
    }
}

/// The settings the step opens; iOS has no NFC switch.
@MainActor
private final class Links: SystemLinks {
    var nfc = 0
    var app = 0

    func openAppSettings() async -> Bool {
        app += 1
        return true
    }

    func openNfcSettings() async -> Bool {
        nfc += 1
        return false
    }

    func openUrl(_ url: String) async -> Bool { true }
}

/// What the step handed back.
@MainActor
private final class Events {
    var list: [String] = []
}

@MainActor
private func step(
    required: Bool,
    reader: FakeReader,
    found: MrzKey? = nil,
    events: Events
) -> ChipStepModel {
    let m = ChipStepModel(
        required: required,
        photo: ImageFile(url: URL(fileURLWithPath: "/shot.jpg")),
        reader: reader,
        findKey: { _ in found }
    )
    m.onDone = { events.list.append("done \($0.dg1)") }
    m.onSkip = { events.list.append("skip") }
    return m
}

@MainActor
/// Turns until `condition` holds: the first window on a cold simulator can
/// take many seconds to come up.
private func waitUntil(_ what: String, _ condition: () -> Bool) async throws {
    let end = Date().addingTimeInterval(60)
    while !condition() {
        if Date() > end {
            XCTFail("timed out waiting for \(what)")
            return
        }
        try await Task.sleep(nanoseconds: 5_000_000)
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

    // MARK: The step (Flutter's « widget » group)

    @MainActor
    func testOptionalAndNoReaderSkippedWithoutAWord() async throws {
        let events = Events()
        let view = ChipStep(
            share: 60, photo: nil, passport: true, required: false,
            reader: FakeReader(availability: .unavailable),
            findKey: { _ in nil },
            onDone: { _ in events.list.append("done") },
            onSkip: { events.list.append("skip") }
        )
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = UIHostingController(rootView: view)
        window.isHidden = false
        defer { window.isHidden = true }
        try await waitUntil("the skip") { !events.list.isEmpty }
        XCTAssertEqual(events.list, ["skip"])
    }

    @MainActor
    func testRequiredAndNoReaderSaysSoAndOnlyLetsGo() {
        let events = Events()
        let m = step(required: true, reader: FakeReader(availability: .unavailable), events: events)
        m.appear()
        XCTAssertEqual(m.state.phase, .blocked)
        XCTAssertFalse(m.state.optional, "no way to go on without the chip")
        XCTAssertEqual(events.list, [])
    }

    @MainActor
    func testNfcOffAWayToTheSettings() async throws {
        let events = Events()
        let links = Links()
        let m = step(required: false, reader: FakeReader(availability: .disabled), events: events)
        m.appear()
        XCTAssertEqual(m.state.phase, .enable)
        m.openSettings(links)
        try await waitUntil("the settings") { links.app == 1 }
        XCTAssertEqual(links.nfc, 1, "the NFC settings first")
        XCTAssertEqual(links.app, 1, "iOS has none: the app's page")
        m.resumed()
        XCTAssertEqual(m.state.phase, .enable, "still off on return")
    }

    @MainActor
    func testTheKeyReadFromThePhotoThenTheChip() async throws {
        let events = Events()
        let reader = FakeReader(availability: .ready, answer: .success(ChipData(sod: "AQID", dg1: "BAU=")))
        let m = step(required: false, reader: reader, found: key, events: events)
        m.appear()
        XCTAssertEqual(m.state.phase, .finding)
        try await waitUntil("the key") { m.state.phase == .ready }
        XCTAssertEqual([m.number, m.birth, m.expiry], ["L898902C3", "740812", "120415"], "the form is filled in")
        XCTAssertEqual(m.state.startLabel, .chipStart)
        m.read()
        XCTAssertEqual(m.state.phase, .reading)
        XCTAssertTrue(m.state.waiting)
        try await waitUntil("the chip") { !events.list.isEmpty }
        XCTAssertEqual(events.list, ["done BAU="])
    }

    @MainActor
    func testARefusedKeyGoesBackToTheFormWithWhy() async throws {
        let events = Events()
        let reader = FakeReader(availability: .ready, answer: .failure(ChipReadError(.accessDenied, "x")))
        let m = step(required: false, reader: reader, found: key, events: events)
        m.appear()
        try await waitUntil("the key") { m.state.phase == .ready }
        m.read()
        try await waitUntil("the form") { m.state.phase == .form }
        XCTAssertEqual(m.state.note, .chipDenied)
        XCTAssertEqual(m.state.fails, 1)
    }

    @MainActor
    func testNoKeyInThePhotoTheFormRefusesABadDate() async throws {
        let events = Events()
        let m = step(required: false, reader: FakeReader(availability: .ready), events: events)
        m.appear()
        try await waitUntil("the form") { m.state.phase == .form }
        m.submit()
        XCTAssertEqual(m.state.note, .chipKeyBad)
        XCTAssertEqual(m.state.phase, .form)
        m.number = " l898902c3 "
        m.birth = "740812"
        m.expiry = "120415"
        m.submit()
        XCTAssertNil(m.state.note)
        XCTAssertEqual(m.state.phase, .ready)
        XCTAssertEqual(m.state.key, key, "trimmed and in capitals")
    }

    @MainActor
    func testThreeFailuresOfferToGoOnWithoutTheChip() async throws {
        let events = Events()
        let reader = FakeReader(availability: .ready, answer: .failure(ChipReadError(.tagLost, "x")))
        let m = step(required: false, reader: reader, found: key, events: events)
        m.appear()
        try await waitUntil("the key") { m.state.phase == .ready }
        for i in 1...3 {
            m.read()
            try await waitUntil("failure \(i)") { m.state.phase == .ready && m.state.fails == i }
        }
        XCTAssertEqual(m.state.note, .chipGiveUp)
        XCTAssertTrue(m.state.giveUp)
        XCTAssertEqual(m.state.startLabel, .retry)
    }

    // MARK: The step's decisions

    func testAClosedReadingIsNotAFailure() {
        var s = ChipStepState(required: false)
        XCTAssertEqual(s.checked(.ready), .findKey)
        s.found(key)
        XCTAssertNotNil(s.startReading())
        XCTAssertEqual(s.failed(.cancelled), .stay)
        XCTAssertEqual(s.fails, 0)
        XCTAssertNil(s.note)
        XCTAssertEqual(s.phase, .ready)
        XCTAssertEqual(s.startLabel, .chipStart)
    }

    func testARequiredChipNeverOffersToGoOnWithoutIt() {
        var s = ChipStepState(required: true)
        _ = s.checked(.ready)
        s.found(key)
        for _ in 0..<3 {
            _ = s.startReading()
            _ = s.failed(.failed)
        }
        XCTAssertEqual(s.note, .chipGiveUpRequired)
        XCTAssertFalse(s.giveUp)
        // The phone lost its reader while reading: the dead end, not a skip.
        _ = s.startReading()
        XCTAssertEqual(s.failed(.unavailable), .stay)
        XCTAssertEqual(s.phase, .blocked)
    }

    func testAnOptionalChipGoesOnWhenTheReaderIsGone() {
        var s = ChipStepState(required: false)
        _ = s.checked(.ready)
        s.found(key)
        _ = s.startReading()
        XCTAssertEqual(s.failed(.unavailable), .skip)
    }

    func testTheKeyIsAskedForOnceAndOneReadingAtATime() {
        var s = ChipStepState(required: false)
        XCTAssertEqual(s.checked(.ready), .findKey)
        XCTAssertEqual(s.checked(.ready), .stay, "already asked")
        XCTAssertNil(s.startReading(), "no key yet")
        s.found(nil)
        XCTAssertEqual(s.phase, .form)
        s.found(key)
        XCTAssertNotNil(s.startReading())
        XCTAssertNil(s.startReading(), "one reading at a time")
        s.progressed(ChipReadProgress(.dg2, 0.5))
        XCTAssertFalse(s.waiting)
        XCTAssertEqual(chipProgress(s.progress), 0.6, accuracy: 1e-9)
        _ = s.failed(.tagLost)
        s.progressed(ChipReadProgress(.dg2, 1))
        XCTAssertEqual(s.progress, ChipReadProgress(.dg2, 0.5), "no progress once stopped")
    }

    func testTheFirstScreenFollowsThePolicyAndThePhone() {
        var off = ChipStepState(required: false)
        XCTAssertEqual(off.checked(.unavailable), .skip)
        var blocked = ChipStepState(required: true)
        XCTAssertEqual(blocked.checked(.unavailable), .stay)
        XCTAssertEqual(blocked.phase, .blocked)
        var enable = ChipStepState(required: true)
        XCTAssertEqual(enable.checked(.disabled), .stay)
        XCTAssertEqual(enable.phase, .enable)
    }
}
