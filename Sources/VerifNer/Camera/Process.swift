import CoreGraphics
import Foundation

// Kept identical to the Flutter SDK (lib/src/camera/process.dart) and the
// React Native SDK (src/camera/process.ts).
//
// Image work on the phone: crop a document to its guide, scale to 1600 px
// and re-encode to about 300 KB for 3G (the same budget as @verifner/web),
// and score the preview frames the live quality gate and the selfie's face
// checks read. The probes read camera frames directly (Frame.swift); only
// the uploads and the liveness JPEGs go through `ImageOps`.

/// Long edge of an upload: what the API normalises to, so nothing the model
/// uses is lost.
let maxEdge: Double = 1600

/// The weight an upload aims for.
let targetBytes = 300 * 1024

/// JPEG qualities tried in turn; 0.6 is the floor below which the MRZ
/// starts to smear.
let qualitySteps: [Double] = [0.85, 0.75, 0.65, 0.6]

/// Width of a quality probe; `QualityThresholds.minSharpness` is measured
/// at about this size.
let probeWidth = 320

/// Long edge of the photo check's copy: the API shrinks what it gets to
/// 1024 px before asking the model.
let precheckEdge: Double = 1024

/// The photo check's copy is re-encoded at the uploads' own floor.
let precheckQuality = 0.6

/// Long edge of a liveness frame, as in @verifner/web.
let livenessEdge = 320

/// JPEG quality of a liveness frame.
let livenessQuality = 0.7

/// Width of the frame the face finder scans, as in @verifner/web.
let faceProbeWidth = 180

/// The guide a document was shot under, and the stage it was drawn on.
struct CropGuide: Sendable, Equatable {
    /// The stage the preview filled, in points.
    let stage: CGSize
    /// The guide drawn over it.
    let guide: Guide
}

/// The upload for a capture: the region under the guide when `crop` is
/// given (documents shot with the camera), else the whole image (the
/// selfie, a photo from the gallery). The tries that came out too heavy are
/// discarded, and so is `img` when `ownSource` says the flow made it (a
/// camera shot, never a picture from the person's gallery).
func prepareUpload(
    _ img: ImageFile,
    _ ops: any ImageOps,
    crop: CropGuide? = nil,
    ownSource: Bool = false
) async throws -> ImageFile {
    do {
        let out = try await compress(img, ops, crop: crop)
        if ownSource { await ops.discard(img.url) }
        return out
    } catch {
        if ownSource { await ops.discard(img.url) }
        throw error
    }
}

private func compress(_ img: ImageFile, _ ops: any ImageOps, crop: CropGuide?) async throws -> ImageFile {
    let shown = try await ops.size(img.url)
    let region = crop.map { cropRegion($0.stage, shown, $0.guide) } ?? CGRect(origin: .zero, size: shown)
    let output = fitWithin(region.size, maxEdge)
    var out: Cropped?
    do {
        for quality in qualitySteps {
            let r = try await ops.crop(img.url, region: region, output: output, quality: quality)
            if let previous = out { await ops.discard(previous.url) }
            out = r
            if r.bytes <= targetBytes { break }
        }
    } catch {
        // A later try failed: the earlier, heavier one is not returned.
        if let previous = out { await ops.discard(previous.url) }
        throw error
    }
    guard let out else { throw ImageWorkError("no crop") }
    return ImageFile(url: out.url, width: out.width, height: out.height)
}

/// The copy of a reviewed photo sent to the photo check: the whole image,
/// at most 1024 px and at quality 0.6, so a slow connection sends much
/// less. Always re-encoded. Nil when it cannot be made; the caller deletes
/// it.
func precheckCopy(_ img: ImageFile, _ ops: any ImageOps) async -> ImageFile? {
    do {
        let shown = try await ops.size(img.url)
        let r = try await ops.crop(
            img.url,
            region: CGRect(origin: .zero, size: shown),
            output: fitWithin(shown, precheckEdge),
            quality: precheckQuality
        )
        return ImageFile(url: r.url, width: r.width, height: r.height)
    } catch {
        return nil
    }
}

/// A liveness frame: the whole preview frame, upright, at 320 px, JPEG,
/// base64. Nothing is written to disk. Nil when it cannot be made.
func livenessFrame(_ frame: CameraFrame, _ ops: any ImageOps) async -> String? {
    guard let f = uprightRgba(frame, maxEdge: livenessEdge) else { return nil }
    do {
        return try await ops.encodeJpeg(f.rgba, width: f.width, height: f.height, quality: livenessQuality)
            .base64EncodedString()
    } catch {
        return nil
    }
}

/// Scores a preview frame: the guide's region for a document, the oval's
/// for a selfie, at probe size. Nil when the frame cannot be read; the
/// caller then treats it as unknown, never as bad.
func probeQuality(_ frame: CameraFrame, stage: CGSize, guide: Guide) -> FrameQuality? {
    let region = cropRegion(stage, frame.upright, guide, 0)
    guard let g = uprightGray(frame, region, targetWidth: probeWidth) else { return nil }
    return assess(g.gray, width: g.width, height: g.height)
}

/// The faces in what the person sees (the whole stage, at 180 px wide) and
/// what to fix about them, given the oval guide; a nil problem: one face,
/// well placed. `unreadable` when the frame cannot be read.
func probeFace(
    _ frame: CameraFrame,
    stage: CGSize,
    guide: Guide,
    finder: FaceFinder
) -> (problem: FaceProblem?, unreadable: Bool) {
    let region = visibleRegion(stage, frame.upright)
    let width = min(faceProbeWidth, Int(Double(region.width).rounded()))
    guard let g = uprightGray(frame, region, targetWidth: width) else { return (nil, true) }
    // The oval's span is a share of the stage width, as in the frame
    // scanned. Mirroring does not matter: the oval is centred.
    let problem = faceProblem(
        finder.detect(g.gray, width: g.width, height: g.height),
        width: Double(g.width),
        height: Double(g.height),
        span: guide.span,
        ratio: guide.ratio
    )
    return (problem, false)
}
