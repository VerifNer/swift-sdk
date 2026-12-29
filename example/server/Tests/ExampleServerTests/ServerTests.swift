// The routes against a fake VerifNer: no network.
@testable import ExampleServer
import Foundation
import XCTest

/// VerifNer as the tests script it: records each call, answers from `answers`
/// by "METHOD path", and refuses anything unscripted.
actor FakeUpstream: Upstream {
    var calls: [(method: String, path: String, body: JSON?)] = []
    var answers: [String: Result<JSON, UpstreamError>]

    init(_ answers: [String: Result<JSON, UpstreamError>] = [:]) {
        self.answers = answers
    }

    func call(_ method: String, _ path: String, _ body: JSON?) async throws -> JSON {
        calls.append((method, path, body))
        guard let answer = answers["\(method) \(path)"] else {
            throw UpstreamError(method: method, path: path, status: 404, code: "not_found")
        }
        return try answer.get()
    }

    func answer(_ route: String, _ value: Result<JSON, UpstreamError>) {
        answers[route] = value
    }
}

let session: JSON = [
    "id": "ses_example",
    "client_token": "vn_ct_example",
    "url": "https://verify.example/#ses_example.vn_ct_example",
    "expires_at": "2026-12-28T12:15:00Z",
]

func post(_ path: String, _ body: JSON, headers: [String: String] = [:]) -> HTTPRequest {
    HTTPRequest("POST", path, headers: headers, body: body.data())
}

func json(_ r: HTTPResponse) -> JSON { JSON.parse(r.body) ?? .null }

final class ServerTests: XCTestCase {
    let secret = "whsec_example"
    let now = Date(timeIntervalSince1970: 1_798_459_200)

    func makeServer(
        _ upstream: FakeUpstream = FakeUpstream(["POST /v1/sessions": .success(session)]),
        secret: String? = "whsec_example",
        fallbackAfter: Duration = .seconds(20),
        pollTimeout: Duration = .seconds(25)
    ) -> DemoServer {
        let now = now
        return DemoServer(
            config: .init(api: "https://api.example", webhookSecret: secret,
                          fallbackAfter: fallbackAfter, pollTimeout: pollTimeout, now: { now }),
            upstream: upstream
        )
    }

    /// A webhook request signed with `secret`.
    func hook(_ event: JSON, secret: String = "whsec_example") -> HTTPRequest {
        let body = event.data()
        let t = Int(now.timeIntervalSince1970)
        return HTTPRequest("POST", hookPath, headers: ["verifner-signature": "t=\(t),v1=\(sign(secret, t, body))"], body: body)
    }

    func completed(_ id: String = "evt_1", verdict: String = "verified", final: String? = nil, user: String = DemoServer.user) -> JSON {
        [
            "id": .string(id),
            "type": "verification.completed",
            "created_at": "2026-12-28T12:00:00Z",
            "data": [
                "id": "vrf_example",
                "mode": "test",
                "verdict": .string(verdict),
                "final_verdict": .from(final),
                "score": .number(0.95),
                "document_type": "passport",
                "metadata": ["user_id": .string(user)],
                "fields": ["surname": "SPECIMEN"],
            ],
        ]
    }

    // MARK: The key

    func testOnlyATestKeyRunsTheDemo() {
        XCTAssertNil(keyProblem("vn_test_example"))
        XCTAssertNotNil(keyProblem("vn_live_example"))
        XCTAssertNotNil(keyProblem("vn_ct_example"))
        XCTAssertNotNil(keyProblem(""))
        XCTAssertNotNil(keyProblem(nil))
    }

    func testAnUpstreamErrorNamesTheCallNeverTheKey() {
        let e = UpstreamError(method: "POST", path: "/v1/sessions", status: 401, code: "invalid_api_key")
        XCTAssertEqual("\(e)", "POST /v1/sessions: 401 invalid_api_key")
    }

    // MARK: Sessions

