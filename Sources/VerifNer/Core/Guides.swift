import CoreGraphics

// Kept identical to @verifner/web, the React Native SDK (src/core/guides.ts)
// and the Flutter SDK (lib/src/core/guides.dart).
//
// The guide frames and the geometry that maps them onto a photo. The camera
// preview fills its stage in "cover" mode, so the photo is larger than what
// the person sees; the crop keeps the region under the guide plus a margin,
// in the photo's own pixels.

/// The cut-out the camera screen draws.
struct Guide: Sendable, Equatable {
    /// Width / height of the cut-out.
    let ratio: Double
    /// Fraction of the stage width the cut-out spans.
    let span: Double
    /// An oval (the selfie) rather than a rounded rectangle.
    let oval: Bool
}

/// The guides, by what is photographed.
enum Guides {
    /// An ID card, ISO/IEC 7810 ID-1.
    static let cni = Guide(ratio: 85.6 / 54, span: 0.9, oval: false)
    /// The paper CNI: one page, taller than wide, photographed open.
    static let cniOld = Guide(ratio: 0.72, span: 0.78, oval: false)
    /// A passport's data page, ID-3.
    static let passport = Guide(ratio: 125 / 88, span: 0.9, oval: false)
    /// The face.
    static let selfie = Guide(ratio: 0.78, span: 0.7, oval: true)
}

/// Fraction of the guide's size kept around it when a document is cropped.
let cropMargin: Double = 0.08

/// The cut-out in stage coordinates, centred. A guide too tall for the stage
/// (a landscape phone, a short stage) shrinks to fit the height.
func guideRect(_ stage: CGSize, _ guide: Guide) -> CGRect {
    var width = Double(stage.width) * guide.span
    var height = width / guide.ratio
    let maxH = Double(stage.height) * 0.9
    if height > maxH {
        height = maxH
        width = height * guide.ratio
    }
    return CGRect(
        x: (Double(stage.width) - width) / 2,
        y: (Double(stage.height) - height) / 2,
        width: width,
        height: height
    )
}

/// The region of an image shown in "cover" mode on `stage` that sits under
/// the guide, grown by `margin` of the guide's size on every side and
/// clamped to the image. Whole numbers, in image pixels.
func cropRegion(_ stage: CGSize, _ image: CGSize, _ guide: Guide, _ margin: Double = cropMargin) -> CGRect {
    let sw = Double(stage.width), sh = Double(stage.height)
    let iw = Double(image.width), ih = Double(image.height)
    let scale = max(sw / iw, sh / ih)
    // Image pixels hidden on each side by the cover fit.
    let hiddenX = (iw * scale - sw) / 2 / scale
    let hiddenY = (ih * scale - sh) / 2 / scale
    let g = guideRect(stage, guide)
    let left = Double(g.origin.x), top = Double(g.origin.y)
    let gw = Double(g.size.width), gh = Double(g.size.height)
    let mx = gw * margin
    let my = gh * margin
    let x0 = max(0.0, hiddenX + (left - mx) / scale)
    let y0 = max(0.0, hiddenY + (top - my) / scale)
    let x1 = min(iw, hiddenX + (left + gw + mx) / scale)
    let y1 = min(ih, hiddenY + (top + gh + my) / scale)
    let x = Int(x0.rounded(.down))
    let y = Int(y0.rounded(.down))
    return CGRect(
        x: x,
        y: y,
        width: max(1, Int(x1.rounded(.down)) - x),
        height: max(1, Int(y1.rounded(.down)) - y)
    )
}

/// The part of an image shown in "cover" mode on `stage`: what the person
/// sees. Whole numbers, in image pixels.
func visibleRegion(_ stage: CGSize, _ image: CGSize) -> CGRect {
    let sw = Double(stage.width), sh = Double(stage.height)
    let iw = Double(image.width), ih = Double(image.height)
    let scale = max(sw / iw, sh / ih)
    let width = min(iw, (sw / scale).rounded())
    let height = min(ih, (sh / scale).rounded())
    return CGRect(
        x: ((iw - width) / 2).rounded(.down),
        y: ((ih - height) / 2).rounded(.down),
        width: width,
        height: height
    )
}

/// `size` scaled down so its long edge is at most `maxEdge` (never up).
func fitWithin(_ size: CGSize, _ maxEdge: Double) -> CGSize {
    let w = Double(size.width), h = Double(size.height)
    let scale = min(1.0, maxEdge / max(w, h))
    return CGSize(
        width: max(1, Int((w * scale).rounded())),
        height: max(1, Int((h * scale).rounded()))
    )
}
