import AVFoundation
import Combine
import SwiftUI
import UIKit

// Kept identical to the Flutter SDK (lib/src/ui/camera_screen.dart) and the
// React Native SDK (src/ui/CameraScreen.tsx).
//
// The camera: a 3:4 stage with the guide drawn over the preview, live hints
// under it and the shutter. Preview frames under the guide are scored a few
// times a second; the shutter lights up once the view is clean and steady,
// and unlocks after 8 s whatever the checks say, so a phone the checks do
// not get along with never blocks anyone. After the selfie, the head-turn
// challenge.
//
// The decisions are kept out of the view so they can be tested: the gate
// (`CaptureGate`), the shutter (`shutterEnabled`) and the challenge
// (`Challenge`). `CameraModel` runs them against the camera, and
// `CameraScreen` draws what it says. Unlike the Flutter SDK, which closes
// the camera when the app is inactive and opens it again, an interruption
// of the capture session (a call, another app taking the camera, Split
// View) only pauses the gate and the shutter; the camera is stopped in the
// background and started again on return, as there.

/// Before this the shutter waits for the checks; after it, it works
/// regardless.
let unlockAfter: TimeInterval = 8

/// Pause between two probes.
let probeGap: TimeInterval = 0.15

/// Probes in a row that could not be read before the gate gives up and
/// unlocks.
let probeFailures = 3

/// Pause between two steps of the head-turn challenge.
let challengeTick: TimeInterval = 0.1

/// The guide for what is photographed.
func guideFor(_ kind: Kind, _ doc: DocumentType) -> Guide {
    if kind == .selfie { return Guides.selfie }
    switch doc {
    case .cni: return Guides.cni
    case .cniOld: return Guides.cniOld
    case .passport: return Guides.passport
    }
}

/// The camera screen's title and its first instruction.
func cameraTexts(_ kind: Kind, _ doc: DocumentType) -> (title: Copy, instruction: Copy) {
    if kind == .selfie { return (.camSelfie, .placeFace) }
    if kind == .back { return (.camBack, .placeBack) }
    switch doc {
    case .passport: return (.camPassport, .placePassport)
    case .cniOld: return (.camOld, .placeOld)
    case .cni: return (.camFront, .placeCard)
    }
}

/// The hint for a frame problem.
func problemCopy(_ problem: FrameProblem) -> Copy {
    switch problem {
    case .dark: .dark
    case .glare: .glare
    case .blur: .blur
    }
}

/// The hint for a face problem.
func problemCopy(_ problem: FaceProblem) -> Copy {
    switch problem {
    case .noFace: .noFace
    case .manyFaces: .manyFaces
    case .faceFar: .faceFar
    case .faceClose: .faceClose
    case .faceOffCenter: .faceOffCenter
    }
}

/// Why the camera could not be used: `camera_denied` or
/// `camera_unavailable`, for `failureFor`.
func cameraErrorCode(_ error: any Error) -> String {
    (error as? CameraError)?.code ?? CameraError.unavailable.code
}

/// How the line under the stage reads.
enum StatusTone: Sendable, Equatable {
    /// An instruction.
    case plain
    /// Something to fix.
    case warn
    /// Going well.
    case ok
}

/// The line under the stage.
struct CameraStatus: Sendable, Equatable {
    /// What it says.
    let text: Copy
    /// Its colour.
    let tone: StatusTone

    init(_ text: Copy, _ tone: StatusTone = .plain) {
        self.text = text
        self.tone = tone
    }
}

/// The colour of the line under the stage.
func statusColor(_ tone: StatusTone) -> RGBA {
    switch tone {
    case .warn: RGBA(rgb: 0xFFCF7A)
    case .ok: RGBA(rgb: 0x7EE0A5)
    case .plain: RGBA(rgb: 0xFFFFFF)
    }
}

