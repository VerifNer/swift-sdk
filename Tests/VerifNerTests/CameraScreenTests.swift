// The camera screen (UI/CameraScreen.swift). The Flutter and React Native
// SDKs test it only through the whole flow, where the gallery stands in for
// the camera (test/flow_widget_test.dart); here its decisions are pure and
// tested on their own, and the screen's model is driven against a fake
// camera, with synthetic frames and a clock the test moves.
import AVFoundation
import SwiftUI
import UIKit
import XCTest
@testable import VerifNer

// MARK: - Fakes

/// A sharp, evenly lit frame: a checkerboard of two greys, upright.
private func cleanFrame(width: Int = 480, height: Int = 640) -> CameraFrame {
    var b = [UInt8](repeating: 255, count: width * height * 4)
    for y in 0..<height {
        for x in 0..<width {
            let v: UInt8 = ((x / 8) + (y / 8)) % 2 == 0 ? 60 : 200
            let i = (y * width + x) * 4
            b[i] = v
            b[i + 1] = v
            b[i + 2] = v
        }
    }
    return CameraFrame(width: width, height: height, layout: .bgra8888, planes: [FramePlane(b, width * 4)])
}

/// A camera that serves `frame` while running; a small one, so a debug
/// build scores and encodes it quickly.
@MainActor
private final class FakeCamera: ScreenCamera {
    let view = UIView()
    var session: AVCaptureSession? { nil }
    var frame: CameraFrame? = cleanFrame(width: 120, height: 160)
    var startError: CameraError?
    var running = false
    var starts = 0

    var latestFrame: CameraFrame? { running ? frame : nil }

    func start() async throws {
        starts += 1
        if let startError { throw startError }
        running = true
    }

    func stop() async {
        running = false
    }

    func takePhoto() async throws -> ImageFile {
        guard running else { throw CameraError.captureFailed }
        return ImageFile(url: URL(fileURLWithPath: "/camera/shot.jpg"), width: 1536, height: 2048)
    }
}

/// Photo work stood in for: each crop is light enough at once.
private actor FakeOps: ImageOps {
    var regions: [CGRect] = []
    var discarded: [URL] = []
    var encoded = 0

    func crop(_ url: URL, region: CGRect, output: CGSize, quality: Double) async throws -> Cropped {
        regions.append(region)
        return Cropped(
            url: URL(fileURLWithPath: "/cache/crop\(regions.count).jpg"),
            width: Int(output.width),
            height: Int(output.height),
            bytes: 1024
        )
    }

    func size(_ url: URL) async throws -> CGSize { CGSize(width: 1536, height: 2048) }

    func encodeJpeg(_ rgba: [UInt8], width: Int, height: Int, quality: Double) async throws -> Data {
        encoded += 1
        return Data([1, 2, 3])
    }

    func discard(_ url: URL) async {
        discarded.append(url)
    }
}

/// A clock that moves only when something sleeps on it, ten times faster
/// than real time, so the work in flight still goes on meanwhile.
private final class TestTime: @unchecked Sendable {
    // `@unchecked`: `t` is only read and written behind `lock`.
    private let lock = NSLock()
    private var t: TimeInterval = 0

    var now: TimeInterval { lock.withLock { t } }

    var clock: CameraClock {
        CameraClock(
            now: { self.now },
            sleep: { d in
                self.lock.withLock { self.t += d }
                try? await Task.sleep(nanoseconds: UInt64(d * 100_000_000))
            }
        )
    }
}

/// What the screen handed back.
@MainActor
private final class Seen {
    var captured: [(ImageFile, LivenessBurst?)] = []
    var errors: [String] = []
}

/// Turns until `condition` holds: the first window on a cold simulator can
/// take many seconds to come up, so the limit is generous.
@MainActor
private func waitUntil(
    _ what: String,
    timeout: TimeInterval = 60,
    _ condition: () -> Bool
) async throws {
    let end = Date().addingTimeInterval(timeout)
    while !condition() {
        if Date() > end {
            XCTFail("timed out waiting for \(what)")
            return
        }
        try await Task.sleep(nanoseconds: 5_000_000)
    }
}

