import Foundation

/// What the client throws. `code` is what the flow's `onError` reports.
public enum VerifNerError: Error, Sendable, Equatable, CustomStringConvertible {
    /// The API could not be reached, after every retry. `timedOut`: nothing
    /// moved for too long, or a try ran past its cap.
    case network(timedOut: Bool)
    /// The API answered with an error. `status` is 0 when nothing was sent.
    case api(code: String, status: Int, message: String)
    /// The upload's task was cancelled.
    case aborted

    /// E.g. `network`, `session_expired`, `aborted`, or `http_<status>`.
    public var code: String {
        switch self {
        case .network: "network"
        case let .api(code, _, _): code
        case .aborted: "aborted"
        }
    }

    public var description: String {
        switch self {
        case let .network(timedOut): timedOut ? "VerifNerError(network, timed out)" : "VerifNerError(network)"
        case let .api(code, status, message): "VerifNerError(\(code), \(status)): \(message)"
        case .aborted: "VerifNerError(aborted)"
        }
    }
}
