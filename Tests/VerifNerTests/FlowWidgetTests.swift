// Kept in step with the Flutter SDK's test/flow_widget_test.dart, under the
// same names, and the React Native SDK's flow tests. The Flutter tests drive
// the whole flow by tapping; here `FlowModel` is driven as the screens'
// callbacks would, against a scripted API (FakeTransport.swift) and photo
// work that writes small files: no network, no camera. The gallery stands
// in for the camera, and the camera's answers are handed to the model as
// the camera screen would. Then one test draws the flow on the simulator.
import SwiftUI
import UIKit
import XCTest
@testable import VerifNer

// MARK: - Fakes

/// Photo work that writes a small file for each crop, so an upload has
/// something to read.
private actor FlowOps: ImageOps {
    let dir: URL
    private var n = 0
    private(set) var discarded: [URL] = []
    private var failing = false

    init(_ dir: URL) {
        self.dir = dir
    }

    func fail() {
        failing = true
    }

    func crop(_ url: URL, region: CGRect, output: CGSize, quality: Double) async throws -> Cropped {
        if failing { throw ImageWorkError("cannot read the photo") }
        n += 1
        let out = dir.appendingPathComponent("crop\(n).jpg")
        try Data(repeating: 7, count: 2048).write(to: out)
        return Cropped(url: out, width: Int(output.width), height: Int(output.height), bytes: 2048)
    }

    func size(_ url: URL) async throws -> CGSize { CGSize(width: 1600, height: 1200) }

    func encodeJpeg(_ rgba: [UInt8], width: Int, height: Int, quality: Double) async throws -> Data {
        Data([1, 2, 3])
    }

    func discard(_ url: URL) async {
        discarded.append(url)
        try? FileManager.default.removeItem(at: url)
    }
}

/// The settings and links the flow opens.
@MainActor
private final class Links: SystemLinks {
    var opened: [String] = []
    var settings = 0

    func openAppSettings() async -> Bool {
        settings += 1
        return true
    }

    func openNfcSettings() async -> Bool { false }

    func openUrl(_ url: String) async -> Bool {
        opened.append(url)
        return true
    }
}

/// A reader that says what the test says, and reads nothing: the chip step
/// itself is tested in ChipStepTests.
private struct Reader: ChipReading {
    let availability: NfcState

    func read(
        _ key: MrzKey,
        readPortrait: Bool,
        onProgress: (@Sendable (ChipReadProgress) -> Void)?
    ) async throws -> ChipData {
        throw ChipReadError(.cancelled, "not in this test")
    }
}

private func session(
    status: String = "pending",
    branding: [String: Any]? = nil,
    training: Bool = false
) -> [String: Any] {
    var s: [String: Any] = [
        "id": "ses_abc",
        "mode": "test",
        "status": status,
        "document_type": NSNull(),
        "training": training,
    ]
    if let branding { s["branding"] = branding }
    return s
}

private var resultJson: [String: Any] { [
    "id": "vrf_abcdef",
    "verdict": "verified",
    "score": 0.97,
    "document_type": "passport",
    "latency_ms": 4200,
    "created_at": "2026-10-02T10:00:00.000Z",
] }

private func apiError(_ code: String) -> [String: Any] {
    ["error": ["code": code, "message": code]]
}

/// The flow under test, what it sent and what it told the app.
@MainActor
private final class Harness {
    let model: FlowModel
    let api: FakeTransport
    let ops: FlowOps
    let links: Links
    let dir: URL
    var done: [VerificationResult?] = []
    var errors: [VerifNerFlowError] = []
    var steps: [FlowStep] = []
    var exits = 0