    func testASessionGivesTheAppTheIdAndClientTokenOnly() async throws {
        let up = FakeUpstream(["POST /v1/sessions": .success(session)])
        let server = makeServer(up)
        let r = await server.handle(post("/api/session", ["scenario": "review"]))
        XCTAssertEqual(r.status, 200)
        XCTAssertEqual(json(r), ["sessionId": "ses_example", "clientToken": "vn_ct_example", "apiUrl": "https://api.example"])

        let calls = await up.calls
        XCTAssertEqual(calls.count, 1)
        XCTAssertEqual(calls[0].method, "POST")
        XCTAssertEqual(calls[0].path, "/v1/sessions")
        let body = try XCTUnwrap(calls[0].body)
        XCTAssertEqual(body["metadata"], ["user_id": .string(DemoServer.user)])
        XCTAssertEqual(body["scenario"], "review")
        XCTAssertEqual(body["reference"]?.string?.hasPrefix("demo-"), true)

        let state = json(await server.handle(HTTPRequest("GET", "/api/state")))
        XCTAssertEqual(state["account"]?["session_id"], "ses_example")
        XCTAssertTrue(titles(state).contains("Session ouverte"))
    }

    func testNoScenarioSendsNone() async throws {
        let up = FakeUpstream(["POST /v1/sessions": .success(session)])
        _ = await makeServer(up).handle(post("/api/session", [:]))
        let calls = await up.calls
        let body = try XCTUnwrap(calls.first?.body)
        XCTAssertNil(body["scenario"])
    }

    func testARefusedSessionIsA502ThatSaysWhichCall() async {
        let up = FakeUpstream(["POST /v1/sessions": .failure(.init(method: "POST", path: "/v1/sessions", status: 401, code: "invalid_api_key"))])
        let server = makeServer(up)
        let r = await server.handle(post("/api/session", [:]))
        XCTAssertEqual(r.status, 502)
        XCTAssertEqual(json(r)["error"], "POST /v1/sessions: 401 invalid_api_key")
        let state = json(await server.handle(HTTPRequest("GET", "/api/state")))
        XCTAssertTrue(titles(state).contains("Erreur"))
    }

    // MARK: The app's "photos sent"

    func testSubmittedMarksTheAccountPending() async {
        let server = makeServer()
        _ = await server.handle(post("/api/session", [:]))
        let r = await server.handle(post("/api/submitted", ["sessionId": "ses_example"]))
        XCTAssertEqual(r.status, 200)
        let status = await server.accountStatus
        XCTAssertEqual(status, "pending")
    }

    func testSubmittedForAnotherSessionIsRefused() async {
        let server = makeServer()
        _ = await server.handle(post("/api/session", [:]))
        let r = await server.handle(post("/api/submitted", ["sessionId": "ses_other"]))
        XCTAssertEqual(r.status, 409)
        let status = await server.accountStatus
        XCTAssertEqual(status, "unverified")
    }

    func testSubmittedAfterTheWebhookKeepsTheVerdict() async {
        let server = makeServer()
        _ = await server.handle(post("/api/session", [:]))
        _ = await server.handle(hook(completed()))
        _ = await server.handle(post("/api/submitted", ["sessionId": "ses_example"]))
        let status = await server.accountStatus
        XCTAssertEqual(status, "verified")
        let state = json(await server.handle(HTTPRequest("GET", "/api/state")))
        XCTAssertEqual(state["log"].flatMap(lastDetail), "le verdict était déjà arrivé par le webhook")
    }

    // MARK: The webhook

    func testASignedWebhookUpdatesTheAccount() async {
        let server = makeServer()
        _ = await server.handle(post("/api/session", [:]))
        let r = await server.handle(hook(completed(verdict: "review")))
        XCTAssertEqual(r.status, 200)
        let state = json(await server.handle(HTTPRequest("GET", "/api/state")))
        XCTAssertEqual(state["account"]?["status"], "review")
        XCTAssertEqual(state["account"]?["verification_id"], "vrf_example")
        XCTAssertTrue(titles(state).contains("verification.completed reçu"))
        XCTAssertTrue(titles(state).contains("Compte mis à jour : en revue"))
    }