private let stage = CGSize(width: 300, height: 400)

private func probe(_ problem: FrameProblem? = nil, face: FaceProblem? = nil, finder: Bool = false) -> GateProbe {
    let b: Double = problem == .dark ? 10 : 130
    return GateProbe(
        quality: FrameQuality(sharpness: 100, glare: 0, brightness: b, problem: problem),
        face: finder ? FaceProbe(problem: face, unreadable: false) : nil
    )
}

private let unreadable = GateProbe(quality: nil, face: nil)

final class CameraScreenTests: XCTestCase {
    // MARK: What is shown

    func testEachDocumentHasItsGuideAndTheSelfieTheOval() {
        XCTAssertEqual(guideFor(.front, .cni), Guides.cni)
        XCTAssertEqual(guideFor(.back, .cni), Guides.cni)
        XCTAssertEqual(guideFor(.front, .cniOld), Guides.cniOld)
        XCTAssertEqual(guideFor(.front, .passport), Guides.passport)
        for doc in DocumentType.allCases {
            XCTAssertEqual(guideFor(.selfie, doc), Guides.selfie)
        }
    }

    func testTheTitleAndFirstInstructionFollowWhatIsPhotographed() {
        XCTAssertTrue(cameraTexts(.selfie, .passport) == (.camSelfie, .placeFace))
        XCTAssertTrue(cameraTexts(.back, .cni) == (.camBack, .placeBack))
        XCTAssertTrue(cameraTexts(.front, .passport) == (.camPassport, .placePassport))
        XCTAssertTrue(cameraTexts(.front, .cniOld) == (.camOld, .placeOld))
        XCTAssertTrue(cameraTexts(.front, .cni) == (.camFront, .placeCard))
    }

    func testCameraErrorsAreCodesTheErrorScreenSendsBackToTheCamera() {
        XCTAssertEqual(cameraErrorCode(CameraError.denied), "camera_denied")
        XCTAssertEqual(cameraErrorCode(CameraError.unavailable), "camera_unavailable")
        XCTAssertEqual(cameraErrorCode(URLError(.unknown)), "camera_unavailable", "anything else: unavailable")
        for code in ["camera_denied", "camera_unavailable", "capture_failed"] {
            XCTAssertEqual(failureFor(code).retry, .camera, code)
        }
    }

    func testTheColoursOfTheGuideAndTheHint() {
        let p = palette(.light, systemDark: false)
        XCTAssertEqual(guideStroke(true, p), p.okDot)
        XCTAssertEqual(guideStroke(false, p), RGBA(rgb: 0xF5A524))
        XCTAssertEqual(guideStroke(nil, p).alpha, 0xA6 / 255, accuracy: 1e-9)
        XCTAssertEqual(statusColor(.warn), RGBA(rgb: 0xFFCF7A))
        XCTAssertEqual(statusColor(.ok), RGBA(rgb: 0x7EE0A5))
        XCTAssertEqual(statusColor(.plain), RGBA(rgb: 0xFFFFFF))
    }

    // MARK: The shutter and the gate

    func testTheShutterWaitsForACleanSteadyViewOrTheWaitToEnd() {
        XCTAssertEqual(unlockAfter, 8)
        XCTAssertFalse(shutterEnabled(ready: true, busy: false, challenging: false, lit: false, unlocked: false))
        XCTAssertTrue(shutterEnabled(ready: true, busy: false, challenging: false, lit: true, unlocked: false))
        XCTAssertTrue(shutterEnabled(ready: true, busy: false, challenging: false, lit: false, unlocked: true))
        XCTAssertFalse(shutterEnabled(ready: false, busy: false, challenging: false, lit: true, unlocked: true))
        XCTAssertFalse(shutterEnabled(ready: true, busy: true, challenging: false, lit: true, unlocked: true))
        XCTAssertFalse(shutterEnabled(ready: true, busy: false, challenging: true, lit: true, unlocked: true))
    }

