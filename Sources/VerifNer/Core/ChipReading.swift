// Kept identical to the React Native SDK (src/nfc/reader.ts, and the helpers
// of src/ui/ChipStep.tsx) and the Flutter SDK (lib/src/nfc/chip_reader.dart,
// and the helpers of lib/src/ui/chip_step.dart).
//
// The seam between the flow and a chip reader. The reader itself is in the
// separate product `VerifNerNFC` (`NFCChipReader`), so an app that does not
// add it gets no NFC code: this target only knows the shape of a reading.
// The phone decides nothing: a reading hands back the raw files for the API
// to authenticate. The paper Nigerien CNI has no chip.

/// Which part of a reading is in progress.
public enum ChipReadStep: String, Sendable, Equatable, CaseIterable {
    /// Waiting for the document.
    case waiting
    /// Opening the chip with the MRZ key.
    case access
    /// Reading EF.SOD.
    case sod
    /// Reading EF.DG1.
    case dg1
    /// Reading EF.DG2, the portrait.
    case dg2
    /// Read.
    case done
}

/// How far a reading has got.
public struct ChipReadProgress: Sendable, Equatable {
    /// The step in progress.
    public let step: ChipReadStep
    /// 0 to 1 within ``step``.
    public let fraction: Double

    /// How far a reading has got.
    public init(_ step: ChipReadStep, _ fraction: Double) {
        self.step = step
        self.fraction = fraction
    }
}

/// A reading that stopped.
public struct ChipReadError: Error, Sendable, Equatable, CustomStringConvertible {
    /// Why a reading stopped, the same names as the other SDKs.
    public enum Code: String, Sendable, Equatable, CaseIterable {
        /// The phone moved: worth another try.
        case tagLost
        /// The chip refused the MRZ key: a misread or mistyped number or date.
        case accessDenied
        /// A bank or transit card, not a travel document.
        case notADocumentChip
        /// The person closed the reading, the task was cancelled, or the iOS
        /// sheet timed out.
        case cancelled
        /// No NFC reader on this phone.
        case unavailable
        /// Another reading is in progress.
        case busy
        /// Anything else.
        case failed
    }

    /// Why.
    public let code: Code
    /// For logs, in English; never shown to the person as is, and never
    /// what the chip holds.
    public let message: String

    /// A reading that stopped.
    public init(_ code: Code, _ message: String) {
        self.code = code
        self.message = message
    }

    public var description: String { "ChipReadError(\(code.rawValue)): \(message)" }
}

/// A chip reader: `NFCChipReader` in the `VerifNerNFC` product, or a fake in
/// tests.
public protocol ChipReading: Sendable {
    /// Whether this phone can read a chip now. iOS has no NFC switch, so
    /// never ``NfcState/disabled`` there.
    var availability: NfcState { get }

    /// Waits for the document, opens its chip with `key` (PACE when the chip
    /// offers it, else BAC) and reads EF.SOD, EF.DG1 and, with
    /// `readPortrait`, EF.DG2, the portrait (15 to 30 KB, a few seconds
    /// more), so the selfie is compared with the portrait the issuing state
    /// signed. Throws a ``ChipReadError``; cancelling the task ends the
    /// reading with ``ChipReadError/Code/cancelled``. `onProgress` is called
    /// from any thread, and never after this returns.
    func read(
        _ key: MrzKey,
        readPortrait: Bool,
        onProgress: (@Sendable (ChipReadProgress) -> Void)?
    ) async throws -> ChipData
}

extension ChipReading {
    /// Reads the chip with its portrait.
    public func read(
        _ key: MrzKey,
        onProgress: (@Sendable (ChipReadProgress) -> Void)? = nil
    ) async throws -> ChipData {
        try await read(key, readPortrait: true, onProgress: onProgress)
    }
}

// MARK: - The chip step's helpers

/// How far a reading is, 0 to 1: the portrait (DG2) is nearly all of it.
func chipProgress(_ p: ChipReadProgress?) -> Double {
    guard let p else { return 0 }
    let f = max(0, min(1, p.fraction))
    switch p.step {
    case .waiting: return 0
    case .access: return 0.05 * f
    case .sod: return 0.05 + 0.1 * f
    case .dg1: return 0.15 + 0.05 * f
    case .dg2: return 0.2 + 0.8 * f
    case .done: return 1
    }
}

/// What to tell the person after a failed reading, and whether the key is in
/// doubt.
struct ChipFailure: Sendable, Equatable {
    /// The note under the button; nil when the person closed the reading.
    let text: Copy?
    /// The key goes back to the form.
    let askKey: Bool
}

/// What to tell the person after a reading that stopped with `code`.
func chipFailure(_ code: ChipReadError.Code) -> ChipFailure {
    switch code {
    case .cancelled: ChipFailure(text: nil, askKey: false)
    case .accessDenied: ChipFailure(text: .chipDenied, askKey: true)
    case .tagLost: ChipFailure(text: .chipLost, askKey: false)
    case .notADocumentChip: ChipFailure(text: .chipNotDoc, askKey: false)
    default: ChipFailure(text: .chipFailed, askKey: false)
    }
}
