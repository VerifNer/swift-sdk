import AVFoundation
import CoreMedia
import UIKit

// Kept in step with the React Native SDK (src/adapters/vision-camera.tsx,
// src/camera/types.ts) and the Flutter SDK (lib/src/camera/adapter.dart and
// the camera half of lib/src/ui/camera_screen.dart), which do this through
// a camera library.
//
// The camera the screens use: the back camera for documents, the front one
// for the selfie, a preview that fills its stage ("cover", so the guide's
// geometry in Guides.swift holds), preview frames for the quality gate and
// the face checks about four times a second, and full-size photos written
// to the SDK's folder in the app's temporary directory. As in the other
// SDKs:
// - Photos follow the screen, upright in portrait, never the phone's
//   posture: held flat over a card, the phone may think it is sideways.
// - A selfie is saved as the camera saw it, not as a mirror; only the
//   preview is one. Frames are unmirrored too, so the liveness challenge
//   goes as asked.
// - 4:3 photos, near 2048 × 1536 where the phone offers a choice, flash
//   off, no zoom.
// All AVFoundation work runs on one serial queue, off the main thread.

/// Which camera.
enum CameraFacing: Sendable, Equatable {
    /// The back camera: documents.
    case back
    /// The front camera: the selfie.
    case front

    var position: AVCaptureDevice.Position {
        switch self {
        case .back: .back
        case .front: .front
        }
    }
}

/// Why the camera could not be used or took no photo, with the codes the
/// error screen knows (`failureFor`).
struct CameraError: Error, Equatable {
    /// `camera_denied`, `camera_unavailable` or `capture_failed`.
    let code: String

    /// The person refused the camera, now or earlier.
    static let denied = CameraError(code: "camera_denied")
    /// No camera (the simulator), or it would not start.
    static let unavailable = CameraError(code: "camera_unavailable")
    /// The photo could not be taken or written.
    static let captureFailed = CameraError(code: "capture_failed")
}

/// What to do about the camera permission.
enum CameraAccess: Sendable, Equatable {
    /// Granted.
    case granted
    /// Never asked: ask.
    case ask
    /// Refused, or restricted by the device's owner.
    case denied
}

/// What to do about a permission `status`.
func cameraAccess(_ status: AVAuthorizationStatus) -> CameraAccess {
    switch status {
    case .authorized: .granted
    case .notDetermined: .ask
    case .denied, .restricted: .denied
    @unknown default: .denied
    }
}

/// The camera to open: the first facing the way asked, else any other, as
/// in the Flutter SDK. Nil when there is none.
func chooseCamera<T>(_ facing: CameraFacing, among cameras: [(position: AVCaptureDevice.Position, camera: T)]) -> T? {
    cameras.first { $0.position == facing.position }?.camera ?? cameras.first?.camera
}

/// Quarter turns clockwise that make a buffer upright on a portrait screen,
/// from its connection's rotation angle (0 landscape, as the sensor reads;
/// 90 portrait, what `Camera` asks for).
func quarterTurns(rotationAngle: Double) -> Int {
    let a = Int((rotationAngle / 90).rounded())
    return (((1 - a) % 4) + 4) % 4
}

/// The rotation angle of a video orientation, as iOS 17 counts it.
func rotationAngle(_ orientation: AVCaptureVideoOrientation) -> Double {
    switch orientation {
    case .landscapeRight: 0
    case .portrait: 90
    case .landscapeLeft: 180
    case .portraitUpsideDown: 270
    @unknown default: 90
    }
}

/// The pixel format the preview frames are asked in: full-range YUV, whose
/// Y plane is the luma as it is, else BGRA. Nil when neither is offered.
func streamFormat(_ available: [OSType]) -> OSType? {
    for f in [kCVPixelFormatType_420YpCbCr8BiPlanarFullRange, kCVPixelFormatType_32BGRA] where available.contains(f) {
        return f
    }
    return nil
}

/// The photo size wanted, as in the React Native SDK: a 4:3 photo near
/// 2–3 MP is plenty once cropped to 1600 px, and quick to write.
let wantedPhoto = CMVideoDimensions(width: 2048, height: 1536)