    init(
        _ test: XCTestCase,
        _ script: [Step],
        documentType: DocumentType? = .passport,
        selfie: Bool = false,
        showVerdict: Bool = false,
        withGallery: Bool = true,
        precheck: Bool = false,
        nfc: NfcPolicy = .off,
        reader: (any ChipReading)? = nil,
        exit: Bool = true
    ) throws {
        dir = try scratchFolder(test)
        api = FakeTransport(script)
        ops = FlowOps(dir)
        links = Links()
        let picked = dir.appendingPathComponent("picked.jpg")
        let options = VerifNerFlowOptions(
            documentType: documentType,
            selfie: selfie,
            showVerdict: showVerdict,
            precheck: precheck,
            faceModel: .off,
            flagsUrl: nil,
            nfc: nfc,
            chipReader: reader
        )
        var pick: (@MainActor () async -> ImageFile?)?
        if withGallery {
            pick = {
                try? Data(repeating: 1, count: 4096).write(to: picked)
                return ImageFile(url: picked)
            }
        }
        model = FlowModel(
            options: options,
            client: VerifNerClient(
                apiUrl: "https://api.example.com",
                sessionId: "ses_abc",
                clientToken: "vn_ct_tok",
                transport: api,
                debugBuild: true
            ),
            ops: ops,
            links: links,
            pickImage: pick
        )
        var callbacks = FlowCallbacks()
        callbacks.onComplete = { [unowned self] in self.done.append($0) }
        callbacks.onError = { [unowned self] in self.errors.append($0) }
        callbacks.onStep = { [unowned self] in self.steps.append($0) }
        if exit {
            callbacks.onExit = { [unowned self] in self.exits += 1 }
        }
        model.callbacks = callbacks
    }

    /// Starts the flow and waits for the session check.
    func start() async throws {
        model.start()
        try await waitUntil("the session check") { self.model.mode != nil || self.model.at.overlay != nil }
    }

    /// The photo under review.
    func reviewed(_ file: StaticString = #filePath, line: UInt = #line) throws -> (Kind, ImageFile) {
        guard case let .review(kind, image) = model.at.overlay else {
            XCTFail("no review: \(String(describing: model.at.overlay))", file: file, line: line)
            throw CancellationError()
        }
        return (kind, image)
    }

    /// Confirms the photo under review.
    func confirm() throws {
        let (kind, image) = try reviewed()
        model.confirm(kind, image)
    }

    /// A photo of `kind` from the gallery, confirmed.
    func fromGallery(_ kind: Kind) async throws {
        await model.fromGallery(kind)
        try confirm()
    }

    /// The camera opened on `kind` hands the model a photo, as the camera
    /// screen would.
    func shoot(_ kind: Kind, burst: LivenessBurst? = nil) throws {
        model.openCamera(kind)
        let shot = dir.appendingPathComponent("shot-\(kind).jpg")
        try Data(repeating: 3, count: 1024).write(to: shot)
        model.captured(kind, ImageFile(url: shot, width: 1200, height: 1600), burst)
    }

    /// Waits for the upload to end.
    func sent() async throws {
        try await waitUntil("the upload") {
            if case .result = self.model.at.overlay { return true }
            if case .error = self.model.at.overlay { return true }
            return false
        }
    }

    /// The overlay's failure, if an error shows.
    var failure: Failure? {
        if case let .error(f) = model.at.overlay { return f }
        return nil
    }
}

/// Turns until `condition` holds.
@MainActor
private func waitUntil(_ what: String, timeout: TimeInterval = 30, _ condition: () -> Bool) async throws {
    let end = Date().addingTimeInterval(timeout)
    while !condition() {
        if Date() > end {
            XCTFail("timed out waiting for \(what)")
            return
        }
        try await Task.sleep(nanoseconds: 5_000_000)
    }
}

// MARK: - Tests

final class FlowWidgetTests: XCTestCase {
    // MARK: Ported from the Flutter SDK

    @MainActor
    func testPassportFromTheGalleryWelcomePrepareReviewSent() async throws {
        let h = try Harness(self, [.reply(200, session()), .reply(201, resultJson)])
        try await h.start()
        XCTAssertEqual(h.model.at, FlowAt(page: .welcome, overlay: nil))
        XCTAssertEqual(h.model.mode, .test, "a test session says so")

        h.model.show(h.model.firstPage)
        // A passport was asked for: no document picker.
        XCTAssertEqual(h.model.at.page, .prepare)

        await h.model.fromGallery(.front)
        let (kind, image) = try h.reviewed()
        XCTAssertEqual(kind, .front)

        h.model.confirm(kind, image)
        try await h.sent()
        XCTAssertEqual(h.done.count, 1)
        XCTAssertEqual(h.done.first??.verdict, .verified)
        XCTAssertEqual(h.model.at.overlay, .result(h.done[0]))
        XCTAssertEqual(
            resultLook(h.done[0], showVerdict: false, appName: nil, lang: .fr).title, .doneTitle,
            "the verdict stays hidden by default"
        )

        let upload = try XCTUnwrap(h.api.sent.last)
        XCTAssertEqual(upload.url, "https://api.example.com/v1/sessions/ses_abc/verify")
        XCTAssertEqual(upload.fields, ["front"])
        XCTAssertEqual(h.steps, [.intro, .prepare, .review, .uploading, .result])

        // The picked copy went once cut, the upload once sent.
        XCTAssertTrue(h.model.shots.isEmpty)
        try await waitUntil("the upload deleted") { !FileManager.default.fileExists(atPath: image.url.path) }
        let gone = await h.ops.discarded.map(\.lastPathComponent)
        XCTAssertTrue(gone.contains("picked.jpg"))
        XCTAssertTrue(gone.contains(image.url.lastPathComponent))
    }

