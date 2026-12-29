// The camera's decisions, apart from the camera: the simulator has none, so
// AVFoundation itself is only checked to fail the way the error screen
// expects.
import AVFoundation
import CoreMedia
import XCTest
@testable import VerifNer

final class CameraTests: XCTestCase {
    func testAPermissionNeverAskedIsAskedARefusedOrRestrictedOneIsCameraDenied() {
        XCTAssertEqual(cameraAccess(.authorized), .granted)
        XCTAssertEqual(cameraAccess(.notDetermined), .ask)
        XCTAssertEqual(cameraAccess(.denied), .denied)
        XCTAssertEqual(cameraAccess(.restricted), .denied)
    }

    func testCameraErrorsAreCodesTheErrorScreenKnows() {
        XCTAssertEqual(CameraError.denied.code, "camera_denied")
        XCTAssertEqual(CameraError.unavailable.code, "camera_unavailable")
        XCTAssertEqual(CameraError.captureFailed.code, "capture_failed")
        for e in [CameraError.denied, .unavailable, .captureFailed] {
            XCTAssertEqual(failureFor(e.code).retry, .camera, e.code)
        }
    }

    func testTheCameraFacingTheWayAskedIsChosenElseAnyElseNone() {
        let both: [(position: AVCaptureDevice.Position, camera: String)] = [
            (position: .front, camera: "front"),
            (position: .back, camera: "back"),
        ]
        XCTAssertEqual(chooseCamera(.back, among: both), "back")
        XCTAssertEqual(chooseCamera(.front, among: both), "front")
        // A phone with one camera: that one, as the Flutter SDK does.
        XCTAssertEqual(chooseCamera(.front, among: [(position: .back, camera: "back")]), "back")
        XCTAssertNil(chooseCamera(.back, among: [(position: AVCaptureDevice.Position, camera: String)]()))
    }

    func testFramesAreTurnedUprightFromTheConnectionsRotationAngle() {
        // Portrait, what the camera asks for: already upright.
        XCTAssertEqual(quarterTurns(rotationAngle: 90), 0)
        // The sensor's own landscape: a quarter turn clockwise.
        XCTAssertEqual(quarterTurns(rotationAngle: 0), 1)
        XCTAssertEqual(quarterTurns(rotationAngle: 180), 3)
        XCTAssertEqual(quarterTurns(rotationAngle: 270), 2)
        XCTAssertEqual(quarterTurns(rotationAngle: 360), 1)
        // Before iOS 17 the orientation says the same.
        XCTAssertEqual(rotationAngle(.portrait), 90)
        XCTAssertEqual(rotationAngle(.landscapeRight), 0)
        XCTAssertEqual(rotationAngle(.landscapeLeft), 180)
        XCTAssertEqual(rotationAngle(.portraitUpsideDown), 270)
    }

    func testThePreviewFramesAreFullRangeYUVWhenOfferedElseBGRA() {
        let yuv = kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
        let bgra = kCVPixelFormatType_32BGRA
        let video = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        XCTAssertEqual(streamFormat([video, bgra, yuv]), yuv)
        XCTAssertEqual(streamFormat([video, bgra]), bgra)
        XCTAssertNil(streamFormat([video]))
    }

    func testThePhotoIsTheSmallestSizeAtLeast2048By1536ElseTheLargest() throws {
        func d(_ w: Int32, _ h: Int32) -> CMVideoDimensions { CMVideoDimensions(width: w, height: h) }
        func pair(_ x: CMVideoDimensions?) -> [Int32]? { x.map { [$0.width, $0.height] } }
        XCTAssertEqual(pair(photoDimensions([d(8064, 6048), d(4032, 3024), d(1920, 1440)])), [4032, 3024])
        XCTAssertEqual(pair(photoDimensions([d(2048, 1536), d(4032, 3024)])), [2048, 1536])
        // None large enough: the largest there is.
        XCTAssertEqual(pair(photoDimensions([d(1280, 960), d(1920, 1440)])), [1920, 1440])
        XCTAssertNil(photoDimensions([]))
    }

    func testAboutFourFramesASecondAreKept() {
        var t = FrameThrottle(interval: previewFrameInterval)
        // 30 frames a second for two seconds.
        var kept = 0
        for i in 0..<60 where t.admit(Double(i) / 30) {
            kept += 1
        }
        XCTAssertEqual(kept, 8)
        // A clock that starts again lets the next frame through.
        XCTAssertTrue(t.admit(0))
        XCTAssertFalse(t.admit(0.1))
        XCTAssertTrue(t.admit(.nan))
    }

    @MainActor
    func testOnTheSimulatorStartingSaysCameraUnavailable() async throws {
        #if targetEnvironment(simulator)
            if CameraEngine.hasCamera(.back) || CameraEngine.hasCamera(.front) {
                throw XCTSkip("this simulator has a camera")
            }
            let camera = Camera(facing: .back, directory: try scratchFolder(self))
            do {
                try await camera.start()
                XCTFail("no camera to start")
            } catch {
                XCTAssertEqual(error as? CameraError, .unavailable)
            }
            XCTAssertNil(camera.latestFrame)
            do {
                _ = try await camera.takePhoto()
                XCTFail("no photo without a camera")
            } catch {
                XCTAssertEqual(error as? CameraError, .captureFailed)
            }
            await camera.stop()
            XCTAssertEqual(camera.preview.previewLayer.videoGravity, .resizeAspectFill)
        #else
            throw XCTSkip("simulator only")
        #endif
    }
}
