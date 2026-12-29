import Foundation

// The shapes the client-token routes return, as documented in the VerifNer
// API reference (docs.verifner.com, `GET /openapi.json`). Parsing is lenient:
// a value this version does not know becomes `unknown` or nil, never a crash,
// so the API can grow without breaking published apps.

/// The verdict as the app receives it. Your server decides from the webhook or
/// `GET /v1/sessions/:id`, never from this.
public enum Verdict: String, Sendable, Equatable {
    /// Every check passed.
    case verified
    /// A person at your organisation should look.
    case review
    /// The document or the face did not hold.
    case rejected
    /// A verdict this version of the SDK does not know.
    case unknown

    init(wire: Any?) {
        self = (wire as? String).flatMap(Verdict.init(rawValue:)) ?? .unknown
    }
}

/// The answer to an upload, for display only.
public struct VerificationResult: Sendable, Equatable {
    /// The verification's id (`vrf_…`), to look it up from your server.
    public let id: String
    /// For display only.
    public let verdict: Verdict
    /// The weighted score of the checks, 0 to 1.
    public let score: Double
    /// `passport`, `cni` or `unknown`.
    public let documentType: String
    /// How long the API took, in seconds.
    public let latency: TimeInterval
    /// When the verification was recorded.
    public let createdAt: Date?

    init(json j: [String: Any]) {
        id = j["id"] as? String ?? ""
        verdict = Verdict(wire: j["verdict"])
        score = (j["score"] as? NSNumber)?.doubleValue ?? 0
        documentType = j["document_type"] as? String ?? "unknown"
        latency = ((j["latency_ms"] as? NSNumber)?.doubleValue ?? 0).rounded() / 1000
        createdAt = parseDate(j["created_at"])
    }
}

/// How the flow looks for an Entreprise application, sent by the API with the
/// session (set in the console, Personnalisation). The app's own colours and
/// fonts go in the flow's appearance.
public struct Branding: Sendable, Equatable {
    /// `#RRGGBB`: buttons, progress, selection, accents.
    public let color: String?
    /// `pill`, `soft` or `square`.
    public let radius: String?
    /// `light` or `dark`.
    public let theme: String?
    /// Image URL or data URL, shown on the welcome screen.
    public let logo: String?
    /// Titles in `color`.
    public let titleColor: Bool?
    /// Show the welcome screen.
    public let showWelcome: Bool?
    /// Show the progress bar.
    public let showProgress: Bool?
    /// Show the « Sécurisé par VerifNer » line.
    public let showSecured: Bool?
    /// Public name, in the consent line and on the last screen.
    public let appName: String?
    /// The organisation's privacy policy.
    public let privacyUrl: String?
    /// Replaces the welcome title.
    public let welcomeTitle: String?
    /// Replaces the welcome help line.
    public let welcomeHelp: String?
    /// Replaces the start button's label.
    public let start: String?

    init(json j: [String: Any]) {
        let t = j["texts"] as? [String: Any] ?? [:]
        color = j["color"] as? String
        radius = j["radius"] as? String
        theme = j["theme"] as? String
        logo = j["logo"] as? String
        titleColor = boolValue(j["title_color"])
        showWelcome = boolValue(j["show_welcome"])
        showProgress = boolValue(j["show_progress"])
        showSecured = boolValue(j["show_secured"])
        appName = j["app_name"] as? String
        privacyUrl = j["privacy_url"] as? String
        welcomeTitle = t["welcome_title"] as? String
        welcomeHelp = t["welcome_help"] as? String
        start = t["start"] as? String
    }
}

/// Live or test, decided by the key that opened the session.
public enum SessionMode: String, Sendable, Equatable {
    /// Billed, images kept as the organisation set.
    case live
    /// Free, images never stored.
    case test
}

/// Where the session stands.
public enum SessionStatus: String, Sendable, Equatable {
    /// Waiting for the photos.
    case pending
    /// The photos went through.
    case completed
    /// Past its 15 minutes.
    case expired
    /// A status this version of the SDK does not know.
    case unknown
}