    @MainActor
    func testShowVerdictShowsTheVerdictNeverTheReasons() async throws {
        let h = try Harness(self, [.reply(200, session()), .reply(201, resultJson)], showVerdict: true)
        try await h.start()
        h.model.show(h.model.firstPage)
        try await h.fromGallery(.front)
        try await h.sent()
        let look = resultLook(h.done[0], showVerdict: h.model.options.showVerdict, appName: nil, lang: .fr)
        XCTAssertEqual(look.title, .verified)
    }

    @MainActor
    func testAnExpiredSessionShowsItsErrorAndTellsTheApp() async throws {
        let h = try Harness(self, [.reply(410, apiError("session_expired"))])
        try await h.start()
        XCTAssertEqual(h.errors.map(\.code), ["session_expired"])
        XCTAssertEqual(h.errors.first?.message, Copy.errExpired.of(.fr))
        XCTAssertNil(h.failure?.retry, "nothing to retry here")
        XCTAssertEqual(h.steps, [.intro, .error])
        // The close button leaves.
        h.model.back()
        XCTAssertEqual(h.exits, 1)
    }

    @MainActor
    func testASessionAlreadyCompletedIsNotOfferedAgain() async throws {
        let h = try Harness(self, [.reply(200, session(status: "completed"))])
        try await h.start()
        XCTAssertEqual(h.errors.map(\.code), ["session_completed"])
    }

    @MainActor
    func testBrandingWithoutTheWelcomeStartsOnTheDocuments() async throws {
        let h = try Harness(self, [.reply(200, session(branding: ["show_welcome": false]))], documentType: nil)
        try await h.start()
        XCTAssertEqual(h.model.at.page, .document)
        XCTAssertEqual(h.steps.last, .document)
        XCTAssertEqual(h.model.share(.document), 0, "the progress starts on the documents")
    }

    @MainActor
    func testACardDocumentTheLanguageSwitchBack() async throws {
        let h = try Harness(self, [.reply(200, session())], documentType: nil)
        try await h.start()
        h.model.toggleLang()
        XCTAssertEqual(h.model.lang, .en)

        h.model.show(h.model.firstPage)
        XCTAssertEqual(h.model.at.page, .document)
        // Niger first: its card, its paper card, the passport.
        XCTAssertEqual(h.model.country, "NER")
        XCTAssertEqual(h.model.docs, [.cni, .cniOld, .passport])

        XCTAssertTrue(h.model.handlesBack)
        h.model.back()
        XCTAssertEqual(h.model.at.page, .welcome)
        XCTAssertEqual(h.model.lang, .en, "the language stays")
        XCTAssertEqual(h.exits, 0)
    }

    @MainActor
    func testACardFromTheGalleryAsksForItsBack() async throws {
        let h = try Harness(self, [.reply(200, session())], documentType: .cni)
        try await h.start()
        h.model.show(h.model.firstPage)
        // A card still asks which country's.
        XCTAssertEqual(h.model.at.page, .document)
        h.model.show(.prepare)
        try await h.fromGallery(.front)
        XCTAssertEqual(h.model.at, FlowAt(page: .flip, overlay: nil))
        XCTAssertEqual(h.steps.last, .prepare)
    }

    @MainActor
    func testTheConsentLinksToTheTrainingNoteWhenItApplies() async throws {
        let h = try Harness(self, [.reply(200, session(training: true))])
        try await h.start()
        XCTAssertTrue(h.model.training)
        let line = consentLine(lang: h.model.lang, training: h.model.training, brand: h.model.brand)
        XCTAssertEqual(line.link?.1, trainingUrl)
    }

    // MARK: The path