/// The smallest of `supported` at least `wanted` on both edges, else the
/// largest. Nil when there is none.
func photoDimensions(_ supported: [CMVideoDimensions], wanted: CMVideoDimensions = wantedPhoto) -> CMVideoDimensions? {
    func area(_ d: CMVideoDimensions) -> Int { Int(d.width) * Int(d.height) }
    let long = max(wanted.width, wanted.height)
    let short = min(wanted.width, wanted.height)
    let enough = supported.filter { max($0.width, $0.height) >= long && min($0.width, $0.height) >= short }
    return enough.min { area($0) < area($1) } ?? supported.max { area($0) < area($1) }
}

/// Lets a frame through every `interval` seconds of the camera's clock.
struct FrameThrottle: Sendable, Equatable {
    /// Seconds between two frames kept.
    let interval: Double
    private var last: Double?

    init(interval: Double) {
        self.interval = interval
    }

    /// Whether the frame stamped `time` is kept. A clock that goes back
    /// starts again.
    mutating func admit(_ time: Double) -> Bool {
        guard time.isFinite else { return true }
        if let last, time >= last, time - last < interval { return false }
        last = time
        return true
    }
}

/// Seconds between two preview frames kept: about four a second, the pace
/// of the quality gate.
let previewFrameInterval = 0.25

/// Turns `connection` upright for a portrait screen where it can and makes
/// it unmirrored; answers the rotation angle it then has.
@discardableResult
func setPortrait(_ connection: AVCaptureConnection, unmirrored: Bool) -> Double {
    if unmirrored, connection.isVideoMirroringSupported {
        connection.automaticallyAdjustsVideoMirroring = false
        connection.isVideoMirrored = false
    }
    if #available(iOS 17, *) {
        if connection.isVideoRotationAngleSupported(90) {
            connection.videoRotationAngle = 90
        }
        return connection.videoRotationAngle
    }
    if connection.isVideoOrientationSupported {
        connection.videoOrientation = .portrait
    }
    return rotationAngle(connection.videoOrientation)
}

/// The camera, for one screen: open it with `start()`, put `preview` under
/// the guide, read `latestFrame` for the checks, take the photo with
/// `takePhoto()`, and `stop()` it when the screen goes. The host app needs
/// `NSCameraUsageDescription` in its Info.plist.
@MainActor
final class Camera {
    /// Which camera this is.
    let facing: CameraFacing
    /// What the camera sees, filling its bounds ("cover"). The front
    /// camera's is a mirror.
    let preview: CameraPreview
    private let engine: CameraEngine

    /// The camera facing `facing`; photos are written to `directory`.
    /// Nothing starts until `start()`.
    init(facing: CameraFacing, directory: URL = NativeImage.defaultDirectory, frameInterval: Double = previewFrameInterval) {
        self.facing = facing
        engine = CameraEngine(facing: facing, directory: directory, frameInterval: frameInterval)
        preview = CameraPreview(session: engine.session)
    }

    deinit {
        engine.stop()
    }

    /// Asks for the camera when it was never asked, then opens it and starts
    /// the preview and the frames. Throws `CameraError.unavailable` when
    /// there is no camera (the simulator) or it does not start, and
    /// `CameraError.denied` when the person refuses it. Starting again after
    /// `stop()` resumes.
    func start() async throws {
        guard CameraEngine.hasCamera(facing) else { throw CameraError.unavailable }
        switch cameraAccess(AVCaptureDevice.authorizationStatus(for: .video)) {
        case .granted:
            break
        case .denied:
            throw CameraError.denied
        case .ask:
            guard await AVCaptureDevice.requestAccess(for: .video) else { throw CameraError.denied }
        }
        try await engine.start()
        preview.orient()
    }

    /// Stops the camera; `latestFrame` is nil until it starts again.
    func stop() async {
        await engine.halt()
    }

    /// The latest preview frame kept, at most about a quarter of a second
    /// old while the camera runs; nil before the first or after `stop()`.
    var latestFrame: CameraFrame? {
        engine.latestFrame
    }

    /// A full-size photo, upright as displayed in portrait (its EXIF
    /// orientation says so; `width` and `height` are as displayed), never
    /// mirrored. The flow owns the file: `prepareUpload(…, ownSource: true)`
    /// deletes it. Throws `CameraError.captureFailed`.
    func takePhoto() async throws -> ImageFile {
        try await engine.capture()
    }
}

/// A view showing what a camera sees, filling its bounds.
final class CameraPreview: UIView {
    override class var layerClass: AnyClass {
        AVCaptureVideoPreviewLayer.self
    }

