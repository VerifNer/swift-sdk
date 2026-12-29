// Kept identical to @verifner/web, the React Native SDK (src/core/outcome.ts)
// and the Flutter SDK (lib/src/core/outcome.dart).
//
// What the person sees for an error code and a photo-check issue: every
// error says what to do next, and a 422 leaves the session usable so the
// person can retake the photos.

/// What the retry button does.
enum RetryAction: Sendable, Equatable {
    /// Back to the document tips.
    case retake
    /// Upload the same photos again.
    case send
    /// The camera again.
    case camera
    /// The screen the person was on.
    case page
    /// Check the session again.
    case session
}

/// The error screen for a code.
struct Failure: Sendable, Equatable {
    /// The code `onError` reports.
    let code: String
    /// The screen's title.
    let title: Copy
    /// What to do next.
    let text: Copy
    /// What the retry button does; nil when the person cannot fix it here.
    let retry: RetryAction?
}

/// The error screen for `code`.
func failureFor(_ code: String) -> Failure {
    if code == "unreadable" || code == "not_an_image" || code == "extraction_failed" {
        return Failure(code: code, title: .errUnreadableTitle, text: .errUnreadable, retry: .retake)
    }
    // insecure_api_url: an http:// apiUrl in a release build, nothing was
    // sent.
    if code.hasPrefix("session_") || code == "unauthorized" || code == "insecure_api_url" {
        return Failure(code: code, title: .errExpiredTitle, text: .errExpired, retry: nil)
    }
    // Still busy after about 30 s of waiting: the session is open, the photos
    // kept.
    if code == "service_busy" {
        return Failure(code: code, title: .errUnavailableTitle, text: .errBusy, retry: .send)
    }
    if code == "insufficient_balance" || code == "business_verification_required" {
        return Failure(code: code, title: .errUnavailableTitle, text: .errUnavailable, retry: .send)
    }
    if code == "network" {
        return Failure(code: code, title: .errNetworkTitle, text: .errNetwork, retry: .send)
    }
    if code == "camera_denied" || code == "camera_unavailable" {
        return Failure(code: code, title: .errCameraTitle, text: .errCamera, retry: .camera)
    }
    if code == "capture_failed" {
        return Failure(code: code, title: .errFailedTitle, text: .errUnreadable, retry: .camera)
    }
    if code == "file_unreadable" {
        return Failure(code: code, title: .errFileTitle, text: .errFile, retry: .page)
    }
    return Failure(code: code, title: .errFailedTitle, text: .errNetwork, retry: .send)
}

/// The error screen for how an upload ended; nil when the photos went
/// through.
func failureFor(_ outcome: VerifyOutcome) -> Failure? {
    switch outcome {
    case .sent: nil
    case let .failed(_, error): failureFor(error.code)
    }
}

/// The error screen for what the client threw; nil when the upload was
/// cancelled, since the flow went away. Anything that is not a
/// `VerifNerError` reads as the network, as in the other SDKs.
func failureFor(_ error: any Error) -> Failure? {
    switch error as? VerifNerError {
    case .aborted: nil
    case let .some(e): failureFor(e.code)
    case nil: failureFor("network")
    }
}

/// The message for a photo-check issue; the wrong side reads differently
/// for each side. Nil for `ok`.
func precheckMessage(_ issue: PrecheckAnswer, _ side: Side) -> Copy? {
    switch issue {
    case .ok: nil
    case .wrongSide: side == .front ? .pcWrongFront : .pcWrongBack
    case .notADocument: .pcNotDocument
    case .cutOff: .pcCutOff
    case .obstructed: .pcObstructed
    case .glare: .pcGlare
    case .illegible: .pcIllegible
    }
}