    @MainActor
    func testACardWithTheChipAndTheSelfieGoesThroughEveryStep() async throws {
        let h = try Harness(
            self,
            [.reply(200, session()), .reply(201, resultJson)],
            documentType: nil,
            selfie: true,
            nfc: .optional,
            reader: Reader(availability: .ready)
        )
        try await h.start()
        h.model.show(h.model.firstPage)
        h.model.show(.prepare)
        try await h.fromGallery(.front)
        XCTAssertEqual(h.model.at.page, .flip, "a card front asks for the back")
        try await h.fromGallery(.back)
        XCTAssertEqual(h.model.at.page, .chip, "the chip after the photos")
        XCTAssertEqual(h.model.mrzPhoto, h.model.shots[.back], "the MRZ is on the card's back")

        let chip = ChipData(sod: "AQID", dg1: "BAU=")
        h.model.leaveChip(chip)
        XCTAssertEqual(h.model.at.page, .selfiePrep)

        let burst = LivenessBurst(challenge: [.left, .right], frames: ["AA==", "AA==", "AA=="])
        try h.shoot(.selfie, burst: burst)
        XCTAssertEqual(h.model.burstReview, burst, "the review says the head turn was done")
        try h.confirm()
        try await h.sent()

        XCTAssertEqual(h.steps, [
            .intro, .document, .prepare, .review, .prepare, .review, .chip, .prepare, .selfie, .review,
            .uploading, .result,
        ])
        let upload = try XCTUnwrap(h.api.sent.last)
        XCTAssertEqual(upload.fields, ["chip", "liveness", "front", "back", "selfie"])
    }

    @MainActor
    func testAPassportGoesToTheChipFromItsFrontAndTheChipReadsItsPage() async throws {
        let h = try Harness(self, [.reply(200, session())], nfc: .optional, reader: Reader(availability: .ready))
        try await h.start()
        h.model.show(h.model.firstPage)
        try await h.fromGallery(.front)
        XCTAssertEqual(h.model.at.page, .chip)
        XCTAssertEqual(h.model.mrzPhoto, h.model.shots[.front])
        XCTAssertEqual(h.model.share(.chip), 75)
    }

    @MainActor
    func testAPhoneWithoutAReaderSkipsTheOptionalChipStep() async throws {
        let h = try Harness(self, [.reply(200, session()), .reply(201, resultJson)], nfc: .optional)
        try await h.start()
        XCTAssertFalse(h.model.chipReady, "no reader given: the phone has none")
        h.model.show(h.model.firstPage)
        try await h.fromGallery(.front)
        try await h.sent()
        XCTAssertFalse(h.steps.contains(.chip))
        XCTAssertEqual(h.api.sent.last?.fields, ["front"])
    }

    @MainActor
    func testARequiredChipKeepsItsStepOnAPhoneWithoutAReader() async throws {
        let h = try Harness(self, [.reply(200, session())], nfc: .required, reader: Reader(availability: .unavailable))
        try await h.start()
        h.model.show(h.model.firstPage)
        try await h.fromGallery(.front)
        XCTAssertEqual(h.model.at.page, .chip, "the step says why the verification cannot go on")
        XCTAssertEqual(chipEntry(.required, .unavailable), .blocked)
    }

    @MainActor
    func testEachCameraOpeningIsANewCamera() async throws {
        let h = try Harness(self, [.reply(200, session())])
        try await h.start()
        h.model.openCamera(.front)
        let first = h.model.at.overlay
        h.model.closeCamera()
        h.model.openCamera(.front)
        XCTAssertNotEqual(h.model.at.overlay, first)
        XCTAssertEqual(h.steps.last, .front)
    }

    // MARK: Back

    @MainActor
    func testBackClosesTheReviewAndDeletesItsPhotoAndNeverStopsASend() async throws {
        let h = try Harness(self, [
            .reply(200, session()),
            .drive { _, _ in try await forever() },
        ])
        try await h.start()
        h.model.show(h.model.firstPage)
        await h.model.fromGallery(.front)
        let (_, image) = try h.reviewed()
        h.model.back()
        XCTAssertEqual(h.model.at, FlowAt(page: .prepare, overlay: nil))
        try await waitUntil("the photo deleted") { !FileManager.default.fileExists(atPath: image.url.path) }

        try await h.fromGallery(.front)
        XCTAssertEqual(h.model.at.overlay, .sending)
        h.model.back()
        XCTAssertEqual(h.model.at.overlay, .sending, "back does nothing while sending")
        h.model.stop()
    }

