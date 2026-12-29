import Foundation
import SwiftUI

// Kept identical to the Flutter SDK (lib/src/ui/svg.dart); the React Native
// SDK draws the same strings with react-native-svg (src/ui/Svg.tsx).
//
// A small SVG reader and painter, enough for the SDK's own drawings (the
// icons and illustrations of @verifner/web, unchanged) and the round flags
// (Circle Flags): `svg`, `g`, `path` (every command), `circle`, `ellipse`,
// `rect`, `line`, `polyline`, `polygon`, with fill, stroke, opacity, dashes,
// `rotate`/`translate`/`scale`/`matrix`/`skewX`/`skewY` transforms, and a
// `mask` or `clip-path` taken as a clip. The theme's colours come in as
// `var(--vn-…)` and `currentColor`, resolved when painting, which is what an
// asset catalog cannot do. Anything else (gradients, text, filters) is not
// drawn. A flag comes from the network: what cannot be read throws an
// `SvgFormatError`, and the caller shows the country code instead.

/// What this reader could not read.
struct SvgFormatError: Error, Equatable, CustomStringConvertible {
    /// What was wrong.
    let message: String

    var description: String { "SvgFormatError: \(message)" }
}

/// A colour as written: none, `currentColor`, a theme variable or a value.
enum SvgInk: Sendable, Hashable {
    /// Paints nothing.
    case none
    /// The colour the view is given.
    case currentColor
    /// `--vn-acc` for `var(--vn-acc)`.
    case variable(String)
    /// A fixed colour.
    case color(RGBA)

    /// The fixed colour, if it is one.
    var fixed: RGBA? {
        if case let .color(c) = self { return c }
        return nil
    }

    /// The colour to paint, or nil for none.
    func resolve(_ current: RGBA, _ vars: [String: RGBA]) -> RGBA? {
        switch self {
        case .none: return nil
        case .currentColor: return current
        case let .variable(name): return vars[name]
        case let .color(c): return c
        }
    }

    /// Reads a `fill` or `stroke` value.
    static func parse(_ raw: String) throws -> SvgInk {
        let v = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = v.lowercased()
        if lower == "none" || lower == "transparent" { return .none }
        if lower == "currentcolor" { return .currentColor }
        if lower.hasPrefix("var("), lower.hasSuffix(")") {
            let inner = v.dropFirst(4).dropLast()
            let name = (inner.split(separator: ",", maxSplits: 1).first ?? "")
                .trimmingCharacters(in: .whitespaces)
            if name.hasPrefix("--"), name.count > 2,
               name.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.contains($0) || $0 == "-" || $0 == "_" }) {
                return .variable(name)
            }
        }
        guard let c = parseSvgColor(v) else { throw SvgFormatError(message: "Unknown colour \(raw)") }
        return .color(c)
    }
}

private let named: [String: RGBA] = [
    "black": RGBA(rgb: 0x000000),
    "white": RGBA(rgb: 0xFFFFFF),
    "red": RGBA(rgb: 0xFF0000),
    "green": RGBA(rgb: 0x008000),
    "blue": RGBA(rgb: 0x0000FF),
    "yellow": RGBA(rgb: 0xFFFF00),
    "orange": RGBA(rgb: 0xFFA500),
    "gray": RGBA(rgb: 0x808080),
    "grey": RGBA(rgb: 0x808080),
]

/// `#rgb`, `#rrggbb`, `#rrggbbaa`, `rgb(…)`, `rgba(…)` or a few names.
func parseSvgColor(_ raw: String) -> RGBA? {
    let v = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    if v.hasPrefix("#") {
        var hex = String(v.dropFirst())
        if hex.count == 3 || hex.count == 4 {
            hex = hex.map { "\($0)\($0)" }.joined()
        }
        guard hex.count == 6 || hex.count == 8,
              hex.unicodeScalars.allSatisfy({ ("0"..."9").contains($0) || ("a"..."f").contains($0) }),
              let rgb = UInt32(hex.prefix(6), radix: 16) else { return nil }
        let a = hex.count == 8 ? Double(UInt32(hex.suffix(2), radix: 16) ?? 255) / 255 : 1
        return RGBA(rgb: rgb, alpha: a)
    }
    if (v.hasPrefix("rgb(") || v.hasPrefix("rgba(")), v.hasSuffix(")"),
       let open = v.firstIndex(of: "(") {
        let inner = v[v.index(after: open)..<v.index(before: v.endIndex)]
        let parts = inner.split(whereSeparator: { " ,/\t\n".contains($0) }).map(String.init)
        guard parts.count >= 3 else { return nil }
        func channel(_ p: String) -> Double? {
            if p.hasSuffix("%") {
                guard let n = Double(p.dropLast()) else { return nil }
                return min(max((n * 2.55).rounded(), 0), 255) / 255
            }
            guard let n = Double(p) else { return nil }
            return min(max(n.rounded(), 0), 255) / 255
        }
        guard let r = channel(parts[0]), let g = channel(parts[1]), let b = channel(parts[2]) else { return nil }
        var a = 1.0
        if parts.count > 3 {
            let p = parts[3]
            guard let n = p.hasSuffix("%") ? Double(p.dropLast()).map({ $0 / 100 }) : Double(p) else { return nil }
            a = n
        }
        return RGBA(red: r, green: g, blue: b, alpha: a)
    }
    return named[v]
}

