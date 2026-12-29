// Kept identical to the iOS side of the React Native SDK
// (ios/nfc/VerifNerNfc.swift) and of the Flutter SDK
// (ios/Classes/nfc/VerifNerNfc.swift): the access string, the progress steps,
// the texts of the iOS sheet and the error codes.
import Foundation
import NFCPassportReader
import VerifNer

/// What the reader tells while it reads, in this package's terms.
enum SheetEvent: Sendable, Equatable {
    /// The sheet is up, waiting for the document.
    case waiting
    /// Opening the chip.
    case access
    /// Reading a file, 0 to 100.
    case reading(ChipReadStep, percent: Int)
    /// Read.
    case done
    /// Anything else (an error, active authentication): the library's text.
    case other

    /// NFCPassportReader's message as an event. EF.COM, read before the
    /// others, counts as DG1, as in the other SDKs.
    init(_ m: NFCViewDisplayMessage) {
        switch m {
        case .requestPresentPassport: self = .waiting
        case .authenticatingWithPassport: self = .access
        case let .readingDataGroupProgress(group, percent):
            switch group {
            case .SOD: self = .reading(.sod, percent: percent)
            case .DG2: self = .reading(.dg2, percent: percent)
            default: self = .reading(.dg1, percent: percent)
            }
        case .successfulRead: self = .done
        default: self = .other
        }
    }

    /// The progress it reports; nil for ``other``.
    var progress: ChipReadProgress? {
        switch self {
        case .waiting: ChipReadProgress(.waiting, 0)
        case .access: ChipReadProgress(.access, 0)
        case let .reading(step, percent): ChipReadProgress(step, Double(percent) / 100)
        case .done: ChipReadProgress(.done, 1)
        case .other: nil
        }
    }
}

/// The text on the iOS sheet; nil leaves the library's own (its error
/// texts, in English).
func sheetText(_ event: SheetEvent, _ lang: Lang) -> String? {
    let fr = lang == .fr
    switch event {
    case .waiting:
        return fr
            ? "Posez le haut de l’iPhone sur la page photo du passeport (ou au dos de la carte) et ne bougez plus."
            : "Hold the top of your iPhone on the passport photo page (or the back of the card) and keep still."
    case .access:
        return fr ? "Ouverture de la puce…" : "Opening the chip…"
    case let .reading(_, percent):
        let filled = max(0, min(10, percent / 10))
        return (fr ? "Lecture de la puce\n" : "Reading the chip\n")
            + String(repeating: "●", count: filled) + String(repeating: "○", count: 10 - filled)
    case .done:
        return fr ? "Puce lue." : "Chip read."
    case .other:
        return nil
    }
}

/// French when the device's first language is French, else English.
func deviceLang() -> Lang {
    Locale.preferredLanguages.first?.hasPrefix("fr") == true ? .fr : .en
}

/// The MRZ information the reader expects: each field followed by its check
/// digit, a document number under nine characters padded with fillers.
func accessString(_ key: MrzKey) -> String {
    let number = key.documentNumber
    let n = number.count < 9 ? number.padding(toLength: 9, withPad: "<", startingAt: 0) : number
    return n + checkDigit(n)
        + key.dateOfBirth + checkDigit(key.dateOfBirth)
        + key.dateOfExpiry + checkDigit(key.dateOfExpiry)
}

/// ICAO 9303 check digit: weights 7, 3, 1; `<` is 0, letters 10 to 35.
func checkDigit(_ s: String) -> String {
    let weights = [7, 3, 1]
    var sum = 0
    for (i, c) in s.enumerated() {
        let v: Int
        if let d = c.wholeNumberValue {
            v = d
        } else if c == "<" {
            v = 0
        } else {
            v = Int(c.asciiValue ?? 55) - 55
        }
        sum += v * weights[i % 3]
    }
    return String(sum % 10)
}

/// The ``ChipReadError`` code for NFCPassportReader's error.
func chipReadCode(_ error: NFCPassportReaderError) -> ChipReadError.Code {
    switch error {
    case .UserCanceled, .TimeOutError: .cancelled
    case .InvalidMRZKey: .accessDenied
    case .ConnectionError: .tagLost
    case .NFCNotSupported: .unavailable
    case .TagNotValid: .notADocumentChip
    default: .failed
    }
}

/// What a reading that threw `error` reports. A cancelled task is
/// ``ChipReadError/Code/cancelled`` whatever the library said.
func chipReadError(_ error: any Error, cancelled: Bool) -> ChipReadError {
    if cancelled || error is CancellationError {
        return ChipReadError(.cancelled, "The reading was cancelled")
    }
    if let e = error as? ChipReadError { return e }
    // The library's messages name a step or a status word, never what the
    // chip holds.
    if let e = error as? NFCPassportReaderError {
        return ChipReadError(chipReadCode(e), e.localizedDescription)
    }
    return ChipReadError(.failed, error.localizedDescription)
}