    @MainActor
    func testBackOnTheFirstScreenLeavesOnlyWhenTheAppCanTakeIt() async throws {
        let h = try Harness(self, [.reply(200, session())])
        try await h.start()
        XCTAssertTrue(h.model.handlesBack)
        h.model.back()
        XCTAssertEqual(h.exits, 1)

        let without = try Harness(self, [.reply(200, session())], exit: false)
        try await without.start()
        XCTAssertFalse(without.model.handlesBack, "without onExit the app's own back applies")
    }

    @MainActor
    func testTheFirstScreenOffersCloseOnlyWhenTheAppCanTakeIt() async throws {
        let h = try Harness(self, [.reply(200, session())])
        try await h.start()
        XCTAssertEqual(h.model.at.page, .welcome)
        XCTAssertTrue(h.model.exitsFromHere, "close where later pages have back")
        h.model.show(h.model.firstPage)
        XCTAssertFalse(h.model.exitsFromHere, "the next page has back instead")

        let branded = try Harness(self, [.reply(200, session(branding: ["show_welcome": false]))], documentType: nil)
        try await branded.start()
        XCTAssertEqual(branded.model.at.page, .document)
        XCTAssertTrue(branded.model.exitsFromHere, "without the welcome, the documents are the first page")

        let without = try Harness(self, [.reply(200, session())], exit: false)
        try await without.start()
        XCTAssertFalse(without.model.exitsFromHere, "nothing to close to without onExit")
    }

    // MARK: Retry

    @MainActor
    func testAnUnreadablePhotoRetakesFromThePreparation() async throws {
        let h = try Harness(self, [.reply(200, session()), .reply(422, apiError("unreadable"))])
        try await h.start()
        h.model.show(h.model.firstPage)
        try await h.fromGallery(.front)
        try await h.sent()
        let f = try XCTUnwrap(h.failure)
        XCTAssertEqual(f.retry, .retake)
        XCTAssertTrue(h.model.shots.isEmpty, "photos that can no longer be sent go now")
        h.model.retry(f)
        XCTAssertEqual(h.model.at, FlowAt(page: .prepare, overlay: nil))
        XCTAssertTrue(h.model.history.isEmpty)
    }

    @MainActor
    func testAnUnavailableServiceSendsTheSamePhotosAgain() async throws {
        let h = try Harness(self, [
            .reply(200, session()),
            .reply(402, apiError("insufficient_balance")),
            .reply(201, resultJson),
        ])
        try await h.start()
        h.model.show(h.model.firstPage)
        try await h.fromGallery(.front)
        try await h.sent()
        let f = try XCTUnwrap(h.failure)
        XCTAssertEqual(f.retry, .send)
        XCTAssertEqual(h.model.shots.count, 1, "the photos are kept to send again")
        h.model.retry(f)
        try await h.sent()
        XCTAssertEqual(h.done.count, 1)
        XCTAssertEqual(h.api.sent.count, 3)
        XCTAssertEqual(h.api.sent[2].fields, ["front"], "the same photos")
    }

    @MainActor
    func testARefusedCameraOffersTheSettingsAndOpensANewCamera() async throws {
        let h = try Harness(self, [.reply(200, session())])
        try await h.start()
        h.model.show(h.model.firstPage)
        h.model.openCamera(.front)
        let before = h.model.at.overlay
        h.model.cameraFailed("camera_denied")
        let f = try XCTUnwrap(h.failure)
        XCTAssertTrue(offersSettings(f))
        XCTAssertEqual(h.errors.map(\.code), ["camera_denied"])
        h.model.retry(f)
        guard case .camera(.front, _) = h.model.at.overlay else { return XCTFail("no camera") }
        XCTAssertNotEqual(h.model.at.overlay, before, "a new camera")
    }

    @MainActor
    func testAPictureThatCannotBeReadStaysOnThePage() async throws {
        let h = try Harness(self, [.reply(200, session())])
        try await h.start()
        h.model.show(h.model.firstPage)
        await h.ops.fail()
        await h.model.fromGallery(.front)
        let f = try XCTUnwrap(h.failure)
        XCTAssertEqual(f.code, "file_unreadable")
        XCTAssertEqual(f.retry, .page)
        h.model.retry(f)
        XCTAssertEqual(h.model.at, FlowAt(page: .prepare, overlay: nil))
    }

