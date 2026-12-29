import Foundation

// The client-token calls, usable without the UI. The app never holds a
// secret: its server opened the session with the secret key and passed the
// app `{ id, client_token }` (15 minutes, single use).
//
//   let vn = VerifNerClient(apiUrl: …, sessionId: …, clientToken: …)
//   let s = try await vn.session()                          // mode, status, branding
//   let r = try await vn.verify(UploadFiles(front: …))      // 201 → result
//
// Same behaviour as @verifner/web, the React Native SDK and the Flutter SDK:
// uploads retry on 5xx and dropped connections, wait out a busy service (503)
// for about 30 s (a 4xx is final, the person must act), and the photo check
// is advice that answers nil on any failure.

/// The API gives its MRZ reader a few seconds; past this the person types the
/// key.
let mrzKeyTimeout: TimeInterval = 10

/// An upload that sends nothing for this long is given up.
let uploadStall: TimeInterval = 30

/// One try never takes longer than this, however slowly it moves.
let uploadMax: TimeInterval = 5 * 60

/// Past this the person has likely decided anyway; the answer would only
/// distract.
let precheckTimeout: TimeInterval = 7

/// Why `url` may not carry photos, or nil when it may. Photos of a document
/// and a face, and the client token, never travel unencrypted: a release
/// build talks to the API over HTTPS only. A debug build may use `http://`,
/// for a local API on the computer or the network.
func insecureApiUrl(_ url: String, debug: Bool) -> String? {
    let lower = url.lowercased()
    if lower.hasPrefix("https://") { return nil }
    if debug, lower.hasPrefix("http://") { return nil }
    return debug
        ? "apiUrl must start with https:// or http://"
        : "apiUrl must start with https:// in a release build"
}

#if DEBUG
let isDebugBuild = true
#else
let isDebugBuild = false
#endif

/// What one upload sends.
public struct UploadFiles: Sendable {
    /// The side with the portrait, or a passport's data page.
    public var front: ImageFile
    /// A card's other side.
    public var back: ImageFile?
    /// The person's face.
    public var selfie: ImageFile?
    /// The document's chip, read over NFC: sent as the `chip` field.
    public var chip: ChipData?
    /// The head-turn challenge after the selfie and the frames taken
    /// meanwhile: sent as the `liveness` field when there is a selfie and at
    /// least three frames, so the API adds its liveness check.
    public var liveness: LivenessBurst?

    /// What one upload sends.
    public init(
        front: ImageFile,
        back: ImageFile? = nil,
        selfie: ImageFile? = nil,
        chip: ChipData? = nil,
        liveness: LivenessBurst? = nil
    ) {
        self.front = front
        self.back = back
        self.selfie = selfie
        self.chip = chip
        self.liveness = liveness
    }
}

/// How an upload behaves. Every field has a default that suits a phone. The
/// callbacks may come on any thread.
public struct UploadOptions: Sendable {
    /// The share sent, 0 to 1.
    public var onProgress: (@Sendable (Double) -> Void)?
    /// Before each new try: `.busy` while the service answers 503, `.network`
    /// otherwise.
    public var onRetry: (@Sendable (_ attempt: Int, _ reason: RetryReason) -> Void)?
    /// Total tries on 5xx other than 503 and network failures (default 3).
    public var attempts: Int?
    /// Total tries while the service answers 503 busy (default 6, about 30 s).
    public var busyAttempts: Int?
    /// How long the upload may send nothing before it is given up, in seconds
    /// (default 30). A slow upload that keeps moving is never cut.
    public var stallTimeout: TimeInterval?
    /// Once everything is sent, how long to wait for the answer. Default
    /// none: "sent" means handed to the phone's network stack, which on a
    /// slow link may hold much of the upload for a while yet, so only
    /// `maxUploadTime` applies.
    public var responseTimeout: TimeInterval?
    /// The most one try may take, sending and answer together (default 5 min).
    public var maxUploadTime: TimeInterval?
    /// First wait after a network failure, doubled each time (default 1 s).
    public var retryDelay: TimeInterval?
    /// Wait after a 503, give or take 20 % (default 5 s).
    public var busyWait: TimeInterval?

