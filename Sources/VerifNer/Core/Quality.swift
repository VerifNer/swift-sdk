// Kept identical to @verifner/web (src/quality.ts), the React Native SDK
// (src/core/quality.ts) and the Flutter SDK (lib/src/core/quality.dart).
//
// Frame quality, pure functions over grayscale bytes. The thresholds mirror
// the server's blur gate (Laplacian variance), so a frame the SDK accepts is
// one the API will not reject as unreadable.

/// Luma of an RGBA buffer, row-major, one byte per pixel.
func toGray(_ rgba: [UInt8], width: Int, height: Int) -> [UInt8] {
    let n = width * height
    return [UInt8](unsafeUninitializedCapacity: n) { out, count in
        rgba.withUnsafeBufferPointer { src in
            var p = 0
            for i in 0..<n {
                let v = (Int(src[p]) * 77 + Int(src[p + 1]) * 150 + Int(src[p + 2]) * 29) >> 8
                out[i] = UInt8(truncatingIfNeeded: v)
                p += 4
            }
        }
        count = n
    }
}

/// Variance of the 3×3 Laplacian. Higher is sharper; flat images score
/// near 0.
func sharpness(_ gray: [UInt8], width: Int, height: Int) -> Double {
    if width < 3 || height < 3 { return 0 }
    return gray.withUnsafeBufferPointer { g in
        var sum = 0.0
        var sumSq = 0.0
        var n = 0
        for y in 1..<(height - 1) {
            let row = y * width
            for x in 1..<(width - 1) {
                let i = row + x
                let l = 4 * Int(g[i]) - Int(g[i - 1]) - Int(g[i + 1]) - Int(g[i - width]) - Int(g[i + width])
                sum += Double(l)
                sumSq += Double(l * l)
                n += 1
            }
        }
        let mean = sum / Double(n)
        return sumSq / Double(n) - mean * mean
    }
}

/// Fraction of pixels blown out to near white: specular glare on a
/// laminated card.
func glare(_ gray: [UInt8], threshold: Int = 250) -> Double {
    if gray.isEmpty { return 0 }
    var hot = 0
    for v in gray where Int(v) >= threshold {
        hot += 1
    }
    return Double(hot) / Double(gray.count)
}

/// Mean luma, to refuse frames shot in the dark.
func brightness(_ gray: [UInt8]) -> Double {
    if gray.isEmpty { return 0 }
    var s = 0
    for v in gray {
        s += Int(v)
    }
    return Double(s) / Double(gray.count)
}

/// What is wrong with a frame.
enum FrameProblem: String, Sendable, Equatable {
    /// Too soft to read.
    case blur
    /// A reflection washes part of it out.
    case glare
    /// Too dark.
    case dark
}

/// A frame's scores, and the problem to show the person.
struct FrameQuality: Sendable, Equatable {
    /// See `sharpness(_:width:height:)`.
    let sharpness: Double
    /// See `glare(_:threshold:)`.
    let glare: Double
    /// See `brightness(_:)`.
    let brightness: Double
    /// Nil when the frame is good.
    let problem: FrameProblem?
}

/// The gates.
struct QualityThresholds: Sendable, Equatable {
    /// Same floor as the API's blur gate, measured on a ~320 px wide crop.
    var minSharpness: Double = 12
    /// The most of the frame that may be blown out.
    var maxGlare: Double = 0.04
    /// The least mean luma.
    var minBrightness: Double = 40
}

/// The default gates, the same as the other SDKs.
let defaultQuality = QualityThresholds()

/// Scores a grayscale frame and names its worst problem, dark first.
func assess(_ gray: [UInt8], width: Int, height: Int, _ q: QualityThresholds = defaultQuality) -> FrameQuality {
    let s = sharpness(gray, width: width, height: height)
    let g = glare(gray)
    let b = brightness(gray)
    let problem: FrameProblem? = b < q.minBrightness
        ? .dark
        : g > q.maxGlare
        ? .glare
        : s < q.minSharpness
        ? .blur
        : nil
    return FrameQuality(sharpness: s, glare: g, brightness: b, problem: problem)
}

/// Auto-capture gate: the last `need` assessments must all be clean. A
/// single good frame is luck; several in a row means the phone is held
/// still.
final class Stability {
    /// Clean frames needed in a row.
    let need: Int
    private var streak = 0

    /// Needs `need` clean frames in a row.
    init(_ need: Int = 6) {
        self.need = need
    }

    /// Adds a frame; true once the streak is long enough.
    func push(_ q: FrameQuality) -> Bool {
        pushClean(clean: q.problem == nil)
    }

    /// Adds a frame judged by more than its quality (the selfie's face checks
    /// too); true once the streak is long enough.
    func pushClean(clean: Bool) -> Bool {
        streak = clean ? streak + 1 : 0
        return streak >= need
    }

    /// Clean frames in a row so far.
    var count: Int { streak }

    /// Starts again.
    func reset() {
        streak = 0
    }
}