    @MainActor
    func testASessionThatCouldNotBeReachedIsCheckedAgain() async throws {
        let h = try Harness(self, [.drop, .reply(200, session())])
        try await h.start()
        let f = try XCTUnwrap(h.failure)
        XCTAssertEqual(f.code, "network")
        XCTAssertEqual(f.retry, .session)
        h.model.retry(f)
        try await waitUntil("the second check") { h.model.mode != nil }
        XCTAssertEqual(h.model.at, FlowAt(page: .welcome, overlay: nil))
        XCTAssertEqual(h.api.sent.count, 2)
    }

    @MainActor
    func testAnotherRefusalOfTheSessionReadsAsInvalid() async throws {
        let h = try Harness(self, [.reply(401, apiError("unauthorized"))])
        try await h.start()
        XCTAssertEqual(h.errors.map(\.code), ["session_invalid"])
    }

    @MainActor
    func testAnAnswerLostOnTheNetworkStillEndsOnTheResult() async throws {
        let h = try Harness(self, [
            .reply(200, session()),
            .drop,
            .reply(409, apiError("session_completed")),
        ])
        try await h.start()
        h.model.show(h.model.firstPage)
        try await h.fromGallery(.front)
        try await h.sent()
        XCTAssertEqual(h.done.count, 1)
        XCTAssertNil(h.done[0], "the photos went through, the answer was lost")
        XCTAssertEqual(h.model.at.overlay, .result(nil))
        XCTAssertTrue(h.errors.isEmpty)
    }

    // MARK: The photo check and leaving

    @MainActor
    func testThePhotoCheckGetsALighterCopyAndDeletesIt() async throws {
        let h = try Harness(self, [
            .reply(200, session()),
            .reply(200, ["checked": true, "issue": "glare"]),
        ], precheck: true)
        try await h.start()
        h.model.show(h.model.firstPage)
        await h.model.fromGallery(.front)
        let (_, image) = try h.reviewed()
        let answer = await h.model.checkPhoto(image, .front)
        XCTAssertEqual(answer, .glare)
        let call = try XCTUnwrap(h.api.sent.last)
        XCTAssertTrue(call.url.hasPrefix("https://api.example.com/v1/sessions/ses_abc/precheck?"))
        XCTAssertTrue(call.url.contains("document=passport"))
        XCTAssertTrue(call.url.contains("side=front"))
        let gone = await h.ops.discarded
        XCTAssertEqual(gone.count, 2, "the picked file and the check's copy")
        XCTAssertFalse(gone.contains(image.url), "the photo under review stays")
    }

    @MainActor
    func testLeavingTheFlowStopsTheUploadAndDeletesThePhotos() async throws {
        let h = try Harness(self, [
            .reply(200, session()),
            .drive { _, _ in try await forever() },
        ])
        try await h.start()
        h.model.show(h.model.firstPage)
        try await h.fromGallery(.front)
        let photo = try XCTUnwrap(h.model.shots[.front])
        try await waitUntil("the upload started") { h.api.sent.count == 2 }
        h.model.stop()
        try await waitUntil("the upload stopped") { h.api.sent[1].aborted }
        try await waitUntil("the photo deleted") { !FileManager.default.fileExists(atPath: photo.url.path) }
        XCTAssertTrue(h.errors.isEmpty, "leaving is no error")
        XCTAssertTrue(h.done.isEmpty)
    }

    // MARK: On the simulator

    @MainActor
    func testTheFlowShowsTheWelcomeOnTheSimulator() throws {
        let h = try Harness(self, [.reply(200, session())])
        var steps: [FlowStep] = []
        let flow = VerifNerFlow(
            model: h.model,
            options: h.model.options,
            callbacks: FlowCallbacks(onStep: { steps.append($0) })
        )
        _ = renderView(flow, CGSize(width: 390, height: 844), until: { h.model.mode != nil })
        XCTAssertEqual(h.model.at, FlowAt(page: .welcome, overlay: nil))
        XCTAssertEqual(steps, [.intro])
    }

    @MainActor
    func testTheViewControllerPresentsItselfFullScreen() {
        let vc = VerifNerViewController(sessionId: "ses_abc", clientToken: "vn_ct_tok")
        XCTAssertEqual(vc.modalPresentationStyle, .fullScreen)
        XCTAssertTrue(vc.isModalInPresentation)
    }
}