/// One shape, in the drawing's own coordinates, with what it inherited.
struct SvgShape: Sendable, Equatable {
    /// The outline, transforms applied.
    let path: Path
    /// Fill colour.
    let fill: SvgInk
    /// Stroke colour.
    let stroke: SvgInk
    /// Stroke width, transforms applied.
    let strokeWidth: CGFloat
    /// Line ends.
    let cap: CGLineCap
    /// Line joins.
    let join: CGLineJoin
    /// Fill opacity, the element's and its groups' opacity included.
    let fillOpacity: Double
    /// Stroke opacity, the element's and its groups' opacity included.
    let strokeOpacity: Double
    /// Dash lengths, transforms applied, or nil for a solid line.
    let dashes: [CGFloat]?
    /// The areas the shape is clipped to (masks and clip paths, the
    /// innermost last); it shows only where all of them overlap.
    let clip: [Path]
}

/// A parsed drawing.
struct SvgDrawing: Sendable, Equatable {
    /// The drawing's coordinate box.
    let viewBox: CGRect
    /// Its shapes, in painting order.
    let shapes: [SvgShape]

    /// Width / height.
    var aspect: CGFloat { viewBox.width / viewBox.height }
}

// ── XML ───────────────────────────────────────────────────────────────────

private final class Element {
    let name: String
    let attrs: [String: String]
    var children: [Element] = []

    init(_ name: String, _ attrs: [String: String]) {
        self.name = name
        self.attrs = attrs
    }
}

private func regex(_ pattern: String, _ options: NSRegularExpression.Options = []) -> NSRegularExpression {
    // The patterns are constants of this file: a bad one is a programming
    // error, caught by the tests.
    try! NSRegularExpression(pattern: pattern, options: options)
}

