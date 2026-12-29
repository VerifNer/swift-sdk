// Kept identical to the iOS side of the React Native SDK
// (ios/nfc/VerifNerNfc.swift) and of the Flutter SDK
// (ios/Classes/nfc/VerifNerNfc.swift): the same NFCPassportReader call (EF.COM,
// EF.SOD, DG1 and DG2 asked for by name, PACE first then BAC, no Chip
// Authentication), the files returned untouched.
import CoreNFC
import Foundation
// NFCPassportReader predates strict concurrency: `PassportReader`, its model
// and its messages are not `Sendable`. They stay inside `read`, on the task
// that called it, apart from the session handed to `SessionHandle`.
@preconcurrency import NFCPassportReader

/// The reading on NFCPassportReader and CoreNFC.
struct PassportDriver: ChipDriver {
    var isAvailable: Bool { NFCTagReaderSession.readingAvailable }

    func read(
        accessKey: String,
        readPortrait: Bool,
        run: ChipRun,
        sheet: @escaping @Sendable (SheetEvent) -> String?
    ) async throws -> RawChip {
        let reader = PassportReader()
        let model = try await reader.readPassport(
            mrzKey: accessKey,
            tags: readPortrait ? [.COM, .SOD, .DG1, .DG2] : [.COM, .SOD, .DG1],
            skipSecureElements: true,
            // Chip Authentication would only prove anything to the phone; the
            // server does not see it.
            skipCA: true,
            skipPACE: false,
            customDisplayMessage: { [weak reader] message in
                // The first message comes right after the reader made its
                // session, on the same thread, before it begins: the moment
                // to learn how to end it.
                if case .requestPresentPassport = message, let reader, let session = SessionHandle(reader) {
                    run.whenCancelled { session.invalidate() }
                }
                return sheet(SheetEvent(message))
            }
        )
        return RawChip(
            sod: model.getDataGroup(.SOD)?.data,
            dg1: model.getDataGroup(.DG1)?.data,
            dg2: readPortrait ? model.getDataGroup(.DG2)?.data : nil
        )
    }
}

/// The reader's CoreNFC session, so a cancelled task can end it.
///
/// NFCPassportReader 2.x has no call to stop a reading: the session is its
/// private `readerSession`, found here by reflection. When a version renames
/// it, `SessionHandle` is nil and a cancelled task waits for the person to
/// close the sheet or for its timeout; `testTheReaderStillKeepsItsSession`
/// catches that before a release.
// `@unchecked`: the session is only used to call `invalidate()`, which CoreNFC
// accepts from any thread, and calling it again on an ended session does
// nothing.
final class SessionHandle: @unchecked Sendable {
    private let session: NFCTagReaderSession

    init?(_ reader: PassportReader) {
        guard let session = Self.session(of: reader) else { return nil }
        self.session = session
    }

    /// The reader's session, if it has one now.
    static func session(of reader: PassportReader) -> NFCTagReaderSession? {
        for child in Mirror(reflecting: reader).children where child.label == "readerSession" {
            return child.value as? NFCTagReaderSession
        }
        return nil
    }

    /// Ends the session, and again half a second later: a session cancelled
    /// in the instant between its making and its `begin()` would start
    /// anyway. The library then ends the reading with `UserCanceled`.
    func invalidate() {
        session.invalidate()
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.5) { self.session.invalidate() }
    }
}
