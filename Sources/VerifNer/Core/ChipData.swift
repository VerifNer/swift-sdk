import Foundation

/// How the chip was opened.
public enum AccessProtocol: String, Sendable, Equatable {
    /// Password Authenticated Connection Establishment (newer documents).
    case pace
    /// Basic Access Control.
    case bac
}

/// What a chip reading sends: the files untouched, base64. The server checks
/// them (passive authentication); the phone decides nothing.
public struct ChipData: Sendable, Equatable {
    /// EF.SOD: the signed hashes of every data group.
    public let sod: String
    /// EF.DG1: the chip's copy of the MRZ.
    public let dg1: String
    /// EF.DG2: the encoded portrait (JPEG or JPEG 2000).
    public let dg2: String?
    /// How the chip was opened, for logs and support. Not reported on iOS.
    public let accessProtocol: AccessProtocol?

    /// What a chip reading sends.
    public init(sod: String, dg1: String, dg2: String? = nil, accessProtocol: AccessProtocol? = nil) {
        self.sod = sod
        self.dg1 = dg1
        self.dg2 = dg2
        self.accessProtocol = accessProtocol
    }

    /// The API's `chip` field.
    var json: [String: String] {
        var j = ["sod": sod, "dg1": dg1]
        if let dg2 { j["dg2"] = dg2 }
        return j
    }
}

// Never the contents: they are personal data.
extension ChipData: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var description: String { "ChipData(…)" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: [:]) }
}
