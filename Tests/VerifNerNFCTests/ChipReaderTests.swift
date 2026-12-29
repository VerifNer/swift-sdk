// Kept in step with the Flutter SDK's test/chip_reader_test.dart and the
// « chip reader » tests of the React Native SDK's src/__tests__/nfc.test.ts:
// the native side is a fake driver here, since the simulator has no NFC.
import NFCPassportReader
import XCTest
@testable import VerifNer
@testable import VerifNerNFC

// The ICAO 9303 specimen: no real document.
private let key = try! MrzKey(documentNumber: "L898902C3", dateOfBirth: "740812", dateOfExpiry: "120415")

/// What NFCPassportReader would do, scripted.
// `@unchecked`: every field is only touched behind the lock.
private final class FakeDriver: ChipDriver, @unchecked Sendable {
    private let lock = NSLock()
    private let available: Bool
    private let events: [SheetEvent]
    private let answer: Result<RawChip, any Error>
    /// Waits for the task to be cancelled, as the iOS sheet would.
    private let hold: Bool
    private var _calls: [(accessKey: String, readPortrait: Bool)] = []
    private var _texts: [String?] = []
    private var _sheet: (@Sendable (SheetEvent) -> String?)?
    private var started: CheckedContinuation<Void, Never>?
    private var isStarted = false

    init(
        available: Bool = true,
        events: [SheetEvent] = [],
        answer: Result<RawChip, any Error> = .success(RawChip(sod: [1], dg1: [1], dg2: nil)),
        hold: Bool = false
    ) {
        self.available = available
        self.events = events
        self.answer = answer
        self.hold = hold
    }

    var isAvailable: Bool { available }
    var calls: [(accessKey: String, readPortrait: Bool)] { lock.withLock { _calls } }
    var texts: [String?] { lock.withLock { _texts } }
    /// The sheet callback of the last reading, to call it after it returned.
    var sheet: (@Sendable (SheetEvent) -> String?)? { lock.withLock { _sheet } }

    /// Returns once a reading has started.
    func waitForStart() async {
        await withCheckedContinuation { c in
            let now: Bool = lock.withLock {
                if isStarted { return true }
                started = c
                return false
            }
            if now { c.resume() }
        }
    }

    func read(
        accessKey: String,
        readPortrait: Bool,
        run: ChipRun,
        sheet: @escaping @Sendable (SheetEvent) -> String?
    ) async throws -> RawChip {
        let c: CheckedContinuation<Void, Never>? = lock.withLock {
            _calls.append((accessKey, readPortrait))
            _sheet = sheet
            isStarted = true
            defer { started = nil }
            return started
        }
        c?.resume()
        for e in events {
            let t = sheet(e)
            lock.withLock { _texts.append(t) }
        }
        if hold {
            // As the library does when its session is ended.
            try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, any Error>) in
                run.whenCancelled { c.resume(throwing: NFCPassportReaderError.UserCanceled) }
            }
        }
        return try answer.get()
    }
}

// `@unchecked`: only touched behind the lock.
private final class Seen: @unchecked Sendable {
    private let lock = NSLock()
    private var _all: [ChipReadProgress] = []
    var all: [ChipReadProgress] { lock.withLock { _all } }
    func add(_ p: ChipReadProgress) { lock.withLock { _all.append(p) } }
}

private func code(_ reader: NFCChipReader, readPortrait: Bool = true) async -> ChipReadError.Code? {
    do {
        _ = try await reader.read(key, readPortrait: readPortrait, onProgress: nil)
        return nil
    } catch let e as ChipReadError {
        return e.code
    } catch {
        return nil
    }
}

final class ChipReaderTests: XCTestCase {
    func testAvailabilityWhatThePhoneSays() {
        XCTAssertEqual(NFCChipReader(driver: FakeDriver(available: true)).availability, .ready)
        XCTAssertEqual(NFCChipReader(driver: FakeDriver(available: false)).availability, .unavailable)
        // The simulator has no NFC reader.
        XCTAssertEqual(NFCChipReader().availability, .unavailable)
        XCTAssertFalse(NFCChipReader.isAvailable)
    }