    func testTheGateSaysWhatToFixThenLightsTheShutterOnTheSecondCleanFrame() {
        let gate = CaptureGate(kind: .front, doc: .passport, autoCapture: false)
        XCTAssertEqual(gate.state.status, CameraStatus(.starting))
        gate.opened()
        XCTAssertEqual(gate.state.status, CameraStatus(.placePassport))

        XCTAssertEqual(gate.read(probe(.glare)), .next)
        XCTAssertEqual(gate.state.status, CameraStatus(.glare, .warn))
        XCTAssertEqual(gate.state.good, false)
        XCTAssertEqual(gate.read(probe(.blur)), .next)
        XCTAssertEqual(gate.state.status, CameraStatus(.blur, .warn))

        XCTAssertEqual(gate.read(probe()), .next)
        XCTAssertEqual(gate.state.status, CameraStatus(.hold, .ok))
        XCTAssertEqual(gate.state.good, true)
        XCTAssertFalse(gate.state.lit, "one clean frame is luck")
        XCTAssertEqual(gate.read(probe()), .next)
        XCTAssertEqual(gate.state.status, CameraStatus(.readyShoot, .ok))
        XCTAssertTrue(gate.state.lit)
        // Manual capture never shoots by itself.
        for _ in 0..<10 {
            XCTAssertEqual(gate.read(probe()), .next)
        }
        XCTAssertEqual(gate.read(probe(.dark)), .next)
        XCTAssertFalse(gate.state.lit, "a problem puts the light out")
    }

    func testAutoCaptureShootsAfterSixCleanFramesInARow() {
        let gate = CaptureGate(kind: .front, doc: .cni, autoCapture: true)
        gate.opened()
        XCTAssertEqual(gate.read(probe()), .next)
        XCTAssertEqual(gate.state.status, CameraStatus(.placeCard), "one clean frame: still the instruction")
        XCTAssertEqual(gate.read(probe()), .next)
        XCTAssertEqual(gate.state.status, CameraStatus(.hold, .ok))
        XCTAssertEqual(gate.read(probe(.blur)), .next, "a bad frame starts the streak again")
        for _ in 0..<5 {
            XCTAssertEqual(gate.read(probe()), .next)
        }
        XCTAssertEqual(gate.read(probe()), .shoot)
        XCTAssertEqual(gate.state.status, CameraStatus(.autoShot, .ok))
    }

    func testTheSelfieNeedsLightFirstThenOneWellPlacedFace() {
        let gate = CaptureGate(kind: .selfie, doc: .passport, autoCapture: true)
        gate.opened()
        XCTAssertEqual(gate.state.status, CameraStatus(.placeFace))
        XCTAssertEqual(gate.read(probe(.dark, face: .noFace, finder: true)), .next)
        XCTAssertEqual(gate.state.status, CameraStatus(.dark, .warn), "in the dark the detector sees nothing")
        _ = gate.read(probe(.blur, face: .faceFar, finder: true))
        XCTAssertEqual(gate.state.status, CameraStatus(.faceFar, .warn), "the face before the sharpness")
        _ = gate.read(probe(face: .manyFaces, finder: true))
        XCTAssertEqual(gate.state.status, CameraStatus(.manyFaces, .warn))
        _ = gate.read(probe(.glare))
        XCTAssertEqual(gate.state.status, CameraStatus(.glare, .warn), "no detector: the frame's own problem")
        _ = gate.read(probe(finder: true))
        XCTAssertEqual(gate.state.status, CameraStatus(.hold, .ok))
        // The selfie is always taken by hand, auto-capture or not.
        for _ in 0..<10 {
            XCTAssertEqual(gate.read(probe(finder: true)), .next)
        }
        XCTAssertEqual(gate.state.status, CameraStatus(.selfieReady, .ok))
        XCTAssertTrue(gate.state.lit)
    }

