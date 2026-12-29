import Foundation

// Kept identical to the React Native SDK (src/core/face.ts, with the cascade
// of src/core/facefinder-data.ts) and the Flutter SDK (lib/src/core/face.dart,
// assets/facefinder), themselves copied from @verifner/web (src/face.ts).
//
// Face detection for the selfie guide: is there exactly one face, big
// enough, centred in the oval. A port of pico.js by Nenad Markus (MIT,
// https://github.com/nenadmarkus/picojs) with its `facefinder` cascade (MIT,
// https://github.com/nenadmarkus/pico), shipped in the package as
// Resources/facefinder (licence beside it). Foundation only. If it cannot
// load, the selfie falls back to the sharpness and light checks alone.

/// Where the selfie's face detector comes from.
public enum FaceModel: Sendable, Hashable {
    /// The cascade that ships in the package, no download. The default.
    case builtin
    /// A cascade downloaded from this address, within ten seconds.
    case url(URL)
    /// No face detector: the selfie checks sharpness and light only.
    case off
}

/// The same cascade on cdn.verifner.com, as @verifner/web loads it.
let faceModelUrl = URL(string: "https://cdn.verifner.com/models/facefinder")!

/// How long a download may take before the selfie goes on without face
/// checks.
let faceModelTimeout: TimeInterval = 10

/// One hit: centre row and column, size, score (pico's tuple).
struct Detection: Sendable, Equatable {
    var row: Double
    var col: Double
    var size: Double
    var score: Double
}

/// Why a file is not a cascade.
enum CascadeError: Error, Equatable {
    /// Not a pico cascade at all (an HTML page served for a missing path).
    case notACascade
    /// The header is right but the trees do not fit the file.
    case truncated
}

/// A parsed pico cascade: binary trees of pixel comparisons.
struct Cascade: Sendable {
    /// Depth of every tree.
    let depth: Int
    /// Number of trees.
    let trees: Int
    /// Four codes (row, column, row, column) per node, `4 << depth` per tree;
    /// the first four of each tree are padding. Signed bytes in the file,
    /// kept as Float (exact) so the scan converts them to Double cheaply.
    let codes: [Float]
    /// Leaf outputs, `1 << depth` per tree.
    let preds: [Float]
    /// One running threshold per tree.
    let thresholds: [Float]
}

/// Builds the classifier from a cascade file. Throws a ``CascadeError`` on
/// anything that is not one.
func unpackCascade(_ data: Data) throws -> Cascade {
    let bytes = [UInt8](data)
    if bytes.count < 16 { throw CascadeError.notACascade }
    func u32(_ p: Int) -> UInt32 {
        UInt32(bytes[p]) | UInt32(bytes[p + 1]) << 8 | UInt32(bytes[p + 2]) << 16 | UInt32(bytes[p + 3]) << 24
    }
    // The first 8 bytes are the version and training data.
    var p = 8
    let tdepth = Int(Int32(bitPattern: u32(p)))
    p += 4
    let ntrees = Int(Int32(bitPattern: u32(p)))
    p += 4
    // A wrong file (an HTML page served for a missing path) must fail here,
    // not detect nonsense.
    if tdepth < 1 || tdepth > 12 || ntrees < 1 || ntrees > 5000 {
        throw CascadeError.notACascade
    }
    let pow2 = 1 << tdepth
    if bytes.count != 16 + ntrees * (4 * pow2 - 4 + 4 * pow2 + 4) {
        throw CascadeError.truncated
    }
    var codes = [Float](repeating: 0, count: ntrees * 4 * pow2)
    var preds = [Float](repeating: 0, count: ntrees * pow2)
    var thresholds = [Float](repeating: 0, count: ntrees)
    for t in 0..<ntrees {
        // Binary tests of the internal nodes; the first four codes are padding.
        let n = 4 * pow2 - 4
        for i in 0..<n {
            codes[t * 4 * pow2 + 4 + i] = Float(Int8(bitPattern: bytes[p + i]))
        }
        p += n
        for i in 0..<pow2 {
            preds[t * pow2 + i] = Float(bitPattern: u32(p))
            p += 4
        }
        thresholds[t] = Float(bitPattern: u32(p))
        p += 4
    }
    return Cascade(depth: tdepth, trees: ntrees, codes: codes, preds: preds, thresholds: thresholds)
}

