// The client's behaviour, kept in step with the React Native SDK's
// src/__tests__/client.test.ts and the Flutter SDK's test/client_test.dart.
// The fixtures below are `nonisolated(unsafe)`: JSON literals, never mutated.
import XCTest
@testable import VerifNer

nonisolated(unsafe) private let result: [String: Any] = [
    "id": "vrf_abcdef",
    "verdict": "verified",
    "score": 0.97,
    "document_type": "cni",
    "latency_ms": 4200,
    "created_at": "2026-10-02T10:00:00.000Z",
]
nonisolated(unsafe) private let busy: [String: Any] = ["error": ["code": "service_busy", "message": "busy"]]
nonisolated(unsafe) private let completed: [String: Any] = [
    "error": ["code": "session_completed", "message": "This session already has a verification"],
]

/// Short delays so the timing tests run in well under a second.
private let quick = UploadOptions(stallTimeout: 0.06, responseTimeout: 0.08, maxUploadTime: 2, retryDelay: 0.001)

private func with(_ o: UploadOptions, _ change: (inout UploadOptions) -> Void) -> UploadOptions {
    var o = o
    change(&o)
    return o
}

final class ClientTests: XCTestCase {
    private var dir: URL!
    private var front: ImageFile!
    private var back: ImageFile!
    private var selfie: ImageFile!
    private var big: ImageFile!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("verifner-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        func file(_ name: String, _ size: Int) throws -> ImageFile {
            let url = dir.appendingPathComponent(name)
            // Synthetic bytes: the client never looks inside.
            try Data(repeating: 0x41, count: size).write(to: url)
            return ImageFile(url: url, width: 10, height: 10)
        }
        front = try file("front.jpg", 200)
        back = try file("back.jpg", 200)
        selfie = try file("selfie.jpg", 200)
        // Five 64 KB pieces, for the timing tests.
        big = try file("big.jpg", 5 * 64 * 1024 - 1000)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: dir)
    }

    private func client(
        _ t: FakeTransport,
        apiUrl: String = "https://api.example.com/",
        sessionId: String = "ses_abc",
        debug: Bool = false,
        precheckTimeout: TimeInterval = 7
    ) -> VerifNerClient {
        VerifNerClient(
            apiUrl: apiUrl,
            sessionId: sessionId,
            clientToken: "vn_ct_tok",
            transport: t,
            debugBuild: debug,
            precheckTimeout: precheckTimeout
        )
    }

    func testSessionReadsTheClientViewWithTheClientToken() async throws {
        let t = FakeTransport([.reply(200, [
            "id": "ses_abc", "mode": "test", "status": "pending", "document_type": NSNull(),
            "expires_at": "2026-10-02T10:15:00.000Z", "training": false, "branding": NSNull(),
        ])])
        let s = try await client(t).session()
        XCTAssertEqual(s.mode, .test)
        XCTAssertEqual(s.status, .pending)
        XCTAssertNil(s.documentType)
        XCTAssertNotNil(s.expiresAt)
        XCTAssertEqual(t.sent.first?.url, "https://api.example.com/v1/sessions/ses_abc/client")
        XCTAssertEqual(t.sent.first?.header("authorization"), "Bearer vn_ct_tok")
    }

    func testSessionReadsBrandingAndToleratesValuesItDoesNotKnow() async throws {
        let t = FakeTransport([.reply(200, [
            "id": "ses_abc", "mode": "live", "status": "something_new", "document_type": "passport",
            "expires_at": "not a date", "training": true,
            "branding": ["color": "#0A7C66", "show_welcome": false, "texts": ["start": "Go"], "unknown_key": 1],
        ])])
        let s = try await client(t).session()
        XCTAssertEqual(s.mode, .live)
        XCTAssertEqual(s.status, .unknown)
        XCTAssertEqual(s.documentType, .passport)
        XCTAssertNil(s.expiresAt)
        XCTAssertTrue(s.training)
        XCTAssertEqual(s.branding?.color, "#0A7C66")
        XCTAssertEqual(s.branding?.showWelcome, false)
        XCTAssertEqual(s.branding?.start, "Go")
    }

    func testSessionSurfacesTheAPIErrorCodeAndADroppedConnectionAsANetworkError() async {
        let bad = FakeTransport([.reply(401, ["error": ["code": "unauthorized", "message": "Unknown session or bad client token"]])])
        do {
            _ = try await client(bad).session()
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error as? VerifNerError, .api(code: "unauthorized", status: 401, message: "Unknown session or bad client token"))
        }
        do {
            _ = try await client(FakeTransport([.drop])).session()
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error as? VerifNerError, .network(timedOut: false))
        }
    }

    func testPrecheckMapsTheAnswerOkAnIssueOrNilForAnythingElse() async {
        func answer(_ s: Step) async -> PrecheckAnswer? {
            await client(FakeTransport([s])).precheck(front, document: .cni, side: .front)
        }
        let ok = await answer(.reply(200, ["issue": NSNull(), "checked": true]))
        XCTAssertEqual(ok, .ok)
        let wrong = await answer(.reply(200, ["issue": "wrong_side", "checked": true]))
        XCTAssertEqual(wrong, .wrongSide)
        let unchecked = await answer(.reply(200, ["issue": NSNull(), "checked": false]))
        XCTAssertNil(unchecked)
        let unknown = await answer(.reply(200, ["issue": "something_new", "checked": true]))
        XCTAssertNil(unknown)
        let limited = await answer(.reply(429, ["error": ["code": "rate_limited"]]))
        XCTAssertNil(limited)
        let dropped = await answer(.drop)
        XCTAssertNil(dropped)
    }

    func testPrecheckNamesTheDocumentAndSideInTheQuery() async {
        let t = FakeTransport([.reply(200, ["issue": NSNull(), "checked": true])])
        _ = await client(t).precheck(back, document: .cniOld, side: .back)
        XCTAssertEqual(t.sent.first?.url, "https://api.example.com/v1/sessions/ses_abc/precheck?document=cni_old&side=back")
        XCTAssertEqual(t.sent.first?.fields, ["image"])
    }

    func testPrecheckSaysWhenItGaveUpOnASlowLink() async throws {
        let timedOut = Recorder<Int>()
        let stalled = FakeTransport([.drive { _, _ in try await forever() }])
        let a = await client(stalled, precheckTimeout: 0.05)
            .precheck(front, document: .cni, side: .front, onTimeout: { timedOut.add(1) })
        XCTAssertNil(a)
        XCTAssertEqual(timedOut.values.count, 1)
        try await sleep(ms: 20)
        XCTAssertEqual(stalled.sent.first?.aborted, true)
        // Any other failure is not a slow link.
        let b = await client(FakeTransport([.drop]), precheckTimeout: 0.05)
            .precheck(front, document: .cni, side: .front, onTimeout: { timedOut.add(1) })
        XCTAssertNil(b)
        XCTAssertEqual(timedOut.values.count, 1)
    }

    func testVerifyUploadsFrontBackAndSelfieAndReturnsTheResultOn201() async throws {
        let t = FakeTransport([.reply(201, result)])
        let progress = Recorder<Double>()
        let out = try await client(t).verify(
            UploadFiles(front: front, back: back, selfie: selfie),
            options: UploadOptions(onProgress: { progress.add($0) })
        )
        guard case let .sent(r?) = out else { return XCTFail("expected a result, got \(out)") }
        XCTAssertEqual(r.id, "vrf_abcdef")
        XCTAssertEqual(r.verdict, .verified)
        XCTAssertEqual(r.score, 0.97)
        XCTAssertEqual(r.latency, 4.2)
        XCTAssertNotNil(r.createdAt)
        XCTAssertEqual(progress.values.last, 1)
        XCTAssertEqual(progress.values, progress.values.sorted())
        let sent = try XCTUnwrap(t.sent.first)
        XCTAssertEqual(t.sent.count, 1)
        XCTAssertEqual(sent.url, "https://api.example.com/v1/sessions/ses_abc/verify")
        XCTAssertEqual(sent.header("authorization"), "Bearer vn_ct_tok")
        XCTAssertEqual(sent.fields, ["front", "back", "selfie"])
        XCTAssertTrue(sent.header("content-type")?.hasPrefix("multipart/form-data") == true)
    }

    func testVerifyRetries5xxAndDroppedConnectionsThenSucceeds() async throws {
        let t = FakeTransport([.reply(502), .drop, .reply(201, result)])
        let retries = Recorder<Int>()
        let out = try await client(t).verify(
            UploadFiles(front: front),
            options: UploadOptions(onRetry: { n, _ in retries.add(n) }, retryDelay: 0.001)
        )
        guard case .sent = out else { return XCTFail("\(out)") }
        XCTAssertEqual(retries.values, [1, 2])
        XCTAssertEqual(t.sent.first?.fields, ["front"])
    }

    func testVerifySendsTheLivenessBurstWithASelfieAndAtLeastThreeFrames() async throws {
        let t = FakeTransport([.reply(201, result), .reply(201, result), .reply(201, result)])
        let c = client(t)
        let challenge: [Direction] = [.left, .right]
        _ = try await c.verify(UploadFiles(
            front: front, selfie: selfie, liveness: LivenessBurst(challenge: challenge, frames: ["a", "b", "c"])
        ))
        XCTAssertEqual(t.sent[0].fields, ["liveness", "front", "selfie"])
        let liveness = try XCTUnwrap(t.sent[0].field("liveness"))
        let decoded = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(liveness.utf8)) as? [String: [String]])
        XCTAssertEqual(decoded, ["challenge": ["left", "right"], "frames": ["a", "b", "c"]])
        // Too few frames, or no selfie to measure them against: left out.
        _ = try await c.verify(UploadFiles(
            front: front, selfie: selfie, liveness: LivenessBurst(challenge: challenge, frames: ["a", "b"])
        ))
        XCTAssertEqual(t.sent[1].fields, ["front", "selfie"])
        _ = try await c.verify(UploadFiles(
            front: front, liveness: LivenessBurst(challenge: challenge, frames: ["a", "b", "c"])
        ))
        XCTAssertEqual(t.sent[2].fields, ["front"])
    }

    func testVerifyWaitsOutABusyService503AndSaysSo() async throws {
        let t = FakeTransport([.reply(503, busy), .reply(503, busy), .reply(201, result)])
        let retries = Recorder<String>()
        let out = try await client(t).verify(
            UploadFiles(front: front),
            options: UploadOptions(onRetry: { n, why in retries.add("\(n):\(why)") }, busyWait: 0.001)
        )
        guard case .sent = out else { return XCTFail("\(out)") }
        XCTAssertEqual(retries.values, ["1:busy", "2:busy"])
    }

    func testVerifyNeverRetriesA4xxThePersonMustAct() async throws {
        let t = FakeTransport([.reply(422, ["error": ["code": "unreadable", "message": "front image too blurred"]])])
        let out = try await client(t).verify(UploadFiles(front: front), options: UploadOptions(retryDelay: 0.001))
        XCTAssertEqual(out, .failed(status: 422, error: APIError(code: "unreadable", message: "front image too blurred")))
        XCTAssertEqual(t.sent.count, 1)
    }

    func testVerifyReportsTheLast5xxOrANetworkErrorWhenNothingGotThrough() async throws {
        let fivexx = FakeTransport([.reply(500), .reply(503, ["error": ["code": "internal", "message": "down"]])])
        let out = try await client(fivexx).verify(
            UploadFiles(front: front),
            options: UploadOptions(attempts: 2, busyAttempts: 2, retryDelay: 0.001, busyWait: 0.001)
        )
        XCTAssertEqual(out, .failed(status: 503, error: APIError(code: "internal", message: "down")))
        let offline = FakeTransport([.drop, .drop, .drop])
        do {
            _ = try await client(offline).verify(UploadFiles(front: front), options: UploadOptions(retryDelay: 0.001))
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error as? VerifNerError, .network(timedOut: false))
        }
        XCTAssertEqual(offline.sent.count, 3)
    }

    func testASessionThatAlreadyHasAVerificationAnswers409SessionCompleted() async throws {
        let out = try await client(FakeTransport([.reply(409, completed)])).verify(UploadFiles(front: front))
        guard case let .failed(_, error) = out else { return XCTFail("\(out)") }
        XCTAssertEqual(error.code, "session_completed")
    }

    func testVerifySendsTheChipAsOneJSONFieldNextToThePhotos() async throws {
        let t = FakeTransport([.reply(201, result)])
        _ = try await client(t).verify(UploadFiles(
            front: front,
            chip: ChipData(sod: "AQID", dg1: "BAU=", dg2: "Bg==", accessProtocol: .pace)
        ))
        XCTAssertEqual(Set(t.sent.first?.fields ?? []), ["chip", "front"])
        let chip = try XCTUnwrap(t.sent.first?.field("chip"))
        let decoded = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(chip.utf8)) as? [String: String])
        XCTAssertEqual(decoded, ["sod": "AQID", "dg1": "BAU=", "dg2": "Bg=="])
    }

    func testVerifyRefusesAMissingPhotoFileWithoutSendingAnything() async throws {
        let t = FakeTransport([])
        let out = try await client(t).verify(UploadFiles(
            front: front, back: ImageFile(url: dir.appendingPathComponent("nothing-here.jpg"))
        ))
        XCTAssertEqual(out, .failed(status: 0, error: APIError(code: "file_unreadable", message: "A photo file is missing")))
        XCTAssertTrue(t.sent.isEmpty)
    }

    func testMrzKeyAsksTheAPIForTheChipKeyAndAnswersNilOnAnythingElse() async throws {
        func answer(_ s: Step) async -> MrzKey? {
            await client(FakeTransport([s])).mrzKey(back)
        }
        let t = FakeTransport([.reply(200, [
            "key": ["document_number": "L898902C3", "date_of_birth": "740812", "date_of_expiry": "120415"],
        ])])
        let key = await client(t).mrzKey(back)
        XCTAssertEqual(key, try MrzKey(documentNumber: "L898902C3", dateOfBirth: "740812", dateOfExpiry: "120415"))
        XCTAssertEqual(t.sent.first?.url, "https://api.example.com/v1/sessions/ses_abc/mrz")
        XCTAssertEqual(t.sent.first?.method, "POST")
        let none = await answer(.reply(200, ["key": NSNull()]))
        XCTAssertNil(none)
        let notFound = await answer(.reply(404, ["error": ["code": "not_found"]]))
        XCTAssertNil(notFound)
        let dropped = await answer(.drop)
        XCTAssertNil(dropped)
        // A key that is not in MRZ form is not passed on.
        let malformed = await answer(.reply(200, [
            "key": ["document_number": "x", "date_of_birth": "1974", "date_of_expiry": ""],
        ]))
        XCTAssertNil(malformed)
    }

    func testVerifyLetsASlowUploadFinishAsLongAsItKeepsMoving() async throws {
        // Five pieces 40 ms apart: 200 ms in all, three times the stall delay.
        let t = FakeTransport([slowReader(every: 40, answer: (201, result))])
        let out = try await client(t).verify(UploadFiles(front: big), options: with(quick) { $0.attempts = 1 })
        guard case .sent = out else { return XCTFail("\(out)") }
    }

    func testVerifyGivesUpOnAnUploadThatStopsSending() async throws {
        // Takes one piece, then nothing more.
        let t = FakeTransport([.drive { _, onSent in
            onSent?(64 * 1024)
            try await forever()
        }])
        let start = Date()
        do {
            _ = try await client(t).verify(UploadFiles(front: big), options: with(quick) { $0.attempts = 1 })
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error as? VerifNerError, .network(timedOut: true))
        }
        XCTAssertLessThan(Date().timeIntervalSince(start), 1, "the stall delay, not the cap")
        try await sleep(ms: 20)
        XCTAssertEqual(t.sent.first?.aborted, true)
    }

    func testVerifyWaitsForTheAnswerOnceEverythingIsSentThenGivesUp() async throws {
        let t = FakeTransport([.drive { sent, onSent in
            onSent?(Int64(sent.body?.count ?? 0))
            try await forever()
        }])
        let start = Date()
        do {
            _ = try await client(t).verify(UploadFiles(front: big), options: with(quick) { $0.attempts = 1 })
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error as? VerifNerError, .network(timedOut: true))
        }
        XCTAssertGreaterThanOrEqual(Date().timeIntervalSince(start), 0.075, "the answer delay, longer than the stall")
    }

    func testVerifyNeverLetsOneTryRunPastItsCap() async throws {
        // Keeps moving (a piece every 40 ms, under the 60 ms stall), but the
        // whole body would take 200 ms against a 120 ms cap.
        let t = FakeTransport([slowReader(every: 40)])
        let start = Date()
        do {
            _ = try await client(t).verify(UploadFiles(front: big), options: with(quick) {
                $0.maxUploadTime = 0.12
                $0.attempts = 1
            })
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error as? VerifNerError, .network(timedOut: true))
        }
        XCTAssertLessThan(Date().timeIntervalSince(start), 0.19)
    }

    func testVerifyKeepsWaitingOnceEverythingIsSentSentMayOnlyMeanBuffered() async throws {
        // Everything is taken at once, and the answer comes 300 ms later, five
        // times the stall delay: only the cap may end the try.
        let t = FakeTransport([.drive { sent, onSent in
            onSent?(Int64(sent.body?.count ?? 0))
            try await sleep(ms: 300)
            return (201, json(result))
        }])
        let out = try await client(t).verify(UploadFiles(front: big), options: with(quick) {
            $0.attempts = 1
            $0.responseTimeout = nil
        })
        guard case .sent = out else { return XCTFail("\(out)") }
    }

    func testVerifyTakesSessionCompletedAfterALostAnswerAsSent() async throws {
        let lost = try await client(FakeTransport([.drop, .reply(409, completed)]))
            .verify(UploadFiles(front: front), options: quick)
        XCTAssertEqual(lost, .sent(nil))
        // On a first try it is a real error: the session was used elsewhere.
        let first = try await client(FakeTransport([.reply(409, completed)]))
            .verify(UploadFiles(front: front), options: quick)
        guard case .failed = first else { return XCTFail("\(first)") }
        // After a busy 503 nothing was recorded, so it stays an error too.
        let afterBusy = try await client(FakeTransport([.reply(503, busy), .reply(409, completed)]))
            .verify(UploadFiles(front: front), options: with(quick) { $0.busyWait = 0.001 })
        guard case .failed = afterBusy else { return XCTFail("\(afterBusy)") }
    }

    func testVerifyStopsARunningUploadWhenAbortedAndTriesNoMore() async throws {
        let t = FakeTransport([.drive { _, _ in try await forever() }])
        let c = client(t)
        let front = front!
        let task = Task { try await c.verify(UploadFiles(front: front)) }
        while t.sent.isEmpty { try await sleep(ms: 1) }
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error as? VerifNerError, .aborted)
        }
        try await sleep(ms: 20)
        XCTAssertEqual(t.sent.first?.aborted, true)
        XCTAssertEqual(t.sent.count, 1)
    }

    func testVerifyGivesUpBetweenRetriesWhenAbortedAndSendsNothingOnceAborted() async throws {
        let t = FakeTransport([.drop, .reply(201, result)])
        let c = client(t)
        let front = front!
        let box = TaskBox()
        let task = Task {
            try await c.verify(UploadFiles(front: front), options: UploadOptions(
                onRetry: { _, _ in box.cancel() },
                retryDelay: 10
            ))
        }
        box.set(task)
        do {
            _ = try await task.value
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error as? VerifNerError, .aborted)
        }
        XCTAssertEqual(t.sent.count, 1, "no second try")
        let none = FakeTransport([])
        let unused = client(none)
        let cancelled = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await unused.verify(UploadFiles(front: front))
        }
        do {
            _ = try await cancelled.value
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error as? VerifNerError, .aborted)
        }
        XCTAssertTrue(none.sent.isEmpty)
    }

    func testAReleaseBuildSendsNothingToAnHttpAPI() async throws {
        let t = FakeTransport([])
        let c = client(t, apiUrl: "http://api.example.com", debug: false)
        do {
            _ = try await c.session()
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual((error as? VerifNerError)?.code, "insecure_api_url")
        }
        let out = try await c.verify(UploadFiles(front: front))
        guard case let .failed(_, error) = out else { return XCTFail("\(out)") }
        XCTAssertEqual(error.code, "insecure_api_url")
        let precheck = await c.precheck(front, document: .cni, side: .front)
        XCTAssertNil(precheck)
        let key = await c.mrzKey(front)
        XCTAssertNil(key)
        XCTAssertTrue(t.sent.isEmpty)
    }

    func testADebugBuildMayUseHttpForALocalAPI() async throws {
        let t = FakeTransport([.reply(200, ["id": "ses_abc", "mode": "test", "status": "pending"])])
        _ = try await client(t, apiUrl: "http://192.168.1.20:8090", debug: true).session()
        XCTAssertEqual(t.sent.first?.url, "http://192.168.1.20:8090/v1/sessions/ses_abc/client")
    }

    func testHttpsIsAlwaysAcceptedHttpOnlyInDevelopment() {
        XCTAssertNil(insecureApiUrl("https://api.verifner.com", debug: false))
        XCTAssertNil(insecureApiUrl("HTTPS://api.verifner.com", debug: false))
        XCTAssertNil(insecureApiUrl("http://192.168.1.20:8090", debug: true))
        XCTAssertTrue(insecureApiUrl("http://api.verifner.com", debug: false)?.contains("https") == true)
        XCTAssertTrue(insecureApiUrl("ftp://x", debug: true)?.contains("https") == true)
        XCTAssertTrue(insecureApiUrl("api.verifner.com", debug: false)?.contains("https") == true)
    }

    func testTheSessionIdIsEscapedInEveryPath() async throws {
        let t = FakeTransport([.reply(200, ["id": "x", "mode": "test", "status": "pending"])])
        _ = try await client(t, sessionId: "ses_a/../b").session()
        XCTAssertEqual(t.sent.first?.url, "https://api.example.com/v1/sessions/ses_a%2F..%2Fb/client")
    }
}