    func testTheTimelineShowsTheDecisionNeverWhatWasRead() async {
        let server = makeServer()
        _ = await server.handle(hook(completed()))
        let state = json(await server.handle(HTTPRequest("GET", "/api/state")))
        guard case let .array(log)? = state["log"],
              let event = log.first(where: { $0["json"] != nil })?["json"] else {
            return XCTFail("no event on the timeline")
        }
        XCTAssertEqual(event["data"]?["verdict"], "verified")
        XCTAssertNil(event["data"]?["fields"])
        XCTAssertFalse(String(decoding: state.data(), as: UTF8.self).contains("SPECIMEN"))
    }

    func testAHumanDecisionWins() async {
        let server = makeServer()
        _ = await server.handle(post("/api/session", [:]))
        _ = await server.handle(hook(completed("evt_1", verdict: "review")))
        _ = await server.handle(hook(completed("evt_2", verdict: "review", final: "rejected")))
        let status = await server.accountStatus
        XCTAssertEqual(status, "rejected")
    }

    func testABadSignatureIsRefusedAndChangesNothing() async {
        let server = makeServer()
        let r = await server.handle(hook(completed(), secret: "whsec_other"))
        XCTAssertEqual(r.status, 400)
        let status = await server.accountStatus
        XCTAssertEqual(status, "unverified")
        let state = json(await server.handle(HTTPRequest("GET", "/api/state")))
        XCTAssertTrue(titles(state).contains("Webhook refusé : signature invalide"))
    }

    func testWithoutASecretEveryWebhookIsRefused() async {
        let server = makeServer(secret: nil)
        let r = await server.handle(hook(completed()))
        XCTAssertEqual(r.status, 400)
        let state = json(await server.handle(HTTPRequest("GET", "/api/state")))
        XCTAssertEqual(state["webhook"]?["mode"], "none")
        XCTAssertEqual(state["log"].flatMap(lastDetail), "aucun secret configuré")
    }

    func testARetriedEventIsHandledOnce() async {
        let server = makeServer()
        _ = await server.handle(hook(completed()))
        let r = await server.handle(hook(completed()))
        XCTAssertEqual(r.status, 200)
        let state = json(await server.handle(HTTPRequest("GET", "/api/state")))
        XCTAssertEqual(titles(state).filter { $0 == "verification.completed reçu" }.count, 1)
    }

    func testAnotherUsersEventLeavesTheAccount() async {
        let server = makeServer()
        _ = await server.handle(hook(completed(user: "someone-else")))
        let status = await server.accountStatus
        XCTAssertEqual(status, "unverified")
    }

    // MARK: Without a webhook

    func testNoWebhookThenTheSessionIsRead() async throws {
        let up = FakeUpstream([
            "POST /v1/sessions": .success(session),
            "GET /v1/sessions/ses_example": .success([
                "id": "ses_example", "status": "completed", "verification_id": "vrf_example",
                "result": ["verdict": "verified", "final_verdict": .null],
            ]),
        ])
        let server = makeServer(up, fallbackAfter: .milliseconds(50))
        _ = await server.handle(post("/api/session", [:]))
        _ = await server.handle(post("/api/submitted", ["sessionId": "ses_example"]))
        try await eventually { await server.accountStatus == "verified" }
        let state = json(await server.handle(HTTPRequest("GET", "/api/state")))
        XCTAssertEqual(state["account"]?["verification_id"], "vrf_example")
        XCTAssertEqual(state["log"].flatMap(lastDetail)?.hasSuffix("lu avec GET /v1/sessions/:id"), true)
    }

    func testAnUnreadableSessionIsOnTheTimeline() async throws {
        let server = makeServer(fallbackAfter: .milliseconds(50))
        _ = await server.handle(post("/api/session", [:]))
        _ = await server.handle(post("/api/submitted", ["sessionId": "ses_example"]))
        try await eventually {
            let state = json(await server.handle(HTTPRequest("GET", "/api/state")))
            return titles(state).contains("Lecture de la session impossible")
        }
        let status = await server.accountStatus
        XCTAssertEqual(status, "pending")
    }