    /// How an upload behaves. To stop it, cancel the task that awaits
    /// `verify`: it then throws ``VerifNerError/aborted``.
    public init(
        onProgress: (@Sendable (Double) -> Void)? = nil,
        onRetry: (@Sendable (_ attempt: Int, _ reason: RetryReason) -> Void)? = nil,
        attempts: Int? = nil,
        busyAttempts: Int? = nil,
        stallTimeout: TimeInterval? = nil,
        responseTimeout: TimeInterval? = nil,
        maxUploadTime: TimeInterval? = nil,
        retryDelay: TimeInterval? = nil,
        busyWait: TimeInterval? = nil
    ) {
        self.onProgress = onProgress
        self.onRetry = onRetry
        self.attempts = attempts
        self.busyAttempts = busyAttempts
        self.stallTimeout = stallTimeout
        self.responseTimeout = responseTimeout
        self.maxUploadTime = maxUploadTime
        self.retryDelay = retryDelay
        self.busyWait = busyWait
    }
}

/// How an upload ended.
public enum VerifyOutcome: Sendable, Equatable {
    /// The photos went through. The result is nil when the photos went
    /// through but the answer was lost: a try failed on the network, and the
    /// next one found the session already completed. Your server has the
    /// verdict (webhook, `GET /v1/sessions/:id`).
    case sent(VerificationResult?)
    /// The API refused the upload, or could not take it. `status` is 0 when
    /// nothing was sent.
    case failed(status: Int, error: APIError)
}

/// The client-token routes of one session.
public final class VerifNerClient: Sendable {
    /// The session's id (`ses_…`).
    public let sessionId: String

    private let base: String
    private let auth: String
    private let transport: any Transport
    private let refused: String?
    private let precheckLimit: TimeInterval

    /// `apiUrl` is the API's origin, e.g. `https://api.verifner.com`. A
    /// release build accepts `https://` only; `http://` works in debug
    /// builds, for a local API.
    public convenience init(apiUrl: URL, sessionId: String, clientToken: String) {
        self.init(
            apiUrl: apiUrl.absoluteString,
            sessionId: sessionId,
            clientToken: clientToken,
            transport: URLSessionTransport(),
            debugBuild: isDebugBuild
        )
    }

    init(
        apiUrl: String,
        sessionId: String,
        clientToken: String,
        transport: any Transport,
        debugBuild: Bool,
        precheckTimeout: TimeInterval = precheckTimeout
    ) {
        var api = apiUrl
        while api.hasSuffix("/") { api.removeLast() }
        var segment = CharacterSet.urlPathAllowed
        segment.remove("/")
        let id = sessionId.addingPercentEncoding(withAllowedCharacters: segment) ?? sessionId
        self.sessionId = sessionId
        base = "\(api)/v1/sessions/\(id)"
        auth = "Bearer \(clientToken)"
        self.transport = transport
        refused = insecureApiUrl(api, debug: debugBuild)
        precheckLimit = precheckTimeout
    }

    /// `GET /v1/sessions/:id/client`: mode, status, document asked, branding.
    /// Throws ``VerifNerError/api(code:status:message:)`` when the API
    /// refuses (`session_expired`, `unauthorized`…) and
    /// ``VerifNerError/network(timedOut:)`` when it cannot be reached.
    public func session() async throws -> ClientSession {
        if let refused { throw VerifNerError.api(code: "insecure_api_url", status: 0, message: refused) }
        guard let url = URL(string: "\(base)/client") else {
            throw VerifNerError.api(code: "insecure_api_url", status: 0, message: "apiUrl is not a URL")
        }
        var req = URLRequest(url: url)
        req.setValue(auth, forHTTPHeaderField: "authorization")
        let answer: (status: Int, body: Data)
        do {
            answer = try await transport.send(req, body: nil, onSent: nil)
        } catch {
            if Task.isCancelled { throw VerifNerError.aborted }
            throw VerifNerError.network(timedOut: false)
        }
        let body = decode(answer.body)
        guard (200..<300).contains(answer.status) else {
            let e = errorOf(body)
            throw VerifNerError.api(
                code: e?.code ?? "http_\(answer.status)",
                status: answer.status,
                message: e?.message ?? "HTTP \(answer.status)"
            )
        }
        guard let json = body as? [String: Any] else {
            throw VerifNerError.api(code: "http_\(answer.status)", status: answer.status, message: "Unexpected answer")
        }
        return ClientSession(json: json)
    }

    /// The photo check: what a quick look at `image` saw, `.ok`, or nil on
    /// any failure. Advice only, never stored or billed. Calls `onTimeout`
    /// when it gave up after 7 s: the link is slow.
    public func precheck(
        _ image: ImageFile,
        document: DocumentType,
        side: Side,
        onTimeout: (@Sendable () -> Void)? = nil
    ) async -> PrecheckAnswer? {
        guard refused == nil, let bytes = try? Data(contentsOf: image.url) else { return nil }
        var q = URLComponents(string: "\(base)/precheck")
        q?.queryItems = [URLQueryItem(name: "document", value: document.wire), URLQueryItem(name: "side", value: side.rawValue)]
        guard let url = q?.url else { return nil }
        var form = Multipart()
        form.jpeg("image", filename: "\(side.rawValue).jpg", bytes)
        switch await within(precheckLimit, post(url, form)) {
        case .timedOut:
            onTimeout?()
            return nil
        case .failed:
            return nil
        case let .done(answer):
            guard answer.status == 200,
                  let body = decode(answer.body) as? [String: Any],
                  boolValue(body["checked"]) == true
            else { return nil }
            guard let issue = body["issue"], !(issue is NSNull) else { return .ok }
            return PrecheckAnswer.allCases.first { $0.wire != nil && $0.wire == issue as? String }
        }
    }