/// The cascade over one image, borrowed for the length of a scan, so the
/// inner loop reads plain memory. Every read stays inside the image: a
/// window's centre is more than half its size from each edge, and a code
/// moves a sample at most 128/256 of the size away from the centre.
private struct Scorer {
    let codes: UnsafePointer<Float>
    let preds: UnsafePointer<Float>
    let thresholds: UnsafePointer<Float>
    let pixels: UnsafePointer<UInt8>
    let depth: Int
    let trees: Int
    let ldim: Int

    /// Scores a window centred at (r, c) of size s. Positive: a face.
    /// The window size stays fractional, as in pico.js: only each sampled
    /// position is truncated. The sum is kept in a Double, as JavaScript and
    /// Dart do, over the cascade's Float32 values.
    ///
    /// Written for a Debug build too (pointers, wrapping integer operators,
    /// concrete conversions): the cross-check test sends every window through
    /// all 468 trees, and the first, plainer version took over four minutes
    /// there.
    func score(_ r: Int, _ c: Int, _ s: Double) -> Double {
        let codes = self.codes, preds = self.preds, thresholds = self.thresholds, pixels = self.pixels
        let depth = self.depth, trees = self.trees, ldim = self.ldim
        let r8 = Double(r &* 256)
        let c8 = Double(c &* 256)
        let pow2 = 1 &<< depth
        var root = 0
        var o = 0.0
        var i = 0
        while i < trees {
            var idx = 1
            var j = 0
            while j < depth {
                let k = root &+ 4 &* idx
                let a = pixels[(Int(r8 + Double(codes[k]) * s) &>> 8) &* ldim
                    &+ (Int(c8 + Double(codes[k &+ 1]) * s) &>> 8)]
                let b = pixels[(Int(r8 + Double(codes[k &+ 2]) * s) &>> 8) &* ldim
                    &+ (Int(c8 + Double(codes[k &+ 3]) * s) &>> 8)]
                idx = 2 &* idx &+ (a <= b ? 1 : 0)
                j &+= 1
            }
            o += Double(preds[pow2 &* i &+ idx &- pow2])
            if o <= Double(thresholds[i]) { return -1 }
            root &+= 4 &* pow2
            i &+= 1
        }
        return o - Double(thresholds[trees &- 1])
    }
}

/// How the classifier slides over an image.
struct ScanParams: Sendable, Equatable {
    /// Step between windows, as a share of their size.
    var shiftFactor: Double
    /// Smallest window, in pixels.
    var minSize: Double
    /// Largest window, in pixels.
    var maxSize: Double
    /// Growth from one scale to the next.
    var scaleFactor: Double
}

/// Slides the classifier over a grayscale image (`rows` × `cols`, one byte
/// per pixel, row after row) at growing scales. A buffer smaller than the
/// size it is said to have, or scales that would never grow (a frame a few
/// pixels wide), find nothing.
func runCascade(
    _ gray: [UInt8],
    rows: Int,
    cols: Int,
    cascade: Cascade,
    _ p: ScanParams
) -> [Detection] {
    guard rows > 0, cols > 0, gray.count >= rows * cols, p.minSize > 0, p.scaleFactor > 1 else { return [] }
    var out: [Detection] = []
    gray.withUnsafeBufferPointer { pixels in
        cascade.codes.withUnsafeBufferPointer { codes in
            cascade.preds.withUnsafeBufferPointer { preds in
                cascade.thresholds.withUnsafeBufferPointer { thresholds in
                    let scorer = Scorer(
                        codes: codes.baseAddress!,
                        preds: preds.baseAddress!,
                        thresholds: thresholds.baseAddress!,
                        pixels: pixels.baseAddress!,
                        depth: cascade.depth,
                        trees: cascade.trees,
                        ldim: cols
                    )
                    var scale = p.minSize
                    while scale <= p.maxSize {
                        let step = Int(max(p.shiftFactor * scale, 1))
                        let offset = Int(scale / 2 + 1)
                        var r = offset
                        while r <= rows - offset {
                            var c = offset
                            while c <= cols - offset {
                                let q = scorer.score(r, c, scale)
                                if q > 0 {
                                    out.append(Detection(row: Double(r), col: Double(c), size: scale, score: q))
                                }
                                c += step
                            }
                            r += step
                        }
                        scale *= p.scaleFactor
                    }
                }
            }
        }
    }
    return out
}