/// The guide's outline: green on a clean frame, amber on a bad one, a pale
/// white before any verdict.
func guideStroke(_ good: Bool?, _ p: Palette) -> RGBA {
    switch good {
    case true?: p.okDot
    case false?: RGBA(rgb: 0xF5A524)
    case nil: RGBA(rgb: 0xFFFFFF, alpha: 0xA6 / 255)
    }
}

/// Whether the shutter works: the camera is running and not interrupted,
/// nothing is under way, and the view is clean and steady or the wait is
/// over.
func shutterEnabled(ready: Bool, busy: Bool, challenging: Bool, lit: Bool, unlocked: Bool) -> Bool {
    ready && !busy && !challenging && (lit || unlocked)
}

/// What the gate shows.
struct GateState: Sendable, Equatable {
    /// The line under the stage.
    var status = CameraStatus(.starting)
    /// The last frame was clean (true), had a problem (false), or there is
    /// no verdict (nil).
    var good: Bool?
    /// Clean and steady: the shutter lights up.
    var lit = false
    /// The wait is over, or the checks gave up: the shutter works anyway.
    var unlocked = false
}

/// A probe's reading: the frame's scores (nil when it could not be read)
/// and, with a face finder, the face's problem.
struct GateProbe: Sendable, Equatable {
    /// Nil when the frame could not be read.
    let quality: FrameQuality?
    /// Nil without a face finder.
    let face: FaceProbe?
}

/// The selfie's face check on one frame.
struct FaceProbe: Sendable, Equatable {
    /// Nil: one face, well placed.
    let problem: FaceProblem?
    /// The frame could not be read.
    let unreadable: Bool
}

/// What the gate loop does after a probe.
enum GateStep: Sendable, Equatable {
    /// Probe again after `probeGap`.
    case next
    /// Steady with auto-capture: take the photo now, and stop probing.
    case shoot
    /// The frames cannot be read: the shutter is unlocked, and probing
    /// stops.
    case stop
}

/// The live quality gate: turns each probe into the hint, the guide's
/// colour, the shutter's light and, with auto-capture, the moment to shoot.
final class CaptureGate {
    /// What is photographed.
    let kind: Kind
    /// Take the document once the view is steady.
    let autoCapture: Bool
    /// The first instruction.
    let instruction: Copy
    /// What the screen shows.
    var state = GateState()
    private let stability = Stability()
    private var failures = 0

    init(kind: Kind, doc: DocumentType, autoCapture: Bool) {
        self.kind = kind
        self.autoCapture = autoCapture
        instruction = cameraTexts(kind, doc).instruction
    }

    /// The camera is running: the instruction, and a new streak.
    func opened() {
        stability.reset()
        failures = 0
        state.status = CameraStatus(instruction)
    }

    /// The wait is over.
    func unlock() {
        state.unlocked = true
    }

    /// The camera was interrupted: no verdict, no light, a new streak.
    func pause() {
        stability.reset()
        failures = 0
        state.good = nil
        state.lit = false
        state.status = CameraStatus(instruction)
    }

    /// Reads one probe.
    func read(_ probe: GateProbe) -> GateStep {
        guard let q = probe.quality, probe.face?.unreadable != true else {
            failures += 1
            if failures >= probeFailures {
                state.unlocked = true
                state.good = nil
                state.status = CameraStatus(instruction)
                return .stop
            }
            return .next
        }
        failures = 0
        // In the dark the detector sees nothing: light comes first.
        let problem: Copy? = q.problem == .dark
            ? .dark
            : (probe.face?.problem.map(problemCopy) ?? q.problem.map(problemCopy))
        let steady = stability.pushClean(clean: problem == nil)
        let streak = stability.count
        let ready = problem == nil && (steady || streak >= 2)
        state.good = problem == nil
        state.lit = ready
        if let problem {
            state.status = CameraStatus(problem, .warn)
        } else if kind == .selfie {
            state.status = CameraStatus(ready ? .selfieReady : .hold, .ok)
        } else if autoCapture {
            if steady {
                state.status = CameraStatus(.autoShot, .ok)
                return .shoot
            }
            state.status = streak > 1 ? CameraStatus(.hold, .ok) : CameraStatus(instruction)
        } else {
            state.status = CameraStatus(ready ? .readyShoot : .hold, .ok)
        }
        return .next
    }
}