    /// The preview layer.
    var previewLayer: AVCaptureVideoPreviewLayer {
        // `layerClass` makes it so.
        layer as! AVCaptureVideoPreviewLayer
    }

    init(session: AVCaptureSession) {
        super.init(frame: .zero)
        backgroundColor = .black
        previewLayer.videoGravity = .resizeAspectFill
        previewLayer.session = session
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    /// Upright in portrait, like the photos. The front camera stays a
    /// mirror (AVFoundation's default for a preview).
    func orient() {
        guard let connection = previewLayer.connection else { return }
        setPortrait(connection, unmirrored: false)
    }
}

/// The AVFoundation side of `Camera`.
///
/// `@unchecked Sendable`: the session, its outputs and the queue-only state
/// below are only configured, started and stopped on `queue`, and
/// AVFoundation calls the frame delegate on `queue` too. What other threads
/// read (the latest frame, the photos in flight) is behind `lock`. The
/// session itself is handed once to the preview layer on the main thread,
/// which AVFoundation documents as safe while the queue configures it.
final class CameraEngine: NSObject, @unchecked Sendable {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "com.verifner.camera")
    private let facing: CameraFacing
    private let directory: URL
    private let videoOutput = AVCaptureVideoDataOutput()
    private let photoOutput = AVCapturePhotoOutput()

    // On `queue` only.
    private var configured = false
    private var throttle: FrameThrottle
    private var turns = 0
    private var mirrored = false
    private var photoSize: CMVideoDimensions?

    // Behind `lock`.
    private let lock = NSLock()
    private var latest: CameraFrame?
    private var captures: [Int64: PhotoCapture] = [:]

    init(facing: CameraFacing, directory: URL, frameInterval: Double) {
        self.facing = facing
        self.directory = directory
        throttle = FrameThrottle(interval: frameInterval)
        super.init()
    }

    /// The phone's cameras, wide-angle, with the way they face.
    static func cameras() -> [(position: AVCaptureDevice.Position, camera: AVCaptureDevice)] {
        AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera],
            mediaType: .video,
            position: .unspecified
        )
        .devices
        .map { (position: $0.position, camera: $0) }
    }

    /// Whether there is a camera to open for `facing`.
    static func hasCamera(_ facing: CameraFacing) -> Bool {
        chooseCamera(facing, among: cameras()) != nil
    }

    var latestFrame: CameraFrame? {
        locked { latest }
    }

    func start() async throws {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, any Error>) in
            queue.async {
                do {
                    try self.configure()
                    if !self.session.isRunning { self.session.startRunning() }
                    guard self.session.isRunning else { throw CameraError.unavailable }
                    done.resume()
                } catch {
                    done.resume(throwing: error)
                }
            }
        }
    }

    /// Stops the session, without waiting.
    func stop() {
        queue.async { self.stopNow() }
    }

    /// Stops the session, and waits for it.
    func halt() async {
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            queue.async {
                self.stopNow()
                done.resume()
            }
        }
    }

    private func stopNow() {
        if session.isRunning { session.stopRunning() }
        locked { latest = nil }
    }

    func capture() async throws -> ImageFile {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<ImageFile, any Error>) in
            queue.async {
                guard self.session.isRunning else {
                    done.resume(throwing: CameraError.captureFailed)
                    return
                }
                let settings = self.photoSettings()
                let id = settings.uniqueID
                let capture = PhotoCapture(directory: self.directory, continuation: done) { [weak self] in
                    guard let self else { return }
                    self.locked { self.captures[id] = nil }
                }
                // The photo output keeps a weak reference to its delegate.
                self.locked { self.captures[id] = capture }
                self.photoOutput.capturePhoto(with: settings, delegate: capture)
            }
        }
    }

    private func configure() throws {
        if configured { return }
        guard let device = chooseCamera(facing, among: Self.cameras()),
              let input = try? AVCaptureDeviceInput(device: device)
        else { throw CameraError.unavailable }

        session.beginConfiguration()
        if session.canSetSessionPreset(.photo) {
            session.sessionPreset = .photo
        }
        guard session.canAddInput(input) else {
            session.commitConfiguration()
            throw CameraError.unavailable
        }
        session.addInput(input)
        guard session.canAddOutput(photoOutput), session.canAddOutput(videoOutput) else {
            session.removeInput(input)
            session.commitConfiguration()
            throw CameraError.unavailable
        }
        session.addOutput(photoOutput)
        session.addOutput(videoOutput)
        videoOutput.alwaysDiscardsLateVideoFrames = true
        if let format = streamFormat(videoOutput.availableVideoPixelFormatTypes) {
            videoOutput.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: format]
        }
        videoOutput.setSampleBufferDelegate(self, queue: queue)
        if let connection = videoOutput.connection(with: .video) {
            turns = quarterTurns(rotationAngle: setPortrait(connection, unmirrored: true))
            mirrored = connection.isVideoMirrored
        }
        if let connection = photoOutput.connection(with: .video) {
            setPortrait(connection, unmirrored: true)
        }
        session.commitConfiguration()

        if (try? device.lockForConfiguration()) != nil {
            if device.isFocusModeSupported(.continuousAutoFocus) {
                device.focusMode = .continuousAutoFocus
            }
            if device.isExposureModeSupported(.continuousAutoExposure) {
                device.exposureMode = .continuousAutoExposure
            }
            device.unlockForConfiguration()
        }
        if #available(iOS 16, *), let size = photoDimensions(device.activeFormat.supportedMaxPhotoDimensions) {
            photoOutput.maxPhotoDimensions = size
            photoSize = size
        }
        configured = true
    }

    private func photoSettings() -> AVCapturePhotoSettings {
        let settings = photoOutput.availablePhotoCodecTypes.contains(.jpeg)
            ? AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.jpeg])
            : AVCapturePhotoSettings()
        if photoOutput.supportedFlashModes.contains(.off) {
            settings.flashMode = .off
        }
        if #available(iOS 16, *), let photoSize {
            settings.maxPhotoDimensions = photoSize
        }
        // The output's own default: what the React Native SDK's camera
        // library uses. The photo is cut to 1600 px anyway.
        settings.photoQualityPrioritization = .balanced
        if #available(iOS 18, *), photoOutput.isShutterSoundSuppressionSupported {
            settings.isShutterSoundSuppressionEnabled = true
        }
        return settings
    }

    @discardableResult
    private func locked<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }
}

