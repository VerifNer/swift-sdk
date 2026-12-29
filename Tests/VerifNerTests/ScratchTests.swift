// Kept in step with the Flutter SDK's test/scratch_test.dart.
import XCTest
@testable import VerifNer

private struct ReadOnly: Error {}

final class ScratchTests: XCTestCase {
    func testAFailingDeleteNeverReachesTheFlow() {
        let s = Scratch { _ in throw ReadOnly() }
        s.keep("/cache/a.jpg")
        s.drop("/cache/a.jpg")
        s.clear()
        let t = Scratch { _ in throw ReadOnly() }
        t.keep("/cache/b.jpg")
        t.clear()
        XCTAssertEqual(t.size, 0)
    }

    func testThePhotosKeptAreDeletedWhenDroppedOrClearedOnceEach() {
        var gone: [String] = []
        let s = Scratch { gone.append($0) }
        s.keep("a")
        s.keep("b")
        s.keep("c")
        XCTAssertEqual(s.size, 3)
        s.drop("b")
        s.drop(nil)
        XCTAssertEqual(gone, ["b"])
        s.clear()
        XCTAssertEqual(gone.sorted(), ["a", "b", "c"])
        XCTAssertEqual(s.size, 0)
        s.clear()
        XCTAssertEqual(gone.count, 3)
    }
}