/// The sentence for a direction of the challenge.
func liveCopy(_ direction: Direction) -> Copy {
    switch direction {
    case .left: .liveLeft
    case .right: .liveRight
    case .up: .liveUp
    }
}

/// One step of the challenge.
struct ChallengeTick: Sendable, Equatable {
    /// The arrow shown; nil before the first and after the last.
    let direction: Direction?
    /// 0...1 within the current direction.
    let progress: Double
    /// The new sentence when the direction changed, else nil.
    let status: Copy?
    /// Take a frame now.
    let grab: Bool
    /// The challenge is over.
    let done: Bool
}

/// Paces the head-turn challenge on the open selfie camera: an arrow and a
/// sentence per direction, a thin progress line, a small frame every few
/// hundred milliseconds. Never two frames at once, so a slow phone just
/// sends fewer. Nothing is judged here; the API reads the head pose on each
/// frame against the selfie.
final class Challenge {
    /// The directions asked, in order.
    let directions: [Direction]
    private let burst: Burst
    private var shown: Direction?

    init(_ directions: [Direction]) {
        self.directions = directions
        burst = Burst(challenge: directions, start: 0)
    }

    /// What to do `elapsed` seconds after the start, given whether a frame
    /// is still being encoded and how many are kept.
    func tick(_ elapsed: TimeInterval, inFlight: Bool, kept: Int) -> ChallengeTick {
        let s = burst.tick(elapsed)
        var status: Copy?
        if s.direction != shown {
            shown = s.direction
            status = s.direction.map(liveCopy)
        }
        return ChallengeTick(
            direction: s.direction,
            progress: s.progress,
            status: status,
            grab: s.capture && !inFlight && kept < maxFrames,
            done: s.done
        )
    }

    /// What goes up with the selfie: the challenge as the frames show it.
    func burst(frames: [String], mirrored: Bool) -> LivenessBurst {
        LivenessBurst(challenge: asSeen(directions, mirrored: mirrored), frames: frames)
    }
}

/// Where the arrow sits from the stage's centre: beside the oval, on the
/// side the person turns to (the preview is a mirror), or above it.
func arrowOffset(_ direction: Direction, stage: CGSize) -> CGSize {
    switch direction {
    case .up: CGSize(width: 0, height: -0.42 * stage.height)
    case .left: CGSize(width: -0.38 * stage.width, height: 0)
    case .right: CGSize(width: 0.38 * stage.width, height: 0)
    }
}

/// The challenge on screen: the direction asked and its progress.
struct LiveState: Sendable, Equatable {
    /// Nil before the first arrow.
    let direction: Direction?
    /// 0...1.
    let progress: Double
}

// MARK: - The camera

/// What a camera screen needs of a camera: `Camera`, or a fake in tests.
@MainActor
protocol ScreenCamera: AnyObject {
    /// The preview, filling its bounds ("cover").
    var view: UIView { get }
    /// The capture session, for its interruptions; nil for a fake.
    var session: AVCaptureSession? { get }
    /// The latest preview frame; nil before the first or after `stop()`.
    var latestFrame: CameraFrame? { get }
    /// Opens the camera; throws a `CameraError`.
    func start() async throws
    /// Stops the camera.
    func stop() async
    /// A full-size photo; throws `CameraError.captureFailed`.
    func takePhoto() async throws -> ImageFile
}

extension Camera: ScreenCamera {
    var view: UIView { preview }
    var session: AVCaptureSession? { preview.previewLayer.session }
}

/// The time the camera screen runs on: the device's, or a test's.
struct CameraClock: Sendable {
    /// Seconds on a clock that only goes forward.
    let now: @Sendable () -> TimeInterval
    /// Waits; returns early when the task is cancelled.
    let sleep: @Sendable (TimeInterval) async -> Void

