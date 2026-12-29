// Kept identical to the React Native SDK (src/nfc/reader.ts, and
// ios/nfc/VerifNerNfc.swift for the iOS side) and the Flutter SDK
// (lib/src/nfc/chip_reader.dart, and ios/Classes/nfc/VerifNerNfc.swift): the
// same steps, error codes and sheet texts. What those SDKs split between
// their language and a native module is one Swift type here.
//
// Never logs, prints or puts in an error message the key or the files.
import Foundation
import VerifNer

/// The NFC chip reader, on NFCPassportReader and CoreNFC. iOS shows its own
/// sheet; the person holds the top of the iPhone on the document. The app
/// needs the NFC capability and two `Info.plist` entries: see docs/nfc.md.
///
/// ```swift
/// let reader = NFCChipReader()
/// if reader.availability == .ready {
///     let chip = try await reader.read(key) { p in … }
/// }
/// ```
public struct NFCChipReader: ChipReading {
    private let driver: any ChipDriver
    private let lang: Lang?

    /// The reader. `lang` is the language of the iOS sheet; nil follows the
    /// device's (French when its first language is French, else English).
    public init(lang: Lang? = nil) {
        self.init(driver: PassportDriver(), lang: lang)
    }

    /// A reader on another driver, for the tests.
    init(driver: any ChipDriver, lang: Lang? = nil) {
        self.driver = driver
        self.lang = lang
    }

    /// Whether this device can read NFC tags at all (an iPhone 7 or later;
    /// never an iPad or the simulator).
    public static var isAvailable: Bool { PassportDriver().isAvailable }

    /// ``NfcState/ready`` or ``NfcState/unavailable``: iOS has no NFC switch.
    public var availability: NfcState {
        driver.isAvailable ? .ready : .unavailable
    }

    public func read(
        _ key: MrzKey,
        readPortrait: Bool,
        onProgress: (@Sendable (ChipReadProgress) -> Void)?
    ) async throws -> ChipData {
        guard driver.isAvailable else {
            throw ChipReadError(.unavailable, "This device cannot read NFC tags")
        }
        guard !Task.isCancelled else {
            throw ChipReadError(.cancelled, "The reading was cancelled")
        }
        // One NFC session at a time in an app.
        guard readings.enter() else {
            throw ChipReadError(.busy, "A reading is already in progress")
        }
        defer { readings.leave() }
        let relay = ProgressRelay(onProgress)
        defer { relay.close() }
        let run = ChipRun()
        let lang = self.lang ?? deviceLang()
        let raw: RawChip
        do {
            raw = try await withTaskCancellationHandler {
                try await driver.read(accessKey: accessString(key), readPortrait: readPortrait, run: run) { event in
                    if let p = event.progress { relay.send(p) }
                    return sheetText(event, lang)
                }
            } onCancel: {
                run.cancel()
            }
        } catch {
            throw chipReadError(error, cancelled: Task.isCancelled)
        }
        guard let sod = raw.sod, let dg1 = raw.dg1 else {
            throw ChipReadError(.failed, "The chip did not return EF.SOD and EF.DG1")
        }
        return ChipData(
            sod: Data(sod).base64EncodedString(),
            dg1: Data(dg1).base64EncodedString(),
            dg2: readPortrait ? raw.dg2.map { Data($0).base64EncodedString() } : nil
        )
    }
}

// MARK: - What the reader is built on

/// What the chip gave, untouched.
struct RawChip: Sendable {
    let sod: [UInt8]?
    let dg1: [UInt8]?
    let dg2: [UInt8]?
}

/// One reading on the chip: NFCPassportReader on a phone
/// (``PassportDriver``), a fake in the tests.
protocol ChipDriver: Sendable {
    /// Whether the device reads NFC tags.
    var isAvailable: Bool { get }

    /// Reads the chip opened with `accessKey`. `sheet` is told each step and
    /// answers the text for the iOS sheet (nil: the library's own). Ends the
    /// reading when `run` is cancelled. Throws NFCPassportReader's errors.
    func read(
        accessKey: String,
        readPortrait: Bool,
        run: ChipRun,
        sheet: @escaping @Sendable (SheetEvent) -> String?
    ) async throws -> RawChip
}

/// A reading's cancellation, told to whoever can end the session.
// `@unchecked`: `cancelled` and `handler` are only touched behind the lock.
final class ChipRun: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    private var handler: (@Sendable () -> Void)?

    /// Whether the reading was cancelled.
    var isCancelled: Bool { lock.withLock { cancelled } }

    /// Cancels the reading: runs the handler once, if there is one yet.
    func cancel() {
        let h: (@Sendable () -> Void)? = lock.withLock {
            if cancelled { return nil }
            cancelled = true
            return handler
        }
        h?()
    }

    /// `handler` ends the session when the reading is cancelled; it runs at
    /// once when it already is.
    func whenCancelled(_ handler: @escaping @Sendable () -> Void) {
        let now: Bool = lock.withLock {
            if cancelled { return true }
            self.handler = handler
            return false
        }
        if now { handler() }
    }
}

/// Hands progress to the caller until the reading returns, never after.
// `@unchecked`: `onProgress` is only touched behind the lock, and is called
// holding it, so `close()` returning means no call is running or to come.
private final class ProgressRelay: @unchecked Sendable {
    private let lock = NSLock()
    private var onProgress: (@Sendable (ChipReadProgress) -> Void)?

    init(_ onProgress: (@Sendable (ChipReadProgress) -> Void)?) {
        self.onProgress = onProgress
    }

    func send(_ p: ChipReadProgress) {
        lock.withLock { onProgress?(p) }
    }

    func close() {
        lock.withLock { onProgress = nil }
    }
}

/// Whether a reading is running in this app.
// `@unchecked`: `busy` is only touched behind the lock.
final class Readings: @unchecked Sendable {
    private let lock = NSLock()
    private var busy = false

    /// False when a reading is already running.
    func enter() -> Bool {
        lock.withLock {
            if busy { return false }
            busy = true
            return true
        }
    }

    func leave() {
        lock.withLock { busy = false }
    }
}

/// The app's readings: CoreNFC runs one session at a time.
let readings = Readings()