    func testAReadingSendsTheKeyAndReturnsTheFilesInBase64() async throws {
        let driver = FakeDriver(answer: .success(RawChip(sod: [1, 2, 3], dg1: [4, 5], dg2: [6])))
        let chip = try await NFCChipReader(driver: driver).read(key)
        XCTAssertEqual(driver.calls.count, 1)
        XCTAssertEqual(driver.calls.first?.accessKey, "L898902C3674081221204159")
        XCTAssertEqual(driver.calls.first?.readPortrait, true)
        XCTAssertEqual(chip.sod, "AQID")
        XCTAssertEqual(chip.dg1, "BAU=")
        XCTAssertEqual(chip.dg2, "Bg==")
        XCTAssertNil(chip.accessProtocol, "not reported on iOS")
        XCTAssertFalse("\(chip)".contains("AQID"), "never the files")
    }

    func testWithoutThePortrait() async throws {
        let driver = FakeDriver(answer: .success(RawChip(sod: [0], dg1: [0], dg2: [6])))
        let chip = try await NFCChipReader(driver: driver).read(key, readPortrait: false, onProgress: nil)
        XCTAssertEqual(driver.calls.first?.readPortrait, false)
        XCTAssertNil(chip.dg2)
        XCTAssertEqual(chip.json.keys.sorted(), ["dg1", "sod"])
    }

    func testReaderErrorsBecomeChipReadErrorsUnknownOnesAreFailed() async {
        let cases: [(NFCPassportReaderError, ChipReadError.Code)] = [
            (.UserCanceled, .cancelled),
            (.TimeOutError, .cancelled),
            (.InvalidMRZKey, .accessDenied),
            (.ConnectionError, .tagLost),
            (.NFCNotSupported, .unavailable),
            (.TagNotValid, .notADocumentChip),
            (.MoreThanOneTagFound, .failed),
            (.ResponseError("Security status not satisfied", 0x69, 0x82), .failed),
            (.Unknown(URLError(.unknown)), .failed),
        ]
        for (e, expected) in cases {
            let got = await code(NFCChipReader(driver: FakeDriver(answer: .failure(e))))
            XCTAssertEqual(got, expected, "\(e)")
            XCTAssertEqual(chipReadCode(e), expected)
        }
        struct Weird: Error {}
        let weird = await code(NFCChipReader(driver: FakeDriver(answer: .failure(Weird()))))
        XCTAssertEqual(weird, .failed)
        let noSod = await code(NFCChipReader(driver: FakeDriver(answer: .success(RawChip(sod: nil, dg1: [1], dg2: nil)))))
        XCTAssertEqual(noSod, .failed, "no EF.SOD")
        let unavailable = FakeDriver(available: false)
        let none = await code(NFCChipReader(driver: unavailable))
        XCTAssertEqual(none, .unavailable)
        XCTAssertTrue(unavailable.calls.isEmpty, "the driver is not asked")
    }

    func testProgressIsReportedWhileReadingThenNoMore() async throws {
        let driver = FakeDriver(events: [
            .waiting, .access, .reading(.sod, percent: 100), .reading(.dg2, percent: 50), .other, .done,
        ])
        let seen = Seen()
        _ = try await NFCChipReader(driver: driver, lang: .en).read(key) { p in seen.add(p) }
        XCTAssertEqual(seen.all, [
            ChipReadProgress(.waiting, 0),
            ChipReadProgress(.access, 0),
            ChipReadProgress(.sod, 1),
            ChipReadProgress(.dg2, 0.5),
            ChipReadProgress(.done, 1),
        ])
        XCTAssertEqual(driver.texts, [
            "Hold the top of your iPhone on the passport photo page (or the back of the card) and keep still.",
            "Opening the chip…",
            "Reading the chip\n●●●●●●●●●●",
            "Reading the chip\n●●●●●○○○○○",
            nil,
            "Chip read.",
        ])
        _ = driver.sheet?(.done)
        XCTAssertEqual(seen.all.count, 5, "nothing after the reading returned")
    }

    func testCancellingTheTaskEndsTheReading() async throws {
        let driver = FakeDriver(hold: true)
        let reader = NFCChipReader(driver: driver)
        let task = Task { await code(reader) }
        await driver.waitForStart()
        task.cancel()
        let got = await task.value
        XCTAssertEqual(got, .cancelled)
        // The reading is over: another may start.
        let next = await code(NFCChipReader(driver: FakeDriver()))
        XCTAssertNil(next)
    }