    /// The device's clock.
    static let system = CameraClock(
        now: { ProcessInfo.processInfo.systemUptime },
        sleep: { try? await Task.sleep(nanoseconds: UInt64(max(0, $0) * 1_000_000_000)) }
    )
}

/// The frames of a challenge, collected while it runs.
@MainActor
private final class Grabs {
    var frames: [String] = []
    var inFlight = false
    var mirrored = false
}

/// Runs the camera screen: opens the camera, polls the gate, takes the
/// photo and runs the challenge. The view only draws what it publishes.
@MainActor
final class CameraModel: ObservableObject {
    /// What is photographed.
    let kind: Kind
    /// The guide drawn and cropped to.
    let guide: Guide
    /// The camera.
    let camera: any ScreenCamera
    private let liveness: Bool
    private let faceModel: FaceModel
    private let clock: CameraClock
    private let gate: CaptureGate

    /// The camera is running.
    @Published private(set) var ready = false
    /// The hint, the guide's colour, the shutter's light.
    @Published private(set) var state: GateState
    /// A photo is being taken or prepared.
    @Published private(set) var busy = false
    /// The head-turn challenge, while it runs.
    @Published private(set) var live: LiveState?
    /// The capture session is interrupted.
    @Published private(set) var interrupted = false

    /// The stage the preview fills, in points; set by the view.
    var stage: CGSize?
    /// The photo work; set by the view from the flow.
    var ops: any ImageOps = NativeImageOps()
    /// The photo, and the burst after a selfie with the challenge.
    var onCaptured: (ImageFile, LivenessBurst?) -> Void = { _, _ in }
    /// `camera_unavailable`, `camera_denied` or `capture_failed`.
    var onError: (String) -> Void = { _ in }

    private var faces: FaceFinder?
    private var session = 0
    private var opening = false
    private var wanted = false
    private var firing = false
    private var done = false
    private var started = false
    private var unlockTask: Task<Void, Never>?
    private var gateTask: Task<Void, Never>?

    init(
        kind: Kind,
        doc: DocumentType,
        autoCapture: Bool,
        liveness: Bool,
        faceModel: FaceModel,
        camera: any ScreenCamera,
        clock: CameraClock = .system
    ) {
        self.kind = kind
        guide = guideFor(kind, doc)
        self.camera = camera
        self.liveness = liveness
        self.faceModel = faceModel
        self.clock = clock
        gate = CaptureGate(kind: kind, doc: doc, autoCapture: autoCapture)
        state = gate.state
    }

    /// Whether the shutter works now.
    var shutterWorks: Bool {
        shutterEnabled(
            ready: ready && !interrupted,
            busy: busy,
            challenging: live != nil,
            lit: state.lit,
            unlocked: state.unlocked
        )
    }

    /// The screen is shown: load the face finder and open the camera. Once.
    func appear() {
        guard !started else { return }
        started = true
        if kind == .selfie, faceModel != .off {
            let model = faceModel
            Task {
                let finder = await loadFaceFinder(model: model)
                if !self.done { self.faces = finder }
            }
        }
        wanted = true
        open()
    }

    /// The screen went away: everything stops, and the camera with it.
    func disappear() {
        done = true
        wanted = false
        unlockTask?.cancel()
        gateTask?.cancel()
        session += 1
        ready = false
        let camera = camera
        Task { await camera.stop() }
    }

    /// The app went to the background: the camera stops, unless a photo is
    /// under way.
    func background() {
        guard started, !done, !firing else { return }
        wanted = false
        // One still opening stops as soon as it is open.
        if ready {
            session += 1
            ready = false
            let camera = camera
            Task { await camera.stop() }
        }
    }

    /// The app is back: the camera opens again.
    func foreground() {
        guard started, !done, !firing else { return }
        wanted = true
        if !ready { open() }
    }

