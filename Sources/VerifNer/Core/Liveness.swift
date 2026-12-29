import Foundation

// Kept identical to @verifner/web (src/liveness.ts), the React Native SDK
// (src/core/liveness.ts) and the Flutter SDK (lib/src/core/liveness.dart).
//
// Active liveness: after the frontal selfie, the person is asked to turn
// their head in a random order while small frames are taken. The phone only
// paces the challenge and collects; the server reads the head pose on each
// frame against the selfie and judges the sequence (the `liveness` check).
// This file is the pure part: the challenge and its timing.

/// The person's own directions: `left` is towards their left shoulder.
public enum Direction: String, Sendable, Equatable, CaseIterable {
    /// Towards the person's left shoulder.
    case left
    /// Towards the person's right shoulder.
    case right
    /// Chin up.
    case up
}

/// How long each direction is shown, in seconds. A person needs about a
/// second to read the arrow, come back from the previous turn and turn the
/// other way: with 1.6 s per direction the second turn was reached only as
/// the burst ended.
let directionTime: TimeInterval = 2.2

/// How often a frame is taken.
let frameInterval: TimeInterval = 0.45

/// The API accepts up to 12 frames: (lead + 2 × direction + tail) / frame is 12.
let maxFrames = 12

/// The API wants at least three frames; a burst cut short (a very slow phone)
/// is simply not sent.
let minFrames = 3

/// A moment before the first instruction, so the first frames are neutral.
let leadTime: TimeInterval = 0.4

/// Frames keep coming this long after the last arrow: the last turn is
/// usually still in progress.
let tailTime: TimeInterval = 0.7

/// A random order of left and right. `up` is reserved.
func pickChallenge(_ random: () -> Double = { Double.random(in: 0..<1) }) -> [Direction] {
    random() < 0.5 ? [.left, .right] : [.right, .left]
}

/// What the challenge screen shows at one moment.
struct BurstState: Equatable {
    /// The direction to show now; nil before the first and after the last.
    let direction: Direction?
    /// 0...1 within the current direction.
    let progress: Double
    /// A frame is due now.
    let capture: Bool
    /// The burst is over.
    let done: Bool
}

/// Paces a challenge from `start`; `tick` says what to show and whether to
/// take a frame.
final class Burst {
    /// The directions, in order.
    let challenge: [Direction]
    /// When the burst began, in seconds on the caller's clock.
    let start: TimeInterval

    private var lastFrameAt: TimeInterval?
    private var frames = 0

    init(challenge: [Direction], start: TimeInterval) {
        self.challenge = challenge
        self.start = start
    }

    /// What to show at `now`, on the same clock as `start`.
    func tick(_ now: TimeInterval) -> BurstState {
        // Whole microseconds, as the other SDKs count, so the boundaries fall
        // on the same frames.
        let t = ((now - start) * 1_000_000).rounded()
        let lead = leadTime * 1_000_000
        let each = directionTime * 1_000_000
        let shown = lead + Double(challenge.count) * each
        let done = t >= shown + tailTime * 1_000_000
        let i = Int(((t - lead) / each).rounded(.down))
        // The last arrow stays up through the tail, so the person holds the
        // turn while the last frames are taken.
        let direction: Direction? = t < lead || done || challenge.isEmpty
            ? nil
            : challenge[min(i, challenge.count - 1)]
        let progress: Double
        if done {
            progress = 1
        } else if t < lead {
            progress = 0
        } else {
            let within = (t - lead).truncatingRemainder(dividingBy: each) / each
            progress = min(1, within + (i >= challenge.count ? 1 : 0))
        }
        var capture = false
        if !done, lastFrameAt.map({ now - $0 >= frameInterval - 1e-9 }) ?? true, frames < maxFrames {
            capture = true
            lastFrameAt = now
            frames += 1
        }
        return BurstState(direction: direction, progress: progress, capture: capture, done: done)
    }
}

/// The arrow for `direction` on a mirrored preview: the person's left is on
/// their left.
func arrow(for direction: Direction) -> String {
    switch direction {
    case .left: "←"
    case .right: "→"
    case .up: "↑"
    }
}

/// The challenge as the frames show it. The API reads each turn in image
/// coordinates of an unmirrored picture, like the selfie; frames copied from
/// a mirrored preview show every left turn as a right one, so the directions
/// sent are swapped to match them.
func asSeen(_ challenge: [Direction], mirrored: Bool) -> [Direction] {
    guard mirrored else { return challenge }
    return challenge.map { d in
        switch d {
        case .left: .right
        case .right: .left
        case .up: .up
        }
    }
}

/// What goes up with the selfie as the `liveness` field.
public struct LivenessBurst: Sendable, Equatable {
    /// The directions, as the frames show them.
    public let challenge: [Direction]
    /// Small JPEGs, base64, in the order they were taken.
    public let frames: [String]

    /// The challenge shown and the frames taken meanwhile.
    public init(challenge: [Direction], frames: [String]) {
        self.challenge = challenge
        self.frames = frames
    }

    /// The API's `liveness` field.
    var json: [String: Any] {
        ["challenge": challenge.map(\.rawValue), "frames": frames]
    }
}