    func testACancelledTaskDoesNotStartAReading() async {
        let driver = FakeDriver()
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return await code(NFCChipReader(driver: driver))
        }
        let got = await task.value
        XCTAssertEqual(got, .cancelled)
        XCTAssertTrue(driver.calls.isEmpty)
    }

    func testOneReadingAtATime() async {
        let first = FakeDriver(hold: true)
        let task = Task { await code(NFCChipReader(driver: first)) }
        await first.waitForStart()
        let second = await code(NFCChipReader(driver: FakeDriver()))
        XCTAssertEqual(second, .busy)
        task.cancel()
        let got = await task.value
        XCTAssertEqual(got, .cancelled)
    }

    func testACancellationRunsTheHandlerOnce() {
        let run = ChipRun()
        let ran = Counter()
        run.whenCancelled { ran.add() }
        XCTAssertEqual(ran.value, 0)
        run.cancel()
        run.cancel()
        XCTAssertTrue(run.isCancelled)
        XCTAssertEqual(ran.value, 1)
        // A handler given after the cancellation runs at once.
        run.whenCancelled { ran.add() }
        XCTAssertEqual(ran.value, 2)
    }
}

// `@unchecked`: only touched behind the lock.
private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var n = 0
    var value: Int { lock.withLock { n } }
    func add() { lock.withLock { n += 1 } }
}

final class SheetTests: XCTestCase {
    func testTheAccessStringIsEachFieldWithItsCheckDigit() throws {
        // As in the specimen's MRZ: L898902C3 6, 740812 2, 120415 9.
        XCTAssertEqual(accessString(key), "L898902C3674081221204159")
        let short = try MrzKey(documentNumber: "AB12", dateOfBirth: "740812", dateOfExpiry: "120415")
        XCTAssertEqual(accessString(short), "AB12<<<<<8" + "7408122" + "1204159")
        XCTAssertEqual(checkDigit("D23145890"), "7")
    }

    func testTheLibrarysMessagesAsSteps() {
        XCTAssertEqual(SheetEvent(.requestPresentPassport), .waiting)
        XCTAssertEqual(SheetEvent(.authenticatingWithPassport(40)), .access)
        XCTAssertEqual(SheetEvent(.readingDataGroupProgress(.COM, 30)), .reading(.dg1, percent: 30))
        XCTAssertEqual(SheetEvent(.readingDataGroupProgress(.SOD, 30)), .reading(.sod, percent: 30))
        XCTAssertEqual(SheetEvent(.readingDataGroupProgress(.DG1, 30)), .reading(.dg1, percent: 30))
        XCTAssertEqual(SheetEvent(.readingDataGroupProgress(.DG2, 30)), .reading(.dg2, percent: 30))
        XCTAssertEqual(SheetEvent(.successfulRead), .done)
        XCTAssertEqual(SheetEvent(.error(.ConnectionError)), .other)
        XCTAssertEqual(SheetEvent(.activeAuthentication), .other)
        XCTAssertNil(SheetEvent.other.progress)
    }

    func testTheSheetInFrenchAndEnglish() {
        XCTAssertEqual(
            sheetText(.waiting, .fr),
            "Posez le haut de l’iPhone sur la page photo du passeport (ou au dos de la carte) et ne bougez plus."
        )
        XCTAssertEqual(sheetText(.access, .fr), "Ouverture de la puce…")
        XCTAssertEqual(sheetText(.reading(.dg2, percent: 0), .fr), "Lecture de la puce\n○○○○○○○○○○")
        XCTAssertEqual(sheetText(.reading(.dg2, percent: 39), .fr), "Lecture de la puce\n●●●○○○○○○○")
        XCTAssertEqual(sheetText(.reading(.dg2, percent: 140), .en), "Reading the chip\n●●●●●●●●●●")
        XCTAssertEqual(sheetText(.done, .fr), "Puce lue.")
        XCTAssertNil(sheetText(.other, .fr), "the library's own text")
    }

    /// NFCPassportReader has no call to stop a reading; a cancelled task
    /// finds its session by this name (`SessionHandle`). A version that
    /// renames it fails here.
    func testTheReaderStillKeepsItsSession() {
        let reader = PassportReader()
        XCTAssertTrue(Mirror(reflecting: reader).children.contains { $0.label == "readerSession" })
        XCTAssertNil(SessionHandle.session(of: reader), "none before a reading")
    }
}