    /// The capture session was interrupted: the gate pauses.
    func interruptionBegan() {
        guard !done else { return }
        interrupted = true
        gate.pause()
        state = gate.state
    }

    /// The capture session is back.
    func interruptionEnded() {
        interrupted = false
    }

    /// The shutter.
    func shoot() {
        guard shutterWorks else { return }
        snap()
    }

    private func open() {
        guard !opening else { return }
        opening = true
        Task {
            do {
                try await camera.start()
            } catch {
                opening = false
                if !done { onError(cameraErrorCode(error)) }
                return
            }
            opening = false
            guard !done, wanted else {
                // Sent to the background, or closed, while it opened.
                await camera.stop()
                return
            }
            session += 1
            let mine = session
            // An interruption that began in the background may never be
            // said to end: the session says whether it still holds.
            interrupted = camera.session?.isInterrupted ?? false
            ready = true
            gate.opened()
            state = gate.state
            if unlockTask == nil {
                let clock = clock
                unlockTask = Task {
                    await clock.sleep(unlockAfter)
                    guard !Task.isCancelled, !self.done else { return }
                    self.gate.unlock()
                    self.state = self.gate.state
                }
            }
            runGate(mine)
        }
    }

    private func close() async {
        session += 1
        ready = false
        await camera.stop()
    }

    private func alive(_ mine: Int) -> Bool {
        !done && mine == session && !firing
    }

    /// The live gate: the latest frame, cropped to the guide, scored; again.
    private func runGate(_ mine: Int) {
        gateTask?.cancel()
        let clock = clock
        gateTask = Task { [weak self] in
            while true {
                guard let self, self.alive(mine) else { return }
                if !self.interrupted, let stage = self.stage, let frame = self.camera.latestFrame {
                    let guide = self.guide
                    let finder = self.faces
                    let probe = await Task.detached(priority: .userInitiated) {
                        let face = finder.map { f -> FaceProbe in
                            let r = probeFace(frame, stage: stage, guide: guide, finder: f)
                            return FaceProbe(problem: r.problem, unreadable: r.unreadable)
                        }
                        return GateProbe(quality: probeQuality(frame, stage: stage, guide: guide), face: face)
                    }.value
                    guard self.alive(mine), !self.interrupted else { continue }
                    let step = self.gate.read(probe)
                    self.state = self.gate.state
                    switch step {
                    case .next: break
                    case .shoot:
                        self.snap()
                        return
                    case .stop:
                        return
                    }
                }
                await clock.sleep(probeGap)
            }
        }
    }

    private func snap() {
        guard !firing, ready, !interrupted else { return }
        firing = true
        busy = true
        Task { await capture() }
    }

    private func capture() async {
        let ops = ops
        // Documents are cropped to the guide; the selfie keeps the whole
        // frame.
        let crop = kind != .selfie ? stage.map { CropGuide(stage: $0, guide: guide) } : nil
        do {
            let photo = try await camera.takePhoto()
            let out: ImageFile
            var burst: LivenessBurst?
            if kind == .selfie, liveness {
                // The frontal shot is the reference; the burst that follows
                // is measured against it.
                let prepared = Task { try await prepareUpload(photo, ops, crop: crop, ownSource: true) }
                busy = false
                burst = await challenge()
                if !done { busy = true }
                await close()
                out = try await prepared.value
            } else {
                await close()
                out = try await prepareUpload(photo, ops, crop: crop, ownSource: true)
            }
            if !done {
                onCaptured(out, burst)
            } else {
                await ops.discard(out.url)
            }
        } catch {
            if !done { onError(CameraError.captureFailed.code) }
        }
    }