    // MARK: Reset, state, long polling

    func testResetStartsOver() async {
        let server = makeServer()
        _ = await server.handle(post("/api/session", [:]))
        _ = await server.handle(hook(completed()))
        _ = await server.handle(post("/api/reset", [:]))
        let state = json(await server.handle(HTTPRequest("GET", "/api/state")))
        XCTAssertEqual(state["account"]?["status"], "unverified")
        XCTAssertEqual(state["account"]?["session_id"], .null)
        XCTAssertEqual(state["account"]?["verification_id"], .null)
    }

    func testStateSendsOnlyWhatCameAfter() async {
        let server = makeServer()
        await server.note("server", "one")
        await server.note("server", "two")
        let state = json(await server.handle(HTTPRequest("GET", "/api/state?after=1")))
        XCTAssertEqual(state["seq"], 2)
        XCTAssertEqual(titles(state), ["two"])
        XCTAssertEqual(state["api"], "https://api.example")
    }

    func testALongPollAnswersWhenSomethingHappens() async throws {
        let server = makeServer()
        await server.note("server", "one")
        let poll = Task { await server.handle(HTTPRequest("GET", "/api/state?after=1&wait=1")) }
        try await Task.sleep(for: .milliseconds(50))
        await server.note("server", "two")
        let state = json(await poll.value)
        XCTAssertEqual(titles(state), ["two"])
    }

    func testALongPollAnswersAtTheTimeoutWithNothing() async {
        let server = makeServer(pollTimeout: .milliseconds(50))
        let state = json(await server.handle(HTTPRequest("GET", "/api/state?after=0&wait=1")))
        XCTAssertEqual(state["seq"], 0)
        XCTAssertEqual(titles(state), [])
    }

    func testAnUnknownRouteIs404() async {
        let r = await makeServer().handle(HTTPRequest("GET", "/v1/sessions"))
        XCTAssertEqual(r.status, 404)
    }

    // MARK: Registering the webhook

    func testRegisteringKeepsTheSecretAndReusesIt() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent(".webhook.json")
        let up = FakeUpstream(["POST /v1/webhooks": .success(["id": "whe_example", "secret": "whsec_registered"])])

        let first = makeServer(up, secret: nil)
        try await first.registerWebhook(publicUrl: "https://demo.example", file: file)
        let hook1 = await first.webhook
        XCTAssertEqual(hook1.mode, "registered")
        XCTAssertEqual(hook1.url, "https://demo.example/webhooks/verifner")
        let perms = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int
        XCTAssertEqual(perms, 0o600)
        let ok = await first.handle(hook(completed(), secret: "whsec_registered"))
        XCTAssertEqual(ok.status, 200)

        // A restart at the same address reads the file, registers nothing.
        let second = makeServer(up, secret: nil)
        try await second.registerWebhook(publicUrl: "https://demo.example", file: file)
        let calls = await up.calls
        XCTAssertEqual(calls.count, 1)
        XCTAssertEqual(calls[0].body?["url"], "https://demo.example/webhooks/verifner")
        let again = await second.handle(hook(completed(), secret: "whsec_registered"))
        XCTAssertEqual(again.status, 200)
    }
}

func titles(_ state: JSON) -> [String] {
    guard case let .array(log)? = state["log"] else { return [] }
    return log.compactMap { $0["title"]?.string }
}

func lastDetail(_ log: JSON) -> String? {
    guard case let .array(entries) = log else { return nil }
    return entries.last?["detail"]?.string
}

/// Waits until `condition` holds, up to two seconds.
func eventually(_ condition: @Sendable () async -> Bool) async throws {
    for _ in 0..<200 {
        if await condition() { return }
        try await Task.sleep(for: .milliseconds(10))
    }
    XCTFail("never happened")
}
