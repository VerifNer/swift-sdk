// What a view of the SDK puts on screen, read from the view values
// themselves: the `Txt`s and `Ico`s it builds, so the tests can check the
// weights and drawings a screen asks for without reading pixels. Views of
// this package are opened through their `body`; SwiftUI's own containers
// (stacks, modifiers, conditions, groups) through their stored values.
// Closures (`ForEach`, `GeometryReader`) and classes are not followed. A
// view given to another (`Tap`'s content) is met twice: once stored, once
// in the body that places it.
import SwiftUI
@testable import VerifNer

/// Everything `view` is built from, as far as stored values reach.
@MainActor
func viewParts(_ view: Any) -> [Any] {
    var found: [Any] = []
    walk(view, depth: 0, into: &found)
    return found
}

/// The texts `view` shows.
@MainActor
func texts(in view: Any) -> [Txt] { viewParts(view).compactMap { $0 as? Txt } }

/// The drawings `view` shows.
@MainActor
func icons(in view: Any) -> [Ico] { viewParts(view).compactMap { $0 as? Ico } }

@MainActor
private func bodyOf<V: View>(_ view: V) -> Any { view.body }

@MainActor
private func walk(_ value: Any, depth: Int, into found: inout [Any]) {
    guard depth < 60 else { return }
    let mirror = Mirror(reflecting: value)
    if mirror.displayStyle == .class { return }
    found.append(value)
    if value is Txt || value is Ico { return }
    for child in mirror.children {
        walk(child.value, depth: depth + 1, into: &found)
    }
    // A view of this package: what its body builds too.
    if let view = value as? any View, String(reflecting: type(of: value)).hasPrefix("VerifNer.") {
        walk(bodyOf(view), depth: depth + 1, into: &found)
    }
}