    private func challenge() async -> LivenessBurst {
        let run = Challenge(pickChallenge())
        let ops = ops
        let start = clock.now()
        let grabs = Grabs()
        var pending: [Task<Void, Never>] = []
        gate.state.good = nil
        gate.state.lit = false
        gate.state.status = CameraStatus(.liveIntro)
        state = gate.state
        live = LiveState(direction: nil, progress: 0)
        while !done {
            let t = run.tick(clock.now() - start, inFlight: grabs.inFlight, kept: grabs.frames.count)
            if let text = t.status {
                gate.state.status = CameraStatus(text)
                state = gate.state
            }
            live = LiveState(direction: t.direction, progress: t.progress)
            // An interrupted camera repeats its last frame: none is taken.
            if t.grab, !interrupted, let frame = camera.latestFrame {
                grabs.inFlight = true
                if frame.mirrored { grabs.mirrored = true }
                pending.append(Task {
                    if let b64 = await livenessFrame(frame, ops) { grabs.frames.append(b64) }
                    grabs.inFlight = false
                })
            }
            if t.done { break }
            await clock.sleep(challengeTick)
        }
        for p in pending {
            await p.value
        }
        if !done {
            live = nil
            gate.state.status = CameraStatus(.liveDone, .ok)
            state = gate.state
        }
        return run.burst(frames: grabs.frames, mirrored: grabs.mirrored)
    }
}

// MARK: - The view

/// The camera screen: the preview under the guide, the hint, the shutter
/// and, for documents, the gallery. It opens the camera when it appears and
/// stops it when it goes; the flow shows it over the page it came from.
///
/// Inputs: `kind` (front, back or selfie), `doc` (the document, for its
/// guide and texts; a card's back is a `.cni`), `autoCapture` (documents
/// are taken once steady), `liveness` (the head-turn challenge after the
/// selfie), `faceModel` (the selfie's face detector; `.off` for none).
///
/// Callbacks, each called at most once and never after the screen went:
/// - `onCaptured(image, burst)`: the photo, cropped to the guide for a
///   document and compressed, the camera already stopped; the flow owns the
///   file. `burst` is the challenge's frames after a selfie with
///   `liveness`, as taken: the client drops one under `minFrames`.
/// - `onError(code)`: `camera_denied`, `camera_unavailable` (the simulator
///   lands here) or `capture_failed`, for `failureFor`.
/// - `onBack`: the back button.
/// - `onGallery`: the gallery button, shown for documents when set.
struct CameraScreen: View {
    /// What is photographed.
    let kind: Kind
    /// The document, for its guide.
    let doc: DocumentType
    /// Offer the gallery (documents only).
    var onGallery: (() -> Void)?
    /// Leave the camera.
    let onBack: () -> Void
    /// The photo, and the burst after a selfie with the challenge.
    let onCaptured: (ImageFile, LivenessBurst?) -> Void
    /// `camera_unavailable`, `camera_denied` or `capture_failed`.
    let onError: (String) -> Void

    @StateObject private var model: CameraModel
    @Environment(\.flow) private var flow

    /// The camera screen. `camera` and `clock` are replaced in tests.
    init(
        kind: Kind,
        doc: DocumentType,
        autoCapture: Bool,
        liveness: Bool,
        faceModel: FaceModel,
        onGallery: (() -> Void)? = nil,
        onBack: @escaping () -> Void,
        onCaptured: @escaping (ImageFile, LivenessBurst?) -> Void,
        onError: @escaping (String) -> Void,
        camera: (@MainActor (CameraFacing) -> any ScreenCamera)? = nil,
        clock: CameraClock = .system
    ) {
        self.kind = kind
        self.doc = doc
        self.onGallery = onGallery
        self.onBack = onBack
        self.onCaptured = onCaptured
        self.onError = onError
        let facing: CameraFacing = kind == .selfie ? .front : .back
        _model = StateObject(wrappedValue: CameraModel(
            kind: kind,
            doc: doc,
            autoCapture: autoCapture,
            liveness: liveness,
            faceModel: faceModel,
            camera: camera?(facing) ?? Camera(facing: facing),
            clock: clock
        ))
    }

