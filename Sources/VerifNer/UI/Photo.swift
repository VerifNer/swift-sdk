import Foundation
import ImageIO
import SwiftUI
import UIKit

// The Flutter SDK shows a photo with `Image.file` (lib/src/ui/screens.dart,
// `Review`) and the React Native SDK with `Image` (src/ui/VerifNerFlow.tsx);
// both let the engine decode at display size. Here ImageIO does it: a
// photo from the camera is 12 million pixels, about 48 MB once decoded,
// while the review screen shows it in at most a few hundred points, so only
// a copy that size is ever decoded.

/// The longest side, in points, a screen shows a photo at: the review's
/// box is at most 300 points high and the screen's width wide.
let photoPoints: CGFloat = 480

/// The pixels a copy needs for `points` at the screen's `scale`.
func photoPixels(points: CGFloat = photoPoints, scale: CGFloat) -> Int {
    max(1, Int((points * max(1, scale)).rounded(.up)))
}

/// An upright copy of the picture at the file `url`, its longer side at
/// most `maxPixels`, without decoding the full-size photo; nil when it
/// cannot be read.
func displayImage(_ url: URL, maxPixels: Int) -> CGImage? {
    guard url.isFileURL, let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
    let options: [CFString: Any] = [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceShouldCacheImmediately: true,
        kCGImageSourceThumbnailMaxPixelSize: max(1, maxPixels),
    ]
    return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
}

/// A photo from a file, fitted in its box, decoded off the main thread at
/// the size it is shown. Nothing shows while it decodes, or when it cannot
/// be read.
struct PhotoView: View {
    /// The file.
    let image: ImageFile
    /// What VoiceOver says.
    let label: String

    @Environment(\.displayScale) private var scale
    @State private var decoded: UIImage?

    var body: some View {
        Group {
            if let decoded {
                Image(uiImage: decoded)
                    .resizable()
                    .scaledToFit()
            } else {
                Color.clear
            }
        }
        .accessibilityElement()
        .accessibilityAddTraits(.isImage)
        .accessibilityLabel(label)
        .task(id: image.url) {
            let url = image.url
            let pixels = photoPixels(scale: scale)
            let copy = await Task.detached(priority: .userInitiated) { () -> UIImage? in
                displayImage(url, maxPixels: pixels).map { UIImage(cgImage: $0) }
            }.value
            if !Task.isCancelled { decoded = copy }
        }
    }
}