/// `GET /v1/sessions/:id/client`: what the SDK checks before opening the
/// camera.
public struct ClientSession: Sendable, Equatable {
    /// The session's id (`ses_…`).
    public let id: String
    /// Live or test.
    public let mode: SessionMode
    /// Where the session stands.
    public let status: SessionStatus
    /// The document your server asked for, or nil to let the person choose.
    public let documentType: DocumentType?
    /// When the client token stops working.
    public let expiresAt: Date?
    /// The organisation lets VerifNer keep a pseudonymised copy of the
    /// document; the consent line says so.
    public let training: Bool
    /// How the flow looks, for an Entreprise application.
    public let branding: Branding?

    init(json j: [String: Any]) {
        id = j["id"] as? String ?? ""
        mode = j["mode"] as? String == "live" ? .live : .test
        status = (j["status"] as? String).flatMap(SessionStatus.init(rawValue:)) ?? .unknown
        switch j["document_type"] as? String {
        case "cni": documentType = .cni
        case "passport": documentType = .passport
        default: documentType = nil
        }
        expiresAt = parseDate(j["expires_at"])
        training = boolValue(j["training"]) == true
        branding = (j["branding"] as? [String: Any]).map(Branding.init(json:))
    }
}

/// The documents the flow photographs.
public enum DocumentType: String, Sendable, Equatable, CaseIterable {
    /// A card with a back: the AES/ECOWAS card or another ID card.
    case cni
    /// The older one-page Nigerien card: no back, sent as a `cni`.
    case cniOld = "cni_old"
    /// A passport's data page.
    case passport

    /// The API's value.
    public var wire: String { rawValue }
}

/// A side of the document.
public enum Side: String, Sendable, Equatable {
    /// The side with the portrait.
    case front
    /// The other side, with the MRZ on a card.
    case back
}

/// What the photo check saw, or `ok`.
public enum PrecheckAnswer: Sendable, Equatable, CaseIterable {
    /// Nothing to correct.
    case ok
    /// The photo shows no identity document.
    case notADocument
    /// The other side of the document.
    case wrongSide
    /// Part of the document is outside the photo.
    case cutOff
    /// Something covers the document.
    case obstructed
    /// A reflection hides part of the document.
    case glare
    /// The text cannot be read.
    case illegible

    /// The API's `issue`, nil for `ok`.
    public var wire: String? {
        switch self {
        case .ok: nil
        case .notADocument: "not_a_document"
        case .wrongSide: "wrong_side"
        case .cutOff: "cut_off"
        case .obstructed: "obstructed"
        case .glare: "glare"
        case .illegible: "illegible"
        }
    }
}

/// An error the API answered with.
public struct APIError: Sendable, Equatable, CustomStringConvertible {
    /// E.g. `session_expired`, or `http_<status>` when the API gave none.
    public let code: String
    /// For logs, in English; never shown to the person as is.
    public let message: String

    /// An error the API answered with.
    public init(code: String, message: String) {
        self.code = code
        self.message = message
    }

    public var description: String { "APIError(\(code))" }
}

/// A local image file, as the camera or a picker returns it.
public struct ImageFile: Sendable, Equatable {
    /// Its location on the device: a file URL.
    public let url: URL
    /// In pixels, when known.
    public let width: Int?
    /// In pixels, when known.
    public let height: Int?
    /// Flipped left to right compared with the camera's photos: a preview
    /// snapshot that copies a mirrored front-camera preview.
    public let mirrored: Bool

    /// A local image file.
    public init(url: URL, width: Int? = nil, height: Int? = nil, mirrored: Bool = false) {
        self.url = url
        self.width = width
        self.height = height
        self.mirrored = mirrored
    }
}

func boolValue(_ v: Any?) -> Bool? {
    // JSONSerialization gives booleans as NSNumber; a number is not a boolean.
    guard let n = v as? NSNumber, CFGetTypeID(n) == CFBooleanGetTypeID() else { return nil }
    return n.boolValue
}

func parseDate(_ v: Any?) -> Date? {
    guard let s = v as? String else { return nil }
    let withFraction = ISO8601DateFormatter()
    withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if let d = withFraction.date(from: s) { return d }
    return ISO8601DateFormatter().date(from: s)
}