private let tagPattern = regex(#"<(/?)([A-Za-z][\w:.-]*)((?:[^>"']|"[^"]*"|'[^']*')*?)(/?)>"#)
private let attrPattern = regex(#"([\w:.-]+)\s*=\s*(?:"([^"]*)"|'([^']*)')"#)
private let commentPattern = regex(#"<!--.*?-->"#, .dotMatchesLineSeparators)
private let piPattern = regex(#"<\?.*?\?>"#, .dotMatchesLineSeparators)
private let cdataPattern = regex(#"<!\[CDATA\[.*?\]\]>"#, .dotMatchesLineSeparators)
private let declPattern = regex(#"<![^>]*>"#)
private let transformPattern = regex(#"(\w+)\s*\(([^)]*)\)"#)
private let urlPattern = regex(#"url\(\s*#([^)\s]+)\s*\)"#)

private func strip(_ s: String, _ r: NSRegularExpression) -> String {
    r.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: "")
}

private func group(_ m: NSTextCheckingResult, _ i: Int, in s: String) -> String? {
    let r = m.range(at: i)
    guard r.location != NSNotFound, let range = Range(r, in: s) else { return nil }
    return String(s[range])
}

private func parseXml(_ xml: String) throws -> Element {
    var text = xml
    for r in [commentPattern, piPattern, cdataPattern, declPattern] { text = strip(text, r) }
    let root = Element("#root", [:])
    var stack = [root]
    for m in tagPattern.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
        let name = (group(m, 2, in: text) ?? "").lowercased()
        if group(m, 1, in: text) == "/" {
            guard stack.count >= 2, stack.last?.name == name else {
                throw SvgFormatError(message: "Unbalanced </\(name)>")
            }
            stack.removeLast()
            continue
        }
        var attrs: [String: String] = [:]
        let body = group(m, 3, in: text) ?? ""
        for a in attrPattern.matches(in: body, range: NSRange(body.startIndex..., in: body)) {
            let key = (group(a, 1, in: body) ?? "").lowercased()
            attrs[key] = unescape(group(a, 2, in: body) ?? group(a, 3, in: body) ?? "")
        }
        if let style = attrs.removeValue(forKey: "style") {
            for decl in style.split(separator: ";") {
                guard let i = decl.firstIndex(of: ":"), i > decl.startIndex else { continue }
                let k = decl[..<i].trimmingCharacters(in: .whitespaces).lowercased()
                attrs[k] = decl[decl.index(after: i)...].trimmingCharacters(in: .whitespaces)
            }
        }
        let e = Element(name, attrs)
        stack.last?.children.append(e)
        if group(m, 4, in: text) != "/" { stack.append(e) }
    }
    guard stack.count == 1 else { throw SvgFormatError(message: "Unclosed element") }
    guard let svg = root.children.first(where: { $0.name == "svg" }) else {
        throw SvgFormatError(message: "No <svg> element")
    }
    return svg
}

private func unescape(_ s: String) -> String {
    s.replacingOccurrences(of: "&quot;", with: "\"")
        .replacingOccurrences(of: "&apos;", with: "'")
        .replacingOccurrences(of: "&lt;", with: "<")
        .replacingOccurrences(of: "&gt;", with: ">")
        .replacingOccurrences(of: "&amp;", with: "&")
}

// ── Numbers and paths ─────────────────────────────────────────────────────

private struct Scanner {
    let s: [UInt8]
    var i = 0

    init(_ text: String) { s = Array(text.utf8) }

    var done: Bool { i >= s.count }

    mutating func skipSep() {
        while i < s.count, [0x20, 0x2C, 0x09, 0x0A, 0x0D].contains(s[i]) { i += 1 }
    }

    var atNumber: Bool {
        mutating get {
            skipSep()
            guard !done else { return false }
            let c = s[i]
            return isDigit(c) || c == 0x2D || c == 0x2B || c == 0x2E
        }
    }

    private func isDigit(_ c: UInt8) -> Bool { c >= 0x30 && c <= 0x39 }

    /// `[+-]?(\d+\.?\d*|\.\d+)([eE][+-]?\d+)?`
    mutating func number() throws -> Double {
        skipSep()
        let start = i
        var j = i
        if j < s.count, s[j] == 0x2B || s[j] == 0x2D { j += 1 }
        var digits = 0
        while j < s.count, isDigit(s[j]) { j += 1; digits += 1 }
        if j < s.count, s[j] == 0x2E {
            var k = j + 1
            var frac = 0
            while k < s.count, isDigit(s[k]) { k += 1; frac += 1 }
            if digits > 0 || frac > 0 { j = k; digits += frac }
        }
        guard digits > 0 else { throw SvgFormatError(message: "Number expected at \(start)") }
        if j < s.count, s[j] == 0x65 || s[j] == 0x45 {
            var k = j + 1
            if k < s.count, s[k] == 0x2B || s[k] == 0x2D { k += 1 }
            var exp = 0
            while k < s.count, isDigit(s[k]) { k += 1; exp += 1 }
            if exp > 0 { j = k }
        }
        i = j
        guard let v = Double(String(decoding: s[start..<j], as: UTF8.self)) else {
            throw SvgFormatError(message: "Number expected at \(start)")
        }
        return v
    }

    /// An arc flag: one character, 0 or 1, which may touch the next number.
    mutating func flag() throws -> Bool {
        skipSep()
        guard !done else { throw SvgFormatError(message: "Flag expected at \(i)") }
        let c = s[i]
        i += 1
        if c == 0x30 { return false }
        if c == 0x31 { return true }
        throw SvgFormatError(message: "Flag expected at \(i - 1)")
    }
}

private func isLetter(_ c: UInt8) -> Bool { (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A) }

/// The outline described by a path's `d`.
func parsePathData(_ d: String) throws -> Path {
    var s = Scanner(d)
    var p = Path()
    var x = 0.0, y = 0.0 // current point
    var sx = 0.0, sy = 0.0 // start of the subpath
    // The last control point of a cubic (for S) or a quadratic (for T).
    var cx: Double?, cy: Double?, qx: Double?, qy: Double?
    var cmd: UInt8?
    // As in Flutter, a path drawn before any moveto starts at the origin.
    func ensureStart() { if p.currentPoint == nil { p.move(to: .zero) } }
    while true {
        s.skipSep()
        if s.done { break }
        let ch = s.s[s.i]
        if isLetter(ch) {
            cmd = ch
            s.i += 1
        } else if cmd == nil || !s.atNumber {
            throw SvgFormatError(message: "Command expected at \(s.i)")
        }
        guard let c = cmd else { throw SvgFormatError(message: "Command expected at \(s.i)") }
        let rel = c >= 0x61
        let ox = rel ? x : 0, oy = rel ? y : 0
        var ncx: Double?, ncy: Double?, nqx: Double?, nqy: Double?
        switch c & ~0x20 {
        case 0x4D: // M
            x = ox + (try s.number())
            y = oy + (try s.number())
            p.move(to: CGPoint(x: x, y: y))
            sx = x
            sy = y
            // Pairs after a moveto are linetos.
            cmd = rel ? 0x6C : 0x4C
        case 0x4C: // L
            x = ox + (try s.number())
            y = oy + (try s.number())
            ensureStart()
            p.addLine(to: CGPoint(x: x, y: y))
        case 0x48: // H
            x = ox + (try s.number())
            ensureStart()
            p.addLine(to: CGPoint(x: x, y: y))
        case 0x56: // V
            y = oy + (try s.number())
            ensureStart()
            p.addLine(to: CGPoint(x: x, y: y))
        case 0x43: // C
            let x1 = ox + (try s.number()), y1 = oy + (try s.number())
            let x2 = ox + (try s.number()), y2 = oy + (try s.number())
            x = ox + (try s.number())
            y = oy + (try s.number())
            ensureStart()
            p.addCurve(to: CGPoint(x: x, y: y), control1: CGPoint(x: x1, y: y1), control2: CGPoint(x: x2, y: y2))
            ncx = x2
            ncy = y2
        case 0x53: // S
            let x1 = cx.map { 2 * x - $0 } ?? x
            let y1 = cy.map { 2 * y - $0 } ?? y
            let x2 = ox + (try s.number()), y2 = oy + (try s.number())
            x = ox + (try s.number())
            y = oy + (try s.number())
            ensureStart()
            p.addCurve(to: CGPoint(x: x, y: y), control1: CGPoint(x: x1, y: y1), control2: CGPoint(x: x2, y: y2))
            ncx = x2
            ncy = y2
        case 0x51: // Q
            let x1 = ox + (try s.number()), y1 = oy + (try s.number())
            x = ox + (try s.number())
            y = oy + (try s.number())
            ensureStart()
            p.addQuadCurve(to: CGPoint(x: x, y: y), control: CGPoint(x: x1, y: y1))
            nqx = x1
            nqy = y1
        case 0x54: // T
            let x1 = qx.map { 2 * x - $0 } ?? x
            let y1 = qy.map { 2 * y - $0 } ?? y
            x = ox + (try s.number())
            y = oy + (try s.number())
            ensureStart()
            p.addQuadCurve(to: CGPoint(x: x, y: y), control: CGPoint(x: x1, y: y1))
            nqx = x1
            nqy = y1
        case 0x41: // A
            let rx = abs(try s.number()), ry = abs(try s.number())
            let rotation = try s.number()
            let large = try s.flag(), sweep = try s.flag()
            let x0 = x, y0 = y
            x = ox + (try s.number())
            y = oy + (try s.number())
            ensureStart()
            if rx == 0 || ry == 0 {
                p.addLine(to: CGPoint(x: x, y: y))
            } else {
                addArc(&p, from: CGPoint(x: x0, y: y0), to: CGPoint(x: x, y: y),
                       rx: rx, ry: ry, rotation: rotation, large: large, sweep: sweep)
            }
        case 0x5A: // Z
            if p.currentPoint != nil { p.closeSubpath() }
            x = sx
            y = sy
            // Numbers cannot follow a closepath.
            cmd = nil
        default:
            throw SvgFormatError(message: "Unknown command \(Character(Unicode.Scalar(c)))")
        }
        cx = ncx
        cy = ncy
        qx = nqx
        qy = nqy
    }
    return p
}

/// An SVG arc (SVG 1.1 appendix F.6) as cubic curves of at most a quarter
/// turn each. `sweep` is the direction of growing angles, clockwise on a
/// screen whose y axis points down.
private func addArc(
    _ p: inout Path, from a: CGPoint, to b: CGPoint,
    rx rx0: Double, ry ry0: Double, rotation: Double, large: Bool, sweep: Bool
) {
    // The same point twice: nothing is drawn.
    if a == b { return }
    let phi = rotation * .pi / 180
    let cosP = cos(phi), sinP = sin(phi)
    let dx = (a.x - b.x) / 2, dy = (a.y - b.y) / 2
    let x1 = cosP * dx + sinP * dy
    let y1 = -sinP * dx + cosP * dy
    var rx = rx0, ry = ry0
    // Radii too small to join the points grow until they just do.
    let lambda = (x1 * x1) / (rx * rx) + (y1 * y1) / (ry * ry)
    if lambda > 1 {
        rx *= lambda.squareRoot()
        ry *= lambda.squareRoot()
    }
    let num = rx * rx * ry * ry - rx * rx * y1 * y1 - ry * ry * x1 * x1
    let den = rx * rx * y1 * y1 + ry * ry * x1 * x1
    var k = den == 0 ? 0 : (max(num, 0) / den).squareRoot()
    if large == sweep { k = -k }
    let cx1 = k * rx * y1 / ry
    let cy1 = -k * ry * x1 / rx
    let cx = cosP * cx1 - sinP * cy1 + (a.x + b.x) / 2
    let cy = sinP * cx1 + cosP * cy1 + (a.y + b.y) / 2
    func angle(_ ux: Double, _ uy: Double, _ vx: Double, _ vy: Double) -> Double {
        atan2(ux * vy - uy * vx, ux * vx + uy * vy)
    }
    let ux = (x1 - cx1) / rx, uy = (y1 - cy1) / ry
    let vx = (-x1 - cx1) / rx, vy = (-y1 - cy1) / ry
    let start = angle(1, 0, ux, uy)
    var delta = angle(ux, uy, vx, vy)
    if !sweep, delta > 0 { delta -= 2 * .pi }
    if sweep, delta < 0 { delta += 2 * .pi }
    let segments = max(1, Int((abs(delta) / (.pi / 2)).rounded(.up)))
    let step = delta / Double(segments)
    let t = 4.0 / 3 * tan(step / 4)
    func point(_ theta: Double) -> (Double, Double, Double, Double) {
        // A point of the ellipse and its derivative, rotated and placed.
        let c = cos(theta), s = sin(theta)
        let px = cx + rx * c * cosP - ry * s * sinP
        let py = cy + rx * c * sinP + ry * s * cosP
        let dpx = -rx * s * cosP - ry * c * sinP
        let dpy = -rx * s * sinP + ry * c * cosP
        return (px, py, dpx, dpy)
    }
    var theta = start
    for i in 0..<segments {
        let (p0x, p0y, d0x, d0y) = point(theta)
        let next = theta + step
        let (p1x, p1y, d1x, d1y) = point(next)
        let end = i == segments - 1 ? b : CGPoint(x: p1x, y: p1y)
        p.addCurve(
            to: end,
            control1: CGPoint(x: p0x + t * d0x, y: p0y + t * d0y),
            control2: CGPoint(x: p1x - t * d1x, y: p1y - t * d1y)
        )
        theta = next
    }
}

private func numbers(_ s: String) throws -> [Double] {
    var sc = Scanner(s)
    var out: [Double] = []
    while sc.atNumber { out.append(try sc.number()) }
    return out
}

// ── Transforms ────────────────────────────────────────────────────────────

/// A transform list, `m * n` meaning `n` first, as SVG writes it.
private func parseTransform(_ raw: String) throws -> CGAffineTransform {
    var m = CGAffineTransform.identity
    for t in transformPattern.matches(in: raw, range: NSRange(raw.startIndex..., in: raw)) {
        let a = try numbers(group(t, 2, in: raw) ?? "")
        func at(_ i: Int, _ or: Double = 0) -> Double { i < a.count ? a[i] : or }
        let n: CGAffineTransform
        switch group(t, 1, in: raw) {
        case "translate":
            n = CGAffineTransform(translationX: at(0), y: at(1))
        case "scale":
            n = CGAffineTransform(scaleX: at(0, 1), y: at(1, at(0, 1)))
        case "rotate":
            let r = at(0) * .pi / 180
            let px = at(1), py = at(2)
            n = CGAffineTransform(translationX: -px, y: -py)
                .concatenating(CGAffineTransform(a: cos(r), b: sin(r), c: -sin(r), d: cos(r), tx: 0, ty: 0))
                .concatenating(CGAffineTransform(translationX: px, y: py))
        case "matrix" where a.count == 6:
            n = CGAffineTransform(a: a[0], b: a[1], c: a[2], d: a[3], tx: a[4], ty: a[5])
        case "skewX":
            n = CGAffineTransform(a: 1, b: 0, c: tan(at(0) * .pi / 180), d: 1, tx: 0, ty: 0)
        case "skewY":
            n = CGAffineTransform(a: 1, b: tan(at(0) * .pi / 180), c: 0, d: 1, tx: 0, ty: 0)
        default:
            throw SvgFormatError(message: "Unknown transform \(raw)")
        }
        m = n.concatenating(m)
    }
    return m
}

// ── Styles ────────────────────────────────────────────────────────────────

private struct Style {
    var fill: SvgInk = .color(RGBA(rgb: 0x000000))
    var stroke: SvgInk = .none
    var strokeWidth: Double = 1
    var cap: CGLineCap = .butt
    var join: CGLineJoin = .miter
    var fillOpacity: Double = 1
    var strokeOpacity: Double = 1
    var dashes: [Double]?

    func apply(_ a: [String: String]) throws -> Style {
        func num(_ k: String) throws -> Double? {
            guard let raw = a[k] else { return nil }
            let v = raw.replacingOccurrences(of: "px", with: "").trimmingCharacters(in: .whitespaces)
            guard let n = Double(v) else { throw SvgFormatError(message: "Bad \(k) \(raw)") }
            return n
        }
        var s = self
        if let f = a["fill"] { s.fill = try SvgInk.parse(f) }
        if let f = a["stroke"] { s.stroke = try SvgInk.parse(f) }
        s.strokeWidth = try num("stroke-width") ?? strokeWidth
        switch a["stroke-linecap"] {
        case "round": s.cap = .round
        case "square": s.cap = .square
        case "butt": s.cap = .butt
        default: break
        }
        switch a["stroke-linejoin"] {
        case "round": s.join = .round
        case "bevel": s.join = .bevel
        case "miter": s.join = .miter
        default: break
        }
        s.fillOpacity = try num("fill-opacity") ?? fillOpacity
        s.strokeOpacity = try num("stroke-opacity") ?? strokeOpacity
        if let dash = a["stroke-dasharray"] {
            s.dashes = dash.trimmingCharacters(in: .whitespaces) == "none" ? nil : try numbers(dash)
        }
        return s
    }
}

// ── The drawing ───────────────────────────────────────────────────────────

/// Reads an SVG document. Throws an `SvgFormatError` when it is not one this
/// reader can draw.
func parseSvg(_ xml: String) throws -> SvgDrawing {
    let svg = try parseXml(xml)
    let box: CGRect
    if let vb = svg.attrs["viewbox"] {
        let n = try numbers(vb)
        guard n.count == 4, n[2] > 0, n[3] > 0 else { throw SvgFormatError(message: "Bad viewBox \(vb)") }
        box = CGRect(x: n[0], y: n[1], width: n[2], height: n[3])
    } else {
        func size(_ k: String) -> Double {
            Double((svg.attrs[k] ?? "").replacingOccurrences(of: "px", with: "")) ?? 0
        }
        let w = size("width"), h = size("height")
        guard w > 0, h > 0 else { throw SvgFormatError(message: "No size") }
        box = CGRect(x: 0, y: 0, width: w, height: h)
    }
    // Masks and clip paths, by id, wherever they are defined.
    var defs: [String: Element] = [:]
    func collect(_ e: Element) {
        for c in e.children {
            if let id = c.attrs["id"], c.name == "mask" || c.name == "clippath" { defs[id] = c }
            collect(c)
        }
    }
    collect(svg)
    var clips: [String: Path?] = [:]
    func clipOf(_ ref: String?) throws -> Path? {
        guard let ref,
              let m = urlPattern.firstMatch(in: ref, range: NSRange(ref.startIndex..., in: ref)),
              let id = group(m, 1, in: ref) else { return nil }
        if let hit = clips[id] { return hit }
        var union: Path?
        if let def = defs[id] {
            var out: [SvgShape] = []
            try walk(def, Style(), .identity, 1, [], &out, clipOf)
            // The shapes together, drawn in one path: their union, as long as
            // they do not overlap in opposite directions (a mask is one
            // circle in the flags).
            if !out.isEmpty {
                var p = Path()
                for s in out { p.addPath(s.path) }
                union = p
            }
        }
        clips[id] = union
        return union
    }
    var shapes: [SvgShape] = []
    // The root's own presentation attributes (an icon's `fill="none"
    // stroke="currentColor"`) are inherited like a group's.
    try walk(svg, try Style().apply(svg.attrs), .identity, 1, [], &shapes, clipOf)
    return SvgDrawing(viewBox: box, shapes: shapes)
}

private let skipped: Set<String> = [
    "defs", "mask", "clippath", "title", "desc", "metadata",
    "lineargradient", "radialgradient", "style", "symbol",
]

/// Draws `e`'s children into `out`.
private func walk(
    _ e: Element,
    _ style: Style,
    _ m: CGAffineTransform,
    _ opacity: Double,
    _ clip: [Path],
    _ out: inout [SvgShape],
    _ clipOf: (String?) throws -> Path?
) throws {
    for c in e.children where !skipped.contains(c.name) {
        let a = c.attrs
        let s = try style.apply(a)
        let cm = try a["transform"].map { try parseTransform($0).concatenating(m) } ?? m
        let o = opacity * (a["opacity"].flatMap { Double($0.trimmingCharacters(in: .whitespaces)) } ?? 1)
        var k = clip
        if let own = try clipOf(a["mask"] ?? a["clip-path"]) {
            k.append(own.applying(cm))
        }
        if c.name == "g" || c.name == "svg" || c.name == "a" {
            try walk(c, s, cm, o, k, &out, clipOf)
            continue
        }
        guard let path = try shapePath(c) else { continue }
        let scale = abs(cm.a * cm.d - cm.b * cm.c).squareRoot()
        out.append(SvgShape(
            path: path.applying(cm),
            // A line has no inside to fill.
            fill: c.name == "line" ? .none : s.fill,
            stroke: s.stroke,
            strokeWidth: s.strokeWidth * scale,
            cap: s.cap,
            join: s.join,
            fillOpacity: s.fillOpacity * o,
            strokeOpacity: s.strokeOpacity * o,
            dashes: s.dashes?.map { $0 * scale },
            clip: k
        ))
    }
}

private func shapePath(_ e: Element) throws -> Path? {
    let a = e.attrs
    func n(_ k: String) -> Double {
        Double((a[k] ?? "0").replacingOccurrences(of: "px", with: "").trimmingCharacters(in: .whitespaces)) ?? 0
    }
    switch e.name {
    case "path":
        guard let d = a["d"] else { return nil }
        return try parsePathData(d)
    case "circle":
        let r = n("r")
        guard r > 0 else { return nil }
        return Path(ellipseIn: CGRect(x: n("cx") - r, y: n("cy") - r, width: 2 * r, height: 2 * r))
    case "ellipse":
        let rx = n("rx"), ry = n("ry")
        guard rx > 0, ry > 0 else { return nil }
        return Path(ellipseIn: CGRect(x: n("cx") - rx, y: n("cy") - ry, width: 2 * rx, height: 2 * ry))
    case "rect":
        let w = n("width"), h = n("height")
        guard w > 0, h > 0 else { return nil }
        var rx: Double? = a["rx"] == nil ? nil : n("rx")
        var ry: Double? = a["ry"] == nil ? nil : n("ry")
        rx = rx ?? ry ?? 0
        ry = ry ?? rx
        let r = CGRect(x: n("x"), y: n("y"), width: w, height: h)
        let cw = min(rx ?? 0, w / 2), ch = min(ry ?? 0, h / 2)
        if cw <= 0 || ch <= 0 { return Path(r) }
        return Path(CGPath(roundedRect: r, cornerWidth: cw, cornerHeight: ch, transform: nil))
    case "line":
        var p = Path()
        p.move(to: CGPoint(x: n("x1"), y: n("y1")))
        p.addLine(to: CGPoint(x: n("x2"), y: n("y2")))
        return p
    case "polyline", "polygon":
        let pts = try numbers(a["points"] ?? "")
        guard pts.count >= 4 else { return nil }
        var p = Path()
        p.move(to: CGPoint(x: pts[0], y: pts[1]))
        var i = 2
        while i + 1 < pts.count {
            p.addLine(to: CGPoint(x: pts[i], y: pts[i + 1]))
            i += 2
        }
        if e.name == "polygon" { p.closeSubpath() }
        return p
    default:
        return nil
    }
}

// ── Painting ──────────────────────────────────────────────────────────────

/// Parsed drawings, read once and kept: the SDK draws the same few drawings
/// again and again.
@MainActor
private var drawings: [String: SvgDrawing] = [:]

/// `xml` read once and kept.
@MainActor
func drawingOf(_ xml: String) throws -> SvgDrawing {
    if let hit = drawings[xml] { return hit }
    if drawings.count > 600 { drawings.removeAll() }
    let d = try parseSvg(xml)
    drawings[xml] = d
    return d
}

/// The transform that fits `viewBox` in `size`, centred, keeping its shape.
func fitTransform(_ viewBox: CGRect, in size: CGSize) -> CGAffineTransform {
    let scale = min(size.width / viewBox.width, size.height / viewBox.height)
    return CGAffineTransform(translationX: -viewBox.minX, y: -viewBox.minY)
        .concatenating(CGAffineTransform(scaleX: scale, y: scale))
        .concatenating(CGAffineTransform(
            translationX: (size.width - viewBox.width * scale) / 2,
            y: (size.height - viewBox.height * scale) / 2
        ))
}

/// Paints `drawing` into `cg` (y pointing down, as in UIKit), centred and
/// scaled to fit `size`, with `color` for `currentColor` and `vars` for the
/// theme's `var(--vn-…)`. Core Graphics rather than SwiftUI's context, so
/// the tests can paint into a bitmap.
func paint(
    _ drawing: SvgDrawing,
    in cg: CGContext,
    size: CGSize,
    color: RGBA,
    vars: [String: RGBA]
) {
    let srgb = CGColorSpace(name: CGColorSpace.sRGB)
    func cgColor(_ c: RGBA, _ opacity: Double) -> CGColor? {
        guard let srgb else { return nil }
        return CGColor(colorSpace: srgb, components: [c.red, c.green, c.blue, c.alpha * opacity])
    }
    cg.saveGState()
    cg.concatenate(fitTransform(drawing.viewBox, in: size))
    for s in drawing.shapes {
        cg.saveGState()
        for k in s.clip {
            cg.addPath(k.cgPath)
            cg.clip()
        }
        if let fill = s.fill.resolve(color, vars), s.fillOpacity > 0, let c = cgColor(fill, s.fillOpacity) {
            cg.setFillColor(c)
            cg.addPath(s.path.cgPath)
            cg.fillPath()
        }
        if let stroke = s.stroke.resolve(color, vars), s.strokeOpacity > 0, s.strokeWidth > 0,
           let c = cgColor(stroke, s.strokeOpacity) {
            cg.setStrokeColor(c)
            cg.setLineWidth(s.strokeWidth)
            cg.setLineCap(s.cap)
            cg.setLineJoin(s.join)
            if let dashes = s.dashes, !dashes.allSatisfy({ $0 <= 0 }) {
                // An odd list repeats, as in SVG.
                cg.setLineDash(phase: 0, lengths: dashes.count % 2 == 1 ? dashes + dashes : dashes)
            }
            cg.addPath(s.path.cgPath)
            cg.strokePath()
        }
        cg.restoreGState()
    }
    cg.restoreGState()
}

/// An SVG drawing as a view, `width` × `height` (square when `height` is
/// left out). One that cannot be read draws nothing.
struct SvgView: View {
    /// The SVG document.
    let xml: String
    /// Width of the box.
    let width: CGFloat
    /// Height of the box; `width` when nil.
    var height: CGFloat?
    /// `currentColor`.
    let color: RGBA
    /// The theme's `var(--…)` colours.
    var vars: [String: RGBA] = [:]

    var body: some View {
        let drawing = try? drawingOf(xml)
        Canvas { context, size in
            guard let drawing else { return }
            context.withCGContext { cg in
                paint(drawing, in: cg, size: size, color: color, vars: vars)
            }
        }
        .frame(width: width, height: height ?? width)
        .accessibilityHidden(true)
    }
}