    func testEveryFaceProblemHasItsHint() {
        XCTAssertEqual(problemCopy(FaceProblem.noFace), .noFace)
        XCTAssertEqual(problemCopy(FaceProblem.manyFaces), .manyFaces)
        XCTAssertEqual(problemCopy(FaceProblem.faceFar), .faceFar)
        XCTAssertEqual(problemCopy(FaceProblem.faceClose), .faceClose)
        XCTAssertEqual(problemCopy(FaceProblem.faceOffCenter), .faceOffCenter)
        XCTAssertEqual(problemCopy(FrameProblem.dark), .dark)
    }

    func testFramesThatCannotBeReadThreeTimesInARowUnlockTheShutter() {
        let gate = CaptureGate(kind: .selfie, doc: .cni, autoCapture: false)
        gate.opened()
        XCTAssertEqual(gate.read(unreadable), .next)
        XCTAssertEqual(gate.read(GateProbe(quality: probe().quality, face: FaceProbe(problem: nil, unreadable: true))), .next)
        XCTAssertEqual(gate.read(probe()), .next, "a readable one starts the count again")
        XCTAssertEqual(gate.read(unreadable), .next)
        XCTAssertEqual(gate.read(unreadable), .next)
        XCTAssertFalse(gate.state.unlocked)
        XCTAssertEqual(gate.read(unreadable), .stop)
        XCTAssertTrue(gate.state.unlocked)
        XCTAssertNil(gate.state.good)
        XCTAssertEqual(gate.state.status, CameraStatus(.placeFace))
    }

    func testAPauseForgetsTheStreakAndTheLight() {
        let gate = CaptureGate(kind: .front, doc: .cni, autoCapture: true)
        gate.opened()
        for _ in 0..<5 {
            _ = gate.read(probe())
        }
        XCTAssertTrue(gate.state.lit)
        gate.pause()
        XCTAssertFalse(gate.state.lit)
        XCTAssertNil(gate.state.good)
        XCTAssertEqual(gate.state.status, CameraStatus(.placeCard))
        XCTAssertEqual(gate.read(probe()), .next, "the streak starts again")
    }

    // MARK: The challenge

    func testTheChallengeShowsEachDirectionOnceAndTakesAFrameEveryFewHundredMs() {
        let run = Challenge([.right, .left])
        var statuses: [Copy] = []
        var directions: [Direction?] = []
        var grabs = 0
        var t = 0.0
        var last: ChallengeTick?
        while t < 10 {
            let tick = run.tick(t, inFlight: false, kept: grabs)
            if let s = tick.status { statuses.append(s) }
            if directions.last != tick.direction { directions.append(tick.direction) }
            if tick.grab { grabs += 1 }
            last = tick
            if tick.done { break }
            t += challengeTick
        }
        XCTAssertEqual(statuses, [.liveRight, .liveLeft])
        XCTAssertEqual(directions, [nil, .right, .left, nil])
        XCTAssertEqual(last?.done, true)
        XCTAssertEqual(t, leadTime + 2 * directionTime + tailTime, accuracy: 1e-6)
        XCTAssertGreaterThanOrEqual(grabs, minFrames)
        XCTAssertLessThanOrEqual(grabs, maxFrames)
    }

    func testNoFrameIsTakenWhileOneIsEncodedOrOnceTwelveAreKept() {
        let busy = Challenge([.left, .right])
        XCTAssertFalse(busy.tick(0, inFlight: true, kept: 0).grab)
        let full = Challenge([.left, .right])
        XCTAssertFalse(full.tick(0, inFlight: false, kept: maxFrames).grab)
        let first = Challenge([.left, .right])
        XCTAssertTrue(first.tick(0, inFlight: false, kept: 0).grab)
        XCTAssertFalse(first.tick(0.1, inFlight: false, kept: 1).grab, "not before the next interval")
    }