extension CameraEngine: AVCaptureVideoDataOutputSampleBufferDelegate {
    // On `queue`.
    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        let time = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sampleBuffer))
        guard throttle.admit(time),
              let pixels = CMSampleBufferGetImageBuffer(sampleBuffer),
              let frame = CameraFrame(pixelBuffer: pixels, quarterTurns: turns, mirrored: mirrored)
        else { return }
        locked { latest = frame }
    }
}

/// One photo being taken: writes it and answers once AVFoundation is done.
///
/// `@unchecked Sendable`: `result` is only touched by AVFoundation's
/// callbacks for this one capture, which it makes one after the other;
/// everything else is immutable.
private final class PhotoCapture: NSObject, AVCapturePhotoCaptureDelegate, @unchecked Sendable {
    private let directory: URL
    private let continuation: CheckedContinuation<ImageFile, any Error>
    private let finished: @Sendable () -> Void
    private var result: Result<ImageFile, any Error>?

    init(
        directory: URL,
        continuation: CheckedContinuation<ImageFile, any Error>,
        finished: @escaping @Sendable () -> Void
    ) {
        self.directory = directory
        self.continuation = continuation
        self.finished = finished
    }

    func photoOutput(
        _ output: AVCapturePhotoOutput,
        didFinishProcessingPhoto photo: AVCapturePhoto,
        error: (any Error)?
    ) {
        guard result == nil else { return }
        guard error == nil, let data = photo.fileDataRepresentation() else {
            result = .failure(CameraError.captureFailed)
            return
        }
        let file = NativeImage.outputDir(directory).appendingPathComponent("photo-\(UUID().uuidString).jpg")
        do {
            try data.write(to: file, options: .atomic)
            let size = try? NativeImage.size(file)
            result = .success(ImageFile(
                url: file,
                width: size.map { Int($0.width) },
                height: size.map { Int($0.height) }
            ))
        } catch {
            try? FileManager.default.removeItem(at: file)
            result = .failure(CameraError.captureFailed)
        }
    }

    func photoOutput(
        _ output: AVCapturePhotoOutput,
        didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings,
        error: (any Error)?
    ) {
        if error != nil, case let .success(image)? = result {
            // The capture failed after the photo was written: it goes.
            try? FileManager.default.removeItem(at: image.url)
            result = .failure(CameraError.captureFailed)
        }
        continuation.resume(with: result ?? .failure(CameraError.captureFailed))
        finished()
    }
}