private func iou(_ a: Detection, _ b: Detection) -> Double {
    let overR = max(0, min(a.row + a.size / 2, b.row + b.size / 2) - max(a.row - a.size / 2, b.row - b.size / 2))
    let overC = max(0, min(a.col + a.size / 2, b.col + b.size / 2) - max(a.col - a.size / 2, b.col - b.size / 2))
    return overR * overC / (a.size * a.size + b.size * b.size - overR * overC)
}

/// Non-maximum suppression: overlapping hits become one detection, their
/// scores summed.
func cluster(_ dets: [Detection], threshold: Double = 0.2) -> [Detection] {
    // Swift's sort is stable, like JavaScript's: equal scores keep their order.
    let sorted = dets.sorted { $0.score > $1.score }
    var taken = [Bool](repeating: false, count: sorted.count)
    var out: [Detection] = []
    for i in sorted.indices {
        if taken[i] { continue }
        var r = 0.0, c = 0.0, s = 0.0, q = 0.0
        var n = 0
        for j in i..<sorted.count where iou(sorted[i], sorted[j]) > threshold {
            taken[j] = true
            r += sorted[j].row
            c += sorted[j].col
            s += sorted[j].size
            q += sorted[j].score
            n += 1
        }
        out.append(Detection(row: r / Double(n), col: c / Double(n), size: s / Double(n), score: q))
    }
    return out
}

/// Keeps the last few frames' detections, so one missed frame does not flip
/// the message.
struct DetectionMemory {
    private var frames: [[Detection]]
    private var i = 0

    /// Remembers `size` frames.
    init(_ size: Int = 5) {
        frames = Array(repeating: [], count: max(size, 1))
    }

    /// Adds a frame's hits and returns those of the frames remembered.
    @discardableResult
    mutating func push(_ dets: [Detection]) -> [Detection] {
        frames[i] = dets
        i = (i + 1) % frames.count
        return frames.flatMap { $0 }
    }
}

/// Above this clustered score a detection counts as a face (pico's webcam
/// demo uses 50).
let faceScore: Double = 50

/// What the person should fix.
enum FaceProblem: String, Sendable, Equatable {
    /// No face in the frame.
    case noFace
    /// More than one.
    case manyFaces
    /// Too far: come closer.
    case faceFar
    /// Too close: move back.
    case faceClose
    /// Not in the oval.
    case faceOffCenter
}

/// What the person should fix, from the faces found in a frame of the whole
/// stage (`width` × `height`), given the oval guide centred in it (`span`
/// of the stage's width, `ratio` width over height). Nil: one face, the
/// right size, in the oval.
func faceProblem(
    _ faces: [Detection],
    width: Double,
    height: Double,
    span: Double,
    ratio: Double
) -> FaceProblem? {
    let real = faces.filter { $0.score >= faceScore }
    guard let f = real.first else { return .noFace }
    if real.count > 1 { return .manyFaces }
    let ovalW = width * span
    let ovalH = ovalW / ratio
    // pico's box is the face itself, a little narrower than the head the
    // oval frames.
    if f.size < ovalW * 0.42 { return .faceFar }
    if f.size > ovalW * 1.05 { return .faceClose }
    if abs(f.col - width / 2) > ovalW * 0.18 || abs(f.row - height / 2) > ovalH * 0.16 {
        return .faceOffCenter
    }
    return nil
}