    func testTheBurstGoesUpWithTheDirectionsTheFramesShow() {
        let run = Challenge([.left, .right])
        XCTAssertEqual(run.burst(frames: ["a"], mirrored: false), LivenessBurst(challenge: [.left, .right], frames: ["a"]))
        XCTAssertEqual(run.burst(frames: [], mirrored: true).challenge, [.right, .left])
        XCTAssertEqual(liveCopy(.left), .liveLeft)
        XCTAssertEqual(liveCopy(.right), .liveRight)
        XCTAssertEqual(liveCopy(.up), .liveUp)
    }

    func testTheArrowSitsOnTheSideTheHeadTurnsToOrAbove() {
        let s = CGSize(width: 300, height: 400)
        XCTAssertEqual(arrowOffset(.left, stage: s), CGSize(width: -114, height: 0))
        XCTAssertEqual(arrowOffset(.right, stage: s), CGSize(width: 114, height: 0))
        XCTAssertEqual(arrowOffset(.up, stage: s).height, -168, accuracy: 1e-9)
    }

    // MARK: The screen against a camera

    @MainActor
    private func model(
        _ kind: Kind,
        doc: DocumentType = .passport,
        autoCapture: Bool = false,
        liveness: Bool = false,
        camera: FakeCamera,
        ops: FakeOps,
        time: TestTime,
        seen: Seen
    ) -> CameraModel {
        let m = CameraModel(
            kind: kind, doc: doc, autoCapture: autoCapture, liveness: liveness, faceModel: .off,
            camera: camera, clock: time.clock
        )
        m.stage = stage
        m.ops = ops
        m.onCaptured = { seen.captured.append(($0, $1)) }
        m.onError = { seen.errors.append($0) }
        return m
    }

    @MainActor
    func testARefusedCameraIsCameraDeniedAndAMissingOneCameraUnavailable() async throws {
        for (error, code) in [(CameraError.denied, "camera_denied"), (CameraError.unavailable, "camera_unavailable")] {
            let camera = FakeCamera()
            camera.startError = error
            let seen = Seen()
            let m = model(.front, camera: camera, ops: FakeOps(), time: TestTime(), seen: seen)
            m.appear()
            defer { m.disappear() }
            try await waitUntil("the error") { !seen.errors.isEmpty }
            XCTAssertEqual(seen.errors, [code])
            XCTAssertFalse(m.ready)
            XCTAssertFalse(m.shutterWorks)
        }
    }

    @MainActor
    func testAutoCaptureTakesTheDocumentCutToItsGuideAndStopsTheCamera() async throws {
        let camera = FakeCamera()
        let ops = FakeOps()
        let seen = Seen()
        let m = model(.front, doc: .cni, autoCapture: true, camera: camera, ops: ops, time: TestTime(), seen: seen)
        m.appear()
        defer { m.disappear() }
        try await waitUntil("the photo") { !seen.captured.isEmpty }
        let (image, burst) = try XCTUnwrap(seen.captured.first)
        XCTAssertEqual(image.url.path, "/cache/crop1.jpg")
        XCTAssertNil(burst)
        XCTAssertFalse(camera.running, "the camera is released")
        XCTAssertFalse(m.ready)
        XCTAssertEqual(m.state.status, CameraStatus(.autoShot, .ok))
        let regions = await ops.regions
        XCTAssertEqual(regions, [cropRegion(stage, CGSize(width: 1536, height: 2048), Guides.cni)])
        let discarded = await ops.discarded
        XCTAssertEqual(discarded, [URL(fileURLWithPath: "/camera/shot.jpg")], "the camera's shot goes")
        XCTAssertEqual(seen.errors, [])
    }

