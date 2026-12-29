import Foundation

// When an upload is tried again, as in @verifner/web, the React Native SDK
// and the Flutter SDK: a 4xx is final (the person must act), a dropped
// connection or a 5xx is retried a few times, and a 503 (the service is busy,
// the session is still open) is waited out for about 30 s, since waiting is
// all there is to do.

/// Why an upload is tried again.
public enum RetryReason: Sendable, Equatable {
    /// The connection dropped, or the API answered a 5xx other than 503.
    case network
    /// The API answered 503: busy, the session is still open.
    case busy
}

/// Tries after a dropped connection or a 5xx other than 503.
let networkAttempts = 3

/// Tries while the API answers 503 busy: about 30 s of waiting in all.
let busyAttempts = 6

/// The API's `Retry-After`, in seconds.
let busyWait: TimeInterval = 5

/// The first wait after a network failure, doubled each time.
let networkDelay: TimeInterval = 1

/// What to do after a try.
enum RetryStep: Equatable {
    /// Hand back the last answer.
    case stop
    /// Wait, then try again.
    case retryAfter(RetryReason, TimeInterval)
}

/// What to do after try `attempt` (1-based) ended with `status`, or nil for a
/// network error: hand back the response, or wait and try again.
func nextStep(
    status: Int?,
    attempt: Int,
    maxNetworkAttempts: Int? = nil,
    maxBusyAttempts: Int? = nil,
    firstNetworkDelay: TimeInterval? = nil,
    busyDelay: TimeInterval? = nil,
    random: () -> Double = { Double.random(in: 0..<1) }
) -> RetryStep {
    if let status, status < 500 { return .stop }
    if status == 503 {
        if attempt >= (maxBusyAttempts ?? busyAttempts) { return .stop }
        // Spread the clients that were refused together, so they do not all
        // come back at once.
        let jitter = 0.8 + random() * 0.4
        return .retryAfter(.busy, wholeMicroseconds((busyDelay ?? busyWait) * jitter))
    }
    if attempt >= (maxNetworkAttempts ?? networkAttempts) { return .stop }
    return .retryAfter(.network, wholeMicroseconds((firstNetworkDelay ?? networkDelay) * pow(2, Double(attempt - 1))))
}

/// Counted in whole microseconds, as the other SDKs do.
private func wholeMicroseconds(_ t: TimeInterval) -> TimeInterval {
    (t * 1_000_000).rounded() / 1_000_000
}