/// Finds faces in grayscale frames.
final class FaceFinder: @unchecked Sendable {
    // `@unchecked`: the cascade is immutable, and the memory, the only
    // mutable state, is only touched behind the lock; the compiler cannot
    // see a lock guarding a `var`. One finder is shared by every caller of
    // `loadFaceFinder`, as in the other SDKs.
    private let cascade: Cascade
    private let lock = NSLock()
    private var memory = DetectionMemory()

    /// A finder from a cascade file; throws a ``CascadeError`` if it is not
    /// one.
    init(bytes: Data) throws {
        cascade = try unpackCascade(bytes)
    }

    /// Faces in a grayscale frame (`width` × `height`, one byte per pixel,
    /// row after row), clustered and smoothed over the last frames.
    func detect(_ gray: [UInt8], width: Int, height: Int) -> [Detection] {
        let small = Double(min(width, height))
        let dets = runCascade(
            gray,
            rows: height,
            cols: width,
            cascade: cascade,
            ScanParams(shiftFactor: 0.1, minSize: (small * 0.15).rounded(), maxSize: small, scaleFactor: 1.1)
        )
        // As in pico's own demo: merge the raw hits of the last frames, then
        // cluster, then threshold.
        let merged = lock.withLock { memory.push(dets) }
        return cluster(merged, threshold: 0.2)
    }
}

/// The cascade file that ships in the package, or nil if it cannot be read.
func builtinCascade() -> Data? {
    guard let url = Bundle.module.url(forResource: "facefinder", withExtension: nil) else { return nil }
    return try? Data(contentsOf: url)
}

/// The whole file, or an error after `timeout`: a server that never answers
/// must not hold the selfie. The request is cancelled when the time is up.
private func download(_ url: URL, timeout: TimeInterval, transport: any Transport) async throws -> Data {
    try await withThrowingTaskGroup(of: Data.self) { group in
        group.addTask {
            let r = try await transport.send(URLRequest(url: url), body: nil, onSent: nil)
            guard r.status == 200 else { throw URLError(.badServerResponse) }
            return r.body
        }
        group.addTask {
            try await Task.sleep(nanoseconds: UInt64(max(timeout, 0) * 1_000_000_000))
            throw URLError(.timedOut)
        }
        defer { group.cancelAll() }
        guard let bytes = try await group.next() else { throw URLError(.unknown) }
        return bytes
    }
}

private func makeFinder(_ model: FaceModel, timeout: TimeInterval, transport: any Transport) async -> FaceFinder? {
    let bytes: Data?
    switch model {
    case .builtin:
        bytes = builtinCascade()
    case let .url(url):
        bytes = try? await download(url, timeout: timeout, transport: transport)
    case .off:
        bytes = nil
    }
    guard let bytes else { return nil }
    return try? FaceFinder(bytes: bytes)
}

/// The loads under way or done, one per model.
private actor FaceFinderLoads {
    private var loads: [FaceModel: Task<FaceFinder?, Never>] = [:]

    func finder(_ model: FaceModel, timeout: TimeInterval, transport: any Transport) async -> FaceFinder? {
        if let known = loads[model] { return await known.value }
        let task = Task { await makeFinder(model, timeout: timeout, transport: transport) }
        loads[model] = task
        let finder = await task.value
        // A failure is forgotten, so the next selfie tries again.
        if finder == nil, loads[model] == task { loads[model] = nil }
        return finder
    }
}

private let faceFinderLoads = FaceFinderLoads()

/// The detector: `.builtin` reads the cascade in the package, `.url`
/// downloads one (within `timeout`), `.off` is none. Loaded once; nil when it
/// cannot, and the selfie goes on without it. A failure is forgotten, so the
/// next selfie tries again.
func loadFaceFinder(
    model: FaceModel = .builtin,
    timeout: TimeInterval = faceModelTimeout,
    transport: any Transport = URLSessionTransport()
) async -> FaceFinder? {
    if model == .off { return nil }
    return await faceFinderLoads.finder(model, timeout: timeout, transport: transport)
}
