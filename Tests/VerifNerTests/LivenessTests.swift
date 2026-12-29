// Kept in step with the React Native SDK's src/__tests__/liveness.test.ts.
import XCTest
@testable import VerifNer

private func ms(_ n: Double) -> TimeInterval { n / 1000 }

final class LivenessTests: XCTestCase {
    func testTheChallengeIsLeftAndRightInARandomOrder() {
        XCTAssertEqual(pickChallenge { 0.2 }, [.left, .right])
        XCTAssertEqual(pickChallenge { 0.9 }, [.right, .left])
    }

    func testTheBurstShowsEachDirectionInTurnTakesAFrameEveryFrameIntervalAndEnds() {
        let lead = leadTime * 1000, each = directionTime * 1000, tail = tailTime * 1000
        let b = Burst(challenge: [.right, .left], start: ms(1000))
        let start = b.tick(ms(1000))
        XCTAssertNil(start.direction)
        XCTAssertEqual(start.progress, 0)
        XCTAssertTrue(start.capture)
        XCTAssertFalse(start.done)
        XCTAssertFalse(b.tick(ms(1000 + 100)).capture, "too soon for another frame")
        let first = b.tick(ms(1000 + lead + 10))
        XCTAssertEqual(first.direction, .right)
        XCTAssertLessThan(first.progress, 0.05)
        let mid = b.tick(ms(1000 + lead + each / 2))
        XCTAssertEqual(mid.direction, .right)
        XCTAssertEqual(mid.progress, 0.5, accuracy: 0.01)
        XCTAssertEqual(b.tick(ms(1000 + lead + each + 10)).direction, .left)
        // The last arrow stays through the tail, and frames keep coming.
        let tailState = b.tick(ms(1000 + lead + 2 * each + tail / 2))
        XCTAssertEqual(tailState.direction, .left)
        XCTAssertFalse(tailState.done)
        let end = b.tick(ms(1000 + lead + 2 * each + tail))
        XCTAssertTrue(end.done)
        XCTAssertNil(end.direction)
        XCTAssertFalse(end.capture, "no frame once done")
    }

    func testFramesAreCappedAtWhatTheAPIAccepts() {
        let lead = leadTime * 1000, each = directionTime * 1000, tail = tailTime * 1000
        let frame = frameInterval * 1000
        let b = Burst(challenge: [.left, .right, .up], start: 0)
        var n = 0
        var t = 0.0
        while t < lead + 3 * each + tail {
            if b.tick(ms(t)).capture { n += 1 }
            t += frame / 2
        }
        XCTAssertLessThanOrEqual(n, maxFrames)
        XCTAssertGreaterThanOrEqual(n, 9)
        // Two directions: the whole burst fits in the cap, with frames into
        // the tail.
        let two = Burst(challenge: [.left, .right], start: 0)
        var last = 0.0
        var m = 0
        t = 0
        while t < lead + 2 * each + tail {
            if two.tick(ms(t)).capture {
                m += 1
                last = t
            }
            t += 50
        }
        XCTAssertEqual(m, maxFrames)
        XCTAssertGreaterThan(last, lead + 2 * each)
    }

    func testFramesFromAMirroredPreviewAreSentWithTheDirectionsTheyShow() {
        let lr: [Direction] = [.left, .right]
        XCTAssertEqual(asSeen(lr, mirrored: false), lr)
        XCTAssertEqual(asSeen(lr, mirrored: true), [.right, .left])
        XCTAssertEqual(asSeen([.up, .left], mirrored: true), [.up, .right])
    }

    func testTheBurstGoesUpAsTheAPIExpectsIt() throws {
        let json = LivenessBurst(challenge: [.left], frames: ["a"]).json
        XCTAssertEqual(json["challenge"] as? [String], ["left"])
        XCTAssertEqual(json["frames"] as? [String], ["a"])
    }
}
