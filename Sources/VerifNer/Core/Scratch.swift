import Foundation

// Kept identical to the Flutter SDK (lib/src/core/scratch.dart); the React
// Native SDK does the same with the app's `removeFile`.
//
// The flow writes photos to the app's cache: the camera's full-size shots
// and the cropped uploads. They are images of an identity document and a
// face, so none should outlive its use: the flow deletes each file as soon
// as it is done with it.

/// Deletes a file. What it throws is ignored.
typealias Discard = (String) throws -> Void

/// Files the flow made and still needs (the photos to upload), deleted
/// together when they are done with.
final class Scratch {
    private let discard: Discard
    private var paths: Set<String> = []

    /// Files deleted with `discard`, by default from the file system.
    init(_ discard: @escaping Discard = { try FileManager.default.removeItem(atPath: $0) }) {
        self.discard = discard
    }

    /// Keeps `path` until it is dropped or cleared.
    func keep(_ path: String) {
        paths.insert(path)
    }

    /// Deletes `path` now.
    func drop(_ path: String?) {
        guard let path else { return }
        paths.remove(path)
        forget(path)
    }

    /// Deletes every file kept.
    func clear() {
        for p in paths {
            forget(p)
        }
        paths.removeAll()
    }

    /// How many files are kept.
    var size: Int { paths.count }

    private func forget(_ path: String) {
        // A missing file, a read-only path: nothing to do.
        try? discard(path)
    }
}