    /// The chip access key read by the API from the photo that shows the MRZ
    /// (the passport data page, the back of a card). Nil when it could not be
    /// read with certainty, or on any failure: ask the person instead.
    public func mrzKey(_ image: ImageFile) async -> MrzKey? {
        guard refused == nil,
              let bytes = try? Data(contentsOf: image.url),
              let url = URL(string: "\(base)/mrz")
        else { return nil }
        var form = Multipart()
        form.jpeg("image", filename: "document.jpg", bytes)
        guard case let .done(answer) = await within(mrzKeyTimeout, post(url, form)),
              answer.status == 200,
              let body = decode(answer.body) as? [String: Any],
              let k = body["key"] as? [String: Any]
        else { return nil }
        return try? MrzKey(
            documentNumber: k["document_number"] as? String ?? "",
            dateOfBirth: k["date_of_birth"] as? String ?? "",
            dateOfExpiry: k["date_of_expiry"] as? String ?? ""
        )
    }

    /// `POST /v1/sessions/:id/verify`: sends the photos, retrying as
    /// described at the top of this file. Throws
    /// ``VerifNerError/network(timedOut:)`` when nothing got through, and
    /// ``VerifNerError/aborted`` when the calling task is cancelled.
    public func verify(_ files: UploadFiles, options: UploadOptions = UploadOptions()) async throws -> VerifyOutcome {
        if let refused { return .failed(status: 0, error: APIError(code: "insecure_api_url", message: refused)) }
        guard let url = URL(string: "\(base)/verify") else {
            return .failed(status: 0, error: APIError(code: "insecure_api_url", message: "apiUrl is not a URL"))
        }
        var form = Multipart()
        if let chip = files.chip, let json = jsonString(chip.json) { form.field("chip", json) }
        if files.selfie != nil, let liveness = files.liveness, liveness.frames.count >= minFrames,
           let json = jsonString(liveness.json) {
            form.field("liveness", json)
        }
        for (name, file) in [("front", Optional(files.front)), ("back", files.back), ("selfie", files.selfie)] {
            guard let file else { continue }
            guard let bytes = try? Data(contentsOf: file.url) else {
                return .failed(status: 0, error: APIError(code: "file_unreadable", message: "A photo file is missing"))
            }
            form.jpeg(name, filename: "\(name).jpg", bytes)
        }
        let body = form.finished()
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue(auth, forHTTPHeaderField: "authorization")
        req.setValue(form.contentType, forHTTPHeaderField: "content-type")

        var last: (status: Int, body: Data)?
        var lastError = VerifNerError.network(timedOut: false)
        // A try that ended without a clear answer (dropped, timed out, a 5xx
        // other than busy) may still have reached the API.
        var uncertain = false
        var attempt = 1
        while true {
            if Task.isCancelled { throw VerifNerError.aborted }
            do {
                last = try await once(req, body, options)
            } catch {
                if Task.isCancelled { throw VerifNerError.aborted }
                last = nil
                lastError = error as? VerifNerError ?? .network(timedOut: false)
            }
            let step = nextStep(
                status: last?.status,
                attempt: attempt,
                maxNetworkAttempts: options.attempts,
                maxBusyAttempts: options.busyAttempts,
                firstNetworkDelay: options.retryDelay,
                busyDelay: options.busyWait
            )
            guard case let .retryAfter(reason, wait) = step else { break }
            if reason == .network { uncertain = true }
            options.onRetry?(attempt, reason)
            do {
                try await Task.sleep(nanoseconds: UInt64(max(0, wait) * 1_000_000_000))
            } catch {
                throw VerifNerError.aborted
            }
            attempt += 1
        }
        guard let last else { throw lastError }
        if last.status == 201 || last.status == 200 {
            return .sent((decode(last.body) as? [String: Any]).map(VerificationResult.init(json:)))
        }
        let err = errorOf(decode(last.body))
        // The earlier try went through and only its answer was lost: the
        // photos are in, which is what the person needs to hear.
        if uncertain, last.status == 409, err?.code == "session_completed" {
            return .sent(nil)
        }
        return .failed(
            status: last.status,
            error: APIError(code: err?.code ?? "http_\(last.status)", message: err?.message ?? "HTTP \(last.status)")
        )
    }