    var body: some View {
        // The latest callbacks, so a parent's new closures are the ones
        // called.
        let _ = keepCallbacks()
        let white = RGBA(rgb: 0xFFFFFF)
        let texts = cameraTexts(kind, doc)
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                IconBtn(xml: VnIcons.back, label: flow.t(.back), onTap: onBack, color: white)
                    .frame(width: 44, alignment: .leading)
                Txt(
                    flow.t(texts.title), size: 17, weight: .bold, color: RGBA(rgb: 0xFFFFFF, alpha: 0xD9 / 255),
                    align: .center, header: true
                )
                .frame(maxWidth: .infinity)
                Color.clear.frame(width: 44, height: 1)
            }
            .padding(.horizontal, 16)
            .frame(height: 60)
            ScrollView {
                VStack(spacing: 0) {
                    stage
                    statusLine
                    if kind != .selfie {
                        Txt(
                            flow.t(.turnHint), size: 13, color: RGBA(rgb: 0xFFFFFF, alpha: 0x9E / 255),
                            align: .center, height: 18
                        )
                        .frame(maxWidth: 320)
                        .padding(.bottom, 6)
                    }
                    controls
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 16)
            }
        }
        .background(RGBA(rgb: 0x070506).color.ignoresSafeArea())
        .onAppear {
            model.ops = flow.ops ?? NativeImageOps()
            model.appear()
        }
        .onDisappear { model.disappear() }
        .onReceive(notifications(UIApplication.didEnterBackgroundNotification)) { _ in model.background() }
        .onReceive(notifications(UIApplication.willEnterForegroundNotification)) { _ in model.foreground() }
        .onReceive(notifications(.AVCaptureSessionWasInterrupted, model.camera.session)) { _ in
            model.interruptionBegan()
        }
        .onReceive(notifications(.AVCaptureSessionInterruptionEnded, model.camera.session)) { _ in
            model.interruptionEnded()
        }
    }

    private func keepCallbacks() {
        model.onCaptured = onCaptured
        model.onError = onError
    }

    private func notifications(_ name: Notification.Name, _ object: AnyObject? = nil) -> AnyPublisher<Void, Never> {
        NotificationCenter.default.publisher(for: name, object: object)
            .map { _ in () }
            .receive(on: DispatchQueue.main)
            .eraseToAnyPublisher()
    }

    private var stage: some View {
        let p = flow.palette
        let white = RGBA(rgb: 0xFFFFFF)
        return GeometryReader { geo in
            let size = geo.size
            let cut = guideRect(size, model.guide)
            ZStack {
                Color.black
                PreviewHost(view: model.camera.view)
                    .opacity(model.ready ? 1 : 0)
                    .accessibilityHidden(true)
                GuideMask(cut: cut, oval: model.guide.oval)
                    .fill(RGBA(rgb: 0x070506, alpha: 0x9E / 255).color, style: FillStyle(eoFill: true))
                GuideHole(cut: cut, oval: model.guide.oval)
                    .stroke(guideStroke(model.state.good, p).color, lineWidth: model.guide.oval ? 5 : 3)
                if let direction = model.live?.direction {
                    Text(arrow(for: direction))
                        .font(.system(size: 64))
                        .foregroundColor(white.color)
                        .shadow(color: .black.opacity(0.5), radius: 6, x: 0, y: 2)
                        .frame(height: 72)
                        .offset(arrowOffset(direction, stage: size))
                        .accessibilityHidden(true)
                }
                if let live = model.live {
                    VStack {
                        Spacer(minLength: 0)
                        ZStack(alignment: .leading) {
                            Rounded(radius: 2).fill(RGBA(rgb: 0xFFFFFF, alpha: 0x40 / 255).color)
                            Rounded(radius: 2)
                                .fill(p.okDot.color)
                                .frame(width: size.width * 0.76 * CGFloat(min(max(live.progress, 0), 1)))
                        }
                        .frame(height: 4)
                        .padding(.horizontal, size.width * 0.12)
                        .padding(.bottom, 10)
                    }
                    .accessibilityHidden(true)
                }
                if model.busy {
                    RGBA(rgb: 0x000000, alpha: 0x59 / 255).color
                    Spinner(color: white)
                }
            }
            .onAppear { model.stage = size }
            .onChange(of: size) { model.stage = $0 }
        }
        .aspectRatio(3 / 4, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .frame(maxWidth: 440)
    }

    private var statusLine: some View {
        let text = flow.t(model.state.status.text)
        return Txt(text, size: 17, weight: .semibold, color: statusColor(model.state.status.tone), align: .center, height: 24)
            .announcesChanges(text)
            .frame(maxWidth: 360, minHeight: 52, alignment: .top)
            .padding(.top, 16)
    }

    private var controls: some View {
        let white = RGBA(rgb: 0xFFFFFF)
        let enabled = model.shutterWorks
        return HStack(spacing: 0) {
            Group {
                if let onGallery, kind != .selfie {
                    Tap(onTap: onGallery, pressedOpacity: 0.7) {
                        VStack(spacing: 4) {
                            Ico(VnIcons.image, width: 22, color: white)
                                .frame(width: 48, height: 48)
                                .background(Circle().fill(RGBA(rgb: 0xFFFFFF, alpha: 0x24 / 255).color))
                            Txt(
                                flow.t(.gallery), size: 12, weight: .semibold,
                                color: RGBA(rgb: 0xFFFFFF, alpha: 0xB3 / 255), maxLines: 1
                            )
                        }
                    }
                }
            }
            .frame(width: 56)
            Spacer(minLength: 0)
            Tap(onTap: enabled ? { model.shoot() } : nil, label: flow.t(.shutter), pressedScale: 0.94) {
                Ico(VnIcons.scan, width: 28, color: RGBA(rgb: 0x0A0A0A))
                    .frame(width: 76, height: 76)
                    .background(Circle().fill(white.color))
                    .overlay(
                        Circle().strokeBorder(
                            (model.state.lit ? flow.palette.okDot : RGBA(rgb: 0xFFFFFF, alpha: 0x59 / 255)).color,
                            lineWidth: 4
                        )
                    )
                    .opacity(enabled ? 1 : 0.4)
            }
            Spacer(minLength: 0)
            Color.clear.frame(width: 56, height: 1)
        }
        .padding(EdgeInsets(top: 14, leading: 8, bottom: 26, trailing: 8))
        .frame(maxWidth: 360)
    }
}