    @MainActor
    func testTheSelfieIsTakenByHandThenTheChallengeSendsItsFrames() async throws {
        let camera = FakeCamera()
        let ops = FakeOps()
        let seen = Seen()
        let m = model(.selfie, autoCapture: true, liveness: true, camera: camera, ops: ops, time: TestTime(), seen: seen)
        m.appear()
        defer { m.disappear() }
        try await waitUntil("the shutter") { m.shutterWorks }
        XCTAssertTrue(seen.captured.isEmpty, "a selfie is never taken by itself")
        m.shoot()
        try await waitUntil("the challenge") { m.live != nil }
        XCTAssertFalse(m.shutterWorks, "no shutter during the challenge")
        try await waitUntil("the photo") { !seen.captured.isEmpty }
        let (image, burst) = try XCTUnwrap(seen.captured.first)
        let b = try XCTUnwrap(burst)
        XCTAssertTrue(b.challenge == [.left, .right] || b.challenge == [.right, .left])
        XCTAssertGreaterThanOrEqual(b.frames.count, minFrames)
        XCTAssertLessThanOrEqual(b.frames.count, maxFrames)
        XCTAssertEqual(image.url.path, "/cache/crop1.jpg")
        let regions = await ops.regions
        XCTAssertEqual(regions, [CGRect(x: 0, y: 0, width: 1536, height: 2048)], "the selfie keeps the whole frame")
        XCTAssertNil(m.live)
        XCTAssertEqual(m.state.status, CameraStatus(.liveDone, .ok))
        XCTAssertFalse(camera.running)
    }

    @MainActor
    func testAnInterruptionPausesTheGateAndTheShutter() async throws {
        let camera = FakeCamera()
        let seen = Seen()
        let m = model(.front, camera: camera, ops: FakeOps(), time: TestTime(), seen: seen)
        m.appear()
        defer { m.disappear() }
        try await waitUntil("the light") { m.state.lit }
        m.interruptionBegan()
        XCTAssertFalse(m.state.lit)
        XCTAssertNil(m.state.good)
        XCTAssertFalse(m.shutterWorks)
        m.shoot()
        try await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertTrue(seen.captured.isEmpty, "no photo while interrupted")
        XCTAssertFalse(m.state.lit, "nor any probe")
        m.interruptionEnded()
        try await waitUntil("the light again") { m.state.lit }
        XCTAssertTrue(m.shutterWorks)
    }

    @MainActor
    func testTheBackgroundStopsTheCameraAndTheReturnOpensItAgain() async throws {
        let camera = FakeCamera()
        let seen = Seen()
        let m = model(.back, doc: .cni, camera: camera, ops: FakeOps(), time: TestTime(), seen: seen)
        m.appear()
        try await waitUntil("the camera") { m.ready }
        m.background()
        XCTAssertFalse(m.ready)
        try await waitUntil("the camera stopped") { !camera.running }
        m.foreground()
        try await waitUntil("the camera again") { m.ready && camera.running }
        XCTAssertEqual(camera.starts, 2)
        m.disappear()
        try await waitUntil("the camera stopped for good") { !camera.running }
        m.foreground()
        try await Task.sleep(nanoseconds: 20_000_000)
        XCTAssertEqual(camera.starts, 2, "a screen that went never opens it again")
        XCTAssertEqual(seen.errors, [])
    }

    @MainActor
    func testOnTheSimulatorTheScreenFailsIntoCameraUnavailable() async throws {
        #if targetEnvironment(simulator)
            if CameraEngine.hasCamera(.back) || CameraEngine.hasCamera(.front) {
                throw XCTSkip("this simulator has a camera")
            }
            let seen = Seen()
            let screen = CameraScreen(
                kind: .front, doc: .cni, autoCapture: false, liveness: false, faceModel: .off,
                onGallery: {}, onBack: {},
                onCaptured: { seen.captured.append(($0, $1)) },
                onError: { seen.errors.append($0) }
            )
            let host = UIHostingController(rootView: screen)
            let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
            window.rootViewController = host
            window.isHidden = false
            defer { window.isHidden = true }
            try await waitUntil("the error") { !seen.errors.isEmpty }
            XCTAssertEqual(seen.errors, ["camera_unavailable"])
            XCTAssertTrue(seen.captured.isEmpty)
        #else
            throw XCTSkip("simulator only")
        #endif
    }
}
