// What your own backend does around VerifNer: it holds the secret key (never
// the app), opens a session for the signed-in user, receives the webhook,
// checks its signature, updates the account and tells the app. One fictional
// user, kept in memory.
//
// The routes, as in the Flutter example's server (server/bin/server.dart),
// so either server works with either app:
//   GET  /api/state?after=<seq>&wait=1  the account and the timeline (long polling)
//   POST /api/session                   { scenario? } → { sessionId, clientToken, apiUrl }
//   POST /api/submitted                 { sessionId }: the app's photos went through
//   POST /api/reset                     back to an unverified account
//   POST /webhooks/verifner             VerifNer's signed events
import Foundation

public let hookPath = "/webhooks/verifner"

public actor DemoServer {
    /// How the server is set up.
    public struct Config: Sendable {
        /// The API's address, shown to the app (it uploads there).
        public var api: String
        /// The webhook signing secret (`VERIFNER_WEBHOOK_SECRET`), when the
        /// CLI forwards events.
        public var webhookSecret: String?
        /// No webhook this long after the photos: read the session instead.
        public var fallbackAfter: Duration
        /// How long a long poll waits for something to happen.
        public var pollTimeout: Duration
        /// The clock, for the webhook signature's age.
        public var now: @Sendable () -> Date

        public init(
            api: String,
            webhookSecret: String? = nil,
            fallbackAfter: Duration = .seconds(20),
            pollTimeout: Duration = .seconds(25),
            now: @escaping @Sendable () -> Date = { Date() }
        ) {
            self.api = api
            self.webhookSecret = webhookSecret
            self.fallbackAfter = fallbackAfter
            self.pollTimeout = pollTimeout
            self.now = now
        }
    }

    /// The fictional signed-in user.
    public static let user = "demo-42"

    private let config: Config
    private let upstream: any Upstream
    private var secret: String?
    private var webhookMode: String
    private var webhookUrl: String?

    private var status = "unverified"
    private var sessionId: String?
    private var verificationId: JSON = .null
    private var updatedAt: String
    /// The session whose verdict is in: the app's "photos sent" may arrive
    /// after the webhook.
    private var decidedSession: String?

    private var log: [JSON] = []
    private var seq = 0
    private var waiting: [UUID: (CheckedContinuation<Void, Never>, Task<Void, Never>)] = [:]
    private var seen: Set<String> = []

    public init(config: Config, upstream: any Upstream) {
        self.config = config
        self.upstream = upstream
        secret = config.webhookSecret
        webhookMode = config.webhookSecret != nil ? "forward" : "none"
        updatedAt = iso(Date())
    }

    // MARK: The account and what happened to it

    /// How webhooks reach the server: `forward`, `registered` or `none`.
    public var webhook: (mode: String, url: String?) { (webhookMode, webhookUrl) }

    /// The account's status, as the app shows it.
    public var accountStatus: String { status }

    /// Something happened: on the timeline, and every waiting app is told.
    public func note(_ actor: String, _ title: String, detail: String? = nil, json: JSON? = nil) {
        seq += 1
        var entry: [String: JSON] = ["seq": .number(Double(seq)), "at": .string(iso(Date())), "actor": .string(actor), "title": .string(title)]
        if let detail { entry["detail"] = .string(detail) }
        if let json { entry["json"] = json }
        log.append(.object(entry))
        if log.count > 200 { log.removeFirst() }
        for id in Array(waiting.keys) { wake(id) }
    }

    private func setStatus(_ s: String) {
        status = s
        updatedAt = iso(Date())
    }

    private static let verdicts: Set<String> = ["verified", "review", "rejected"]
    private static let label = [
        "unverified": "non vérifié", "pending": "en cours", "verified": "vérifié",
        "review": "en revue", "rejected": "refusé",
    ]

    /// A verdict reached the server, by webhook or by reading the session.
    private func decide(_ verdict: JSON?, _ verification: JSON?, _ how: String) {
        guard let v = verdict?.string, Self.verdicts.contains(v) else { return }
        verificationId = verification ?? .null
        decidedSession = sessionId
        setStatus(v)
        note("server", "Compte mis à jour : \(Self.label[v] ?? v)", detail: how)
    }

    private func state(after: Int) -> JSON {
        let account: JSON = [
            "user_id": .string(Self.user),
            "status": .string(status),
            "session_id": .from(sessionId),
            "verification_id": verificationId,
            "updated_at": .string(updatedAt),
        ]
        return [
            "seq": .number(Double(seq)),
            "account": account,
            "webhook": ["mode": .string(webhookMode), "url": .from(webhookUrl)],
            "api": .string(config.api),
            "log": .array(log.filter { ($0["seq"]?.int ?? 0) > after }),
        ]
    }

    // MARK: HTTP

    /// One request in, one answer out. Never throws: a failed call to
    /// VerifNer is a 502 that says which call failed.
    public func handle(_ req: HTTPRequest) async -> HTTPResponse {
        do {
            return try await route(req)
        } catch {
            note("server", "Erreur", detail: "\(error)")
            return .json(502, ["error": .string("\(error)")])
        }
    }

    private func route(_ req: HTTPRequest) async throws -> HTTPResponse {
        switch (req.method, req.path) {
        // The app follows the account: answers at once if something happened
        // since `after`, else waits up to 25 s for the next thing.
        case ("GET", "/api/state"):
            let after = req.query["after"].flatMap { Int($0) } ?? 0
            if req.query["wait"] == "1", seq <= after {
                await waitForNext()
            }
            return .json(200, state(after: after))

        // A session for the signed-in user. The app gets the id and the
        // client token, nothing else; the user id rides in metadata and
        // comes back in the webhook. A test key may pick a scenario: any
        // photo, a set verdict.
        case ("POST", "/api/session"):
            let scenario = readJson(req.body)["scenario"]?.string
            var body: [String: JSON] = [
                "reference": .string("demo-\(Int(Date().timeIntervalSince1970 * 1000))"),
                "metadata": ["user_id": .string(Self.user)],
            ]
            if let scenario { body["scenario"] = .string(scenario) }
            let s = try await upstream.call("POST", "/v1/sessions", .object(body))
            guard let id = s["id"]?.string, let token = s["client_token"]?.string else {
                throw UpstreamError(method: "POST", path: "/v1/sessions", status: 200, code: "no session in the answer")
            }
            sessionId = id
            note("server", "Session ouverte", detail: "POST /v1/sessions" + (scenario.map { " · scénario \($0)" } ?? ""))
            return .json(200, ["sessionId": .string(id), "clientToken": .string(token), "apiUrl": .string(config.api)])

        // The app says the photos went through. The verdict comes from
        // VerifNer, never from the app: this only shows "in progress"
        // meanwhile.
        case ("POST", "/api/submitted"):
            guard let id = readJson(req.body)["sessionId"]?.string, id == sessionId else {
                return .json(409, ["error": "not the current session"])
            }
            if decidedSession == id {
                note("app", "Photos envoyées", detail: "le verdict était déjà arrivé par le webhook")
            } else if status == "unverified" || status == "rejected" {
                setStatus("pending")
                note("app", "Photos envoyées", detail: "le parcours a terminé, le compte attend le verdict")
            }
            // The webhook is the way; this is the safety net if it never
            // comes.
            let wait = config.fallbackAfter
            Task {
                try? await Task.sleep(for: wait)
                await self.fallback(id)
            }
            return .json(200, ["ok": true])

        case ("POST", "/api/reset"):
            sessionId = nil
            verificationId = .null
            decidedSession = nil
            setStatus("unverified")
            note("server", "Compte remis à zéro")
            return .json(200, ["ok": true])

        // The webhook. Answer 2xx fast: VerifNer retries anything else.
        case ("POST", hookPath):
            guard signatureOk(req.headers["verifner-signature"], req.body, secret, now: config.now()) else {
                note("verifner", "Webhook refusé : signature invalide",
                     detail: secret != nil ? "vérifiez VERIFNER_WEBHOOK_SECRET" : "aucun secret configuré")
                return .json(400, ["error": "bad signature"])
            }
            received(readJson(req.body))
            return .json(200, ["ok": true])

        default:
            return .json(404, ["error": "not found"])
        }
    }

    private func received(_ event: JSON) {
        // A retry of an event already handled.
        guard let id = event["id"]?.string, seen.insert(id).inserted else { return }
        let type = event["type"]?.string ?? "?"
        note("verifner", "\(type) reçu", detail: "signature HMAC valide", json: shown(event))
        guard type == "verification.completed", let data = event["data"]?.object,
              data["metadata"]?["user_id"]?.string == Self.user else { return }
        // After a human review VerifNer sends the event again with
        // final_verdict.
        let human = data["final_verdict"].map { !$0.isNull } ?? false
        decide(human ? data["final_verdict"] : data["verdict"], data["id"],
               human ? "décision humaine (final_verdict)" : "par le webhook")
    }

    /// No webhook came: read the session with the secret key.
    func fallback(_ id: String) async {
        guard sessionId == id, status == "pending" else { return }
        do {
            let s = try await upstream.call("GET", "/v1/sessions/\(id)", nil)
            guard status == "pending", let r = s["result"]?.object else { return }
            let final = r["final_verdict"].flatMap { $0.isNull ? nil : $0 }
            decide(final ?? r["verdict"], s["verification_id"],
                   "pas de webhook après \(config.fallbackAfter.components.seconds) s : lu avec GET /v1/sessions/:id")
        } catch {
            note("server", "Lecture de la session impossible", detail: "\(error)")
        }
    }

    // MARK: Long polling

    private func waitForNext() async {
        let id = UUID()
        let timeout = config.pollTimeout
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            let timer = Task {
                try? await Task.sleep(for: timeout)
                if !Task.isCancelled { self.wake(id) }
            }
            waiting[id] = (c, timer)
        }
    }

    private func wake(_ id: UUID) {
        guard let w = waiting.removeValue(forKey: id) else { return }
        w.1.cancel()
        w.0.resume()
    }

    // MARK: Webhook registration

    /// With a public https address: registers `<publicUrl>/webhooks/verifner`
    /// once with `POST /v1/webhooks` and keeps the secret, which VerifNer
    /// shows only at creation, in `file` (readable by you only).
    public func registerWebhook(publicUrl: String, file: URL) async throws {
        let url = publicUrl + hookPath
        if let data = try? Data(contentsOf: file), let saved = JSON.parse(data),
           saved["url"]?.string == url, let s = saved["secret"]?.string {
            secret = s
        } else {
            let ep = try await upstream.call("POST", "/v1/webhooks", ["url": .string(url), "description": "App démo Swift"])
            secret = ep["secret"]?.string
            let saved: JSON = ["url": .string(url), "id": ep["id"] ?? .null, "secret": .from(secret)]
            FileManager.default.createFile(atPath: file.path, contents: saved.data(), attributes: [.posixPermissions: 0o600])
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
            note("server", "Endpoint de webhook enregistré", detail: "POST /v1/webhooks → \(url)")
        }
        webhookMode = "registered"
        webhookUrl = url
    }
}

/// What the panel shows of an event: the decision, never what was read on
/// the document.
func shown(_ e: JSON) -> JSON {
    let d = e["data"]?.object ?? [:]
    func field(_ k: String) -> JSON { d[k] ?? .null }
    return [
        "id": e["id"] ?? .null,
        "type": e["type"] ?? .null,
        "created_at": e["created_at"] ?? .null,
        "data": [
            "id": field("id"),
            "mode": field("mode"),
            "verdict": field("verdict"),
            "final_verdict": field("final_verdict"),
            "score": field("score"),
            "document_type": field("document_type"),
            "metadata": field("metadata"),
        ],
    ]
}

private func readJson(_ body: Data) -> JSON {
    guard let j = JSON.parse(body), case .object = j else { return [:] }
    return j
}

private func iso(_ d: Date) -> String {
    Date.ISO8601FormatStyle(includingFractionalSeconds: true).format(d)
}