/// The camera's preview view, as it is.
private struct PreviewHost: UIViewRepresentable {
    let view: UIView

    func makeUIView(context: Context) -> UIView { view }

    func updateUIView(_ uiView: UIView, context: Context) {}
}

/// The cut-out: an oval, or a rectangle with corners of at most 16 points.
private func holePath(_ cut: CGRect, oval: Bool) -> Path {
    if oval { return Path(ellipseIn: cut) }
    let r = min(16, min(cut.width / 2, cut.height / 2))
    return Path(roundedRect: cut, cornerRadius: r, style: .circular)
}

/// The dimmed area around the cut-out (filled even-odd).
private struct GuideMask: Shape {
    let cut: CGRect
    let oval: Bool

    func path(in rect: CGRect) -> Path {
        var p = Path(rect)
        p.addPath(holePath(cut, oval: oval))
        return p
    }
}

/// The cut-out's outline.
private struct GuideHole: Shape {
    let cut: CGRect
    let oval: Bool

    func path(in rect: CGRect) -> Path { holePath(cut, oval: oval) }
}

extension View {
    /// Has VoiceOver read `text` out when it changes, as the other SDKs'
    /// live regions do.
    func announcesChanges(_ text: String) -> some View {
        onChange(of: text) { new in
            if UIAccessibility.isVoiceOverRunning {
                UIAccessibility.post(notification: .announcement, argument: new)
            }
        }
    }
}
