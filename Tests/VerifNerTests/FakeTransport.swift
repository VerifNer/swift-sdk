import Foundation
@testable import VerifNer

/// One request as the API would have seen it.
final class Sent: @unchecked Sendable {
    // `@unchecked`: `aborted` is the only mutable state, behind the lock.
    let request: URLRequest
    let body: Data?
    private let lock = NSLock()
    private var wasAborted = false

    init(_ request: URLRequest, _ body: Data?) {
        self.request = request
        self.body = body
    }

    var url: String { request.url?.absoluteString ?? "" }
    var method: String { request.httpMethod ?? "GET" }
    func header(_ name: String) -> String? { request.value(forHTTPHeaderField: name) }

    /// The task sending it was cancelled.
    var aborted: Bool { lock.withLock { wasAborted } }
    func abort() { lock.withLock { wasAborted = true } }

    /// The multipart parts' names, in order.
    var fields: [String] {
        guard let body, let text = String(data: body, encoding: .isoLatin1) else { return [] }
        let re = try! NSRegularExpression(pattern: #"Content-Disposition: form-data; name="([^"]+)""#)
        return re.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap {
            Range($0.range(at: 1), in: text).map { String(text[$0]) }
        }
    }

    /// A text part's value.
    func field(_ name: String) -> String? {
        guard let body, let text = String(data: body, encoding: .utf8) else { return nil }
        let head = "name=\"\(name)\"\r\n\r\n"
        guard let start = text.range(of: head)?.upperBound,
              let end = text.range(of: "\r\n--", range: start..<text.endIndex)?.lowerBound
        else { return nil }
        return String(text[start..<end])
    }
}

typealias OnSent = (@Sendable (Int64) -> Void)?

/// What the fake does with the next request.
enum Step: @unchecked Sendable {
    // `@unchecked`: the JSON payloads are plain literals, never mutated.
    /// Takes the whole body, then answers `status` with `json`.
    case reply(Int, Any? = nil)
    /// The connection drops.
    case drop
    /// The test decides: report what is sent, wait, answer or throw.
    case drive(@Sendable (Sent, OnSent) async throws -> (status: Int, body: Data))
}

/// Answers requests from a script, one step each, and records them.
final class FakeTransport: Transport, @unchecked Sendable {
    // `@unchecked`: `steps` and `log` are only touched behind the lock.
    private let lock = NSLock()
    private var steps: [Step]
    private var log: [Sent] = []

    init(_ steps: [Step]) {
        self.steps = steps
    }

    var sent: [Sent] { lock.withLock { log } }

    func send(_ request: URLRequest, body: Data?, onSent: OnSent) async throws -> (status: Int, body: Data) {
        let s = Sent(request, body)
        let step: Step? = lock.withLock {
            log.append(s)
            return steps.isEmpty ? nil : steps.removeFirst()
        }
        guard let step else { throw URLError(.notConnectedToInternet) }
        return try await withTaskCancellationHandler {
            switch step {
            case let .reply(status, json):
                onSent?(Int64(body?.count ?? 0))
                return (status, json.map { try! JSONSerialization.data(withJSONObject: $0) } ?? Data())
            case .drop:
                throw URLError(.networkConnectionLost)
            case let .drive(f):
                return try await f(s, onSent)
            }
        } onCancel: {
            s.abort()
        }
    }
}

/// Never answers; ends only when cancelled.
func forever() async throws -> Never {
    while true { try await Task.sleep(nanoseconds: 1_000_000_000) }
}

func sleep(ms: Double) async throws {
    try await Task.sleep(nanoseconds: UInt64(ms * 1_000_000))
}

func json(_ object: Any) -> Data {
    try! JSONSerialization.data(withJSONObject: object)
}

/// Takes one 64 KB piece of the body every `every` ms, then answers (or
/// never does).
func slowReader(every: Double, answer: (Int, Any)? = nil) -> Step {
    // Encoded before the closure, which must be `Sendable`.
    let reply = answer.map { ($0.0, json($0.1)) }
    return .drive { sent, onSent in
        let total = sent.body?.count ?? 0
        var o = 0
        // A piece counts as sent once it has been taken, as a socket would.
        while o < total {
            try await sleep(ms: every)
            o = min(o + 64 * 1024, total)
            onSent?(Int64(o))
        }
        guard let reply else { try await forever() }
        try await sleep(ms: 40)
        return reply
    }
}

/// Lets a test cancel the task it started from inside a callback.
final class TaskBox: @unchecked Sendable {
    // `@unchecked`: `task` is only touched behind the lock.
    private let lock = NSLock()
    private var task: Task<VerifyOutcome, Error>?

    func set(_ t: Task<VerifyOutcome, Error>) { lock.withLock { task = t } }
    func cancel() { lock.withLock { task }?.cancel() }
}

/// Collects values from callbacks on any thread.
final class Recorder<T: Sendable>: @unchecked Sendable {
    // `@unchecked`: `items` is only touched behind the lock.
    private let lock = NSLock()
    private var items: [T] = []

    func add(_ v: T) { lock.withLock { items.append(v) } }
    var values: [T] { lock.withLock { items } }
}
