import Foundation

// The access key printed in the MRZ that unlocks a document's chip (BAC, and
// PACE with the MRZ as password): document number, date of birth and date of
// expiry. The chip refuses a wrong key, which is also what keeps a stranger
// with a phone from reading a passport in a bag.

/// Why an MRZ key was refused. Names the field, never its value.
public enum MrzKeyError: Error, Sendable, Equatable {
    /// The field is not in MRZ form: `documentNumber` must be MRZ characters
    /// (`A-Z`, `0-9`, `<`), the dates `YYMMDD`.
    case invalidField(String)
    /// The lines are neither a passport's 2×44 nor an ID card's 3×30.
    case unknownShape
    /// A TD1 long document number without its continuation.
    case incompleteDocumentNumber
}

/// The chip access key.
public struct MrzKey: Sendable, Equatable, Hashable {
    /// As printed in the MRZ, without its fillers.
    public let documentNumber: String
    /// YYMMDD.
    public let dateOfBirth: String
    /// YYMMDD.
    public let dateOfExpiry: String

    /// Throws ``MrzKeyError/invalidField(_:)`` naming the field that is not
    /// in MRZ form.
    public init(documentNumber: String, dateOfBirth: String, dateOfExpiry: String) throws {
        guard !documentNumber.isEmpty,
              documentNumber.allSatisfy({ ("A"..."Z").contains($0) || ("0"..."9").contains($0) || $0 == "<" })
        else { throw MrzKeyError.invalidField("documentNumber") }
        guard Self.isDate(dateOfBirth) else { throw MrzKeyError.invalidField("dateOfBirth") }
        guard Self.isDate(dateOfExpiry) else { throw MrzKeyError.invalidField("dateOfExpiry") }
        self.documentNumber = documentNumber
        self.dateOfBirth = dateOfBirth
        self.dateOfExpiry = dateOfExpiry
    }

    /// The key from MRZ lines read by the camera or typed by the person: TD3
    /// (passport, 2×44) or TD1 (ID card, 3×30). A TD1 document number longer
    /// than nine characters continues in the optional data (ICAO 9303-5 note
    /// j); the whole number is the key.
    public static func fromMrz(_ lines: [String]) throws -> MrzKey {
        let l = lines.map { Array($0.trimmingCharacters(in: .whitespaces).uppercased()) }
        if l.count == 2, l.allSatisfy({ $0.count == 44 }) {
            let two = l[1]
            return try MrzKey(
                documentNumber: trimFiller(String(two[0..<9])),
                dateOfBirth: String(two[13..<19]),
                dateOfExpiry: String(two[21..<27])
            )
        }
        if l.count == 3, l.allSatisfy({ $0.count == 30 }) {
            let one = l[0]
            let two = l[1]
            var documentNumber = trimFiller(String(one[5..<14]))
            if one[14] == "<" {
                // Long number: the rest is in the optional data up to the
                // first filler, its last character being the check digit.
                let rest = String(one[15...]).split(separator: "<", omittingEmptySubsequences: false).first.map(String.init) ?? ""
                guard rest.count >= 2 else { throw MrzKeyError.incompleteDocumentNumber }
                documentNumber = String(one[5..<14]) + rest.dropLast()
            }
            return try MrzKey(
                documentNumber: documentNumber,
                dateOfBirth: String(two[0..<6]),
                dateOfExpiry: String(two[8..<14])
            )
        }
        throw MrzKeyError.unknownShape
    }

    private static func isDate(_ s: String) -> Bool {
        s.count == 6 && s.allSatisfy { ("0"..."9").contains($0) }
    }

    private static func trimFiller(_ s: String) -> String {
        var s = s
        while s.hasSuffix("<") { s.removeLast() }
        return s
    }
}

// Never the values: they are personal data.
extension MrzKey: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var description: String { "MrzKey(…)" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: [:]) }
}