    /// One try. No fixed total: on a slow link a whole upload can take
    /// minutes and still be fine. Gives up when nothing has been sent for the
    /// stall delay, or past the cap. Once everything is sent, only the cap
    /// counts (or `responseTimeout` when given): the bytes may still sit in
    /// the phone's buffers, and giving up then sends them all again.
    private func once(_ req: URLRequest, _ body: Data, _ u: UploadOptions) async throws -> (status: Int, body: Data) {
        let total = Int64(body.count)
        let watch = Watch(
            stall: u.stallTimeout ?? uploadStall,
            afterSent: u.responseTimeout,
            cap: u.maxUploadTime ?? uploadMax
        )
        let transport = transport
        return try await withThrowingTaskGroup(of: (status: Int, body: Data)?.self) { group in
            group.addTask {
                try await transport.send(req, body: body) { sent in
                    if total > 0 { u.onProgress?(min(1, Double(sent) / Double(total))) }
                    watch.moved(allSent: sent >= total)
                }
            }
            group.addTask {
                try await watch.expired()
                return nil
            }
            defer { group.cancelAll() }
            guard let first = try await group.next() else { throw VerifNerError.network(timedOut: false) }
            guard let answer = first else { throw VerifNerError.network(timedOut: true) }
            return answer
        }
    }

    private func post(_ url: URL, _ form: Multipart) -> @Sendable () async throws -> (status: Int, body: Data) {
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue(auth, forHTTPHeaderField: "authorization")
        req.setValue(form.contentType, forHTTPHeaderField: "content-type")
        let body = form.finished()
        let transport = transport
        let request = req
        return { try await transport.send(request, body: body, onSent: nil) }
    }
}

private enum Raced<T: Sendable>: Sendable {
    case done(T)
    case failed
    case timedOut
}

/// Runs `work`, giving up (and cancelling it) after `seconds`.
private func within<T: Sendable>(_ seconds: TimeInterval, _ work: @escaping @Sendable () async throws -> T) async -> Raced<T> {
    await withTaskGroup(of: Raced<T>.self) { group in
        group.addTask {
            do { return .done(try await work()) } catch { return .failed }
        }
        group.addTask {
            do {
                try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                return .timedOut
            } catch {
                return .failed
            }
        }
        defer { group.cancelAll() }
        return await group.next() ?? .failed
    }
}

/// When a try has gone on too long: nothing sent for `stall`, nothing
/// answered for `afterSent` once everything is sent, or past `cap` in all.
// `@unchecked`: every access to the mutable deadline holds the lock.
private final class Watch: @unchecked Sendable {
    private let lock = NSLock()
    private let stall: TimeInterval
    private let afterSent: TimeInterval?
    private let cap: TimeInterval
    private var deadline: TimeInterval
    private let start: TimeInterval

    init(stall: TimeInterval, afterSent: TimeInterval?, cap: TimeInterval) {
        let now = ProcessInfo.processInfo.systemUptime
        self.stall = stall
        self.afterSent = afterSent
        self.cap = cap
        start = now
        deadline = min(now + cap, now + stall)
    }

    /// Bytes went out: the stall delay starts again, or, once everything is
    /// sent, the answer delay (or only the cap).
    func moved(allSent: Bool) {
        let now = ProcessInfo.processInfo.systemUptime
        let limit = allSent ? afterSent : stall
        lock.withLock { deadline = min(start + cap, limit.map { now + $0 } ?? .infinity) }
    }

    private func remaining() -> TimeInterval {
        lock.withLock { deadline - ProcessInfo.processInfo.systemUptime }
    }

    /// Returns once the deadline has passed; throws when cancelled.
    func expired() async throws {
        while true {
            let left = remaining()
            if left <= 0 { return }
            try await Task.sleep(nanoseconds: UInt64(min(left, 0.25) * 1_000_000_000))
        }
    }
}

private func decode(_ data: Data) -> Any? {
    guard !data.isEmpty else { return nil }
    return try? JSONSerialization.jsonObject(with: data)
}

private func errorOf(_ body: Any?) -> APIError? {
    guard let e = (body as? [String: Any])?["error"] as? [String: Any],
          let code = e["code"] as? String
    else { return nil }
    return APIError(code: code, message: e["message"] as? String ?? code)
}

private func jsonString(_ object: Any) -> String? {
    guard let d = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]) else { return nil }
    return String(data: d, encoding: .utf8)
}
