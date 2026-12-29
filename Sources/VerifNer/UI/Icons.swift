// Kept identical to the React Native SDK (src/ui/icons.ts) and the Flutter
// SDK (lib/src/ui/icons.dart): inline SVG from @verifner/web, unchanged.
// Icons (Lucide shapes, 24 grid, stroke follows the text colour), the
// VerifNer mark and the illustrations. `Svg.swift` draws them; the
// `var(--vn-…)` colours are the theme's. Copied by hand, as in the Flutter
// SDK: `IconsTests` checks the numbers against the React Native SDK's.

private func icon(_ body: String) -> String {
    #"<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">"#
        + body + "</svg>"
}

/// The icons. Each name says what it is.
enum VnIcons {
    static let close = icon(#"<path d="M18 6 6 18M6 6l12 12"/>"#)
    static let back = icon(#"<path d="m15 18-6-6 6-6"/>"#)
    static let globe = icon(#"<circle cx="12" cy="12" r="10"/><path d="M12 2a14.5 14.5 0 0 0 0 20 14.5 14.5 0 0 0 0-20"/><path d="M2 12h20"/>"#)
    static let clock = icon(#"<circle cx="12" cy="12" r="10"/><path d="M12 6v6l4 2"/>"#)
    static let card = icon(#"<rect x="2" y="5" width="20" height="14" rx="2"/><circle cx="8" cy="12" r="2"/><path d="M14 10h4M14 14h4"/>"#)
    static let passport = icon(#"<path d="M4 19.5v-15A2.5 2.5 0 0 1 6.5 2H20v20H6.5a2.5 2.5 0 0 1 0-5H20"/><circle cx="12" cy="10" r="3"/>"#)
    static let face = icon(#"<path d="M3 7V5a2 2 0 0 1 2-2h2M17 3h2a2 2 0 0 1 2 2v2M21 17v2a2 2 0 0 1-2 2h-2M7 21H5a2 2 0 0 1-2-2v-2"/><path d="M8 14s1.5 2 4 2 4-2 4-2"/><path d="M9 9h.01M15 9h.01"/>"#)
    static let shield = icon(#"<path d="M20 13c0 5-3.5 7.5-7.66 8.95a1 1 0 0 1-.67-.01C7.5 20.5 4 18 4 13V6a1 1 0 0 1 1-1c2 0 4.5-1.2 6.24-2.72a1.17 1.17 0 0 1 1.52 0C14.51 3.81 17 5 19 5a1 1 0 0 1 1 1z"/><path d="m9 12 2 2 4-4"/>"#)
    static let sun = icon(#"<circle cx="12" cy="12" r="4"/><path d="M12 2v2M12 20v2M4.93 4.93l1.41 1.41M17.66 17.66l1.41 1.41M2 12h2M20 12h2M6.34 17.66l-1.41 1.41M19.07 4.93l-1.41 1.41"/>"#)
    static let flat = icon(#"<path d="m12 2 10 5-10 5L2 7z"/><path d="m2 17 10 5 10-5"/><path d="m2 12 10 5 10-5"/>"#)
    static let corners = icon(#"<path d="M3 7V5a2 2 0 0 1 2-2h2M17 3h2a2 2 0 0 1 2 2v2M21 17v2a2 2 0 0 1-2 2h-2M7 21H5a2 2 0 0 1-2-2v-2"/>"#)
    static let sparkle = icon(#"<path d="M12 3l1.9 5.1L19 10l-5.1 1.9L12 17l-1.9-5.1L5 10l5.1-1.9z"/><path d="M4 20 20 4"/>"#)
    static let glasses = icon(#"<circle cx="6" cy="15" r="4"/><circle cx="18" cy="15" r="4"/><path d="M14 15a2 2 0 0 0-4 0M2.5 13 5 7c.7-1.3 1.4-2 3-2M21.5 13 19 7c-.7-1.3-1.5-2-3-2"/>"#)
    static let user = icon(#"<circle cx="12" cy="8" r="5"/><path d="M20 21a8 8 0 0 0-16 0"/>"#)
    static let eye = icon(#"<path d="M2 12s3-7 10-7 10 7 10 7-3 7-10 7-10-7-10-7Z"/><circle cx="12" cy="12" r="3"/>"#)
    static let camera = icon(#"<path d="M14.5 4h-5L7 7H4a2 2 0 0 0-2 2v9a2 2 0 0 0 2 2h16a2 2 0 0 0 2-2V9a2 2 0 0 0-2-2h-3z"/><circle cx="12" cy="13" r="3"/>"#)
    static let upload = icon(#"<path d="M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4"/><path d="m17 8-5-5-5 5"/><path d="M12 3v12"/>"#)
    static let image = icon(#"<rect x="3" y="3" width="18" height="18" rx="2"/><circle cx="9" cy="9" r="2"/><path d="m21 15-3.09-3.09a2 2 0 0 0-2.82 0L6 21"/>"#)
    static let check = icon(#"<path d="M20 6 9 17l-5-5"/>"#)
    static let retry = icon(#"<path d="M3 12a9 9 0 0 1 9-9 9.75 9.75 0 0 1 6.74 2.74L21 8"/><path d="M21 3v5h-5"/><path d="M21 12a9 9 0 0 1-9 9 9.75 9.75 0 0 1-6.74-2.74L3 16"/><path d="M8 16H3v5"/>"#)
    static let flip = icon(#"<path d="M21 12a9 9 0 1 1-9-9c2.52 0 4.93 1 6.74 2.74L21 8"/><path d="M21 3v5h-5"/>"#)
    static let chevron = icon(#"<path d="m6 9 6 6 6-6"/>"#)
    static let alert = icon(#"<circle cx="12" cy="12" r="10"/><path d="M12 8v4M12 16h.01"/>"#)
    static let scan = icon(#"<path d="M3 7V5a2 2 0 0 1 2-2h2M17 3h2a2 2 0 0 1 2 2v2M21 17v2a2 2 0 0 1-2 2h-2M7 21H5a2 2 0 0 1-2-2v-2"/><path d="M7 12h10"/>"#)
    static let hourglass = icon(#"<path d="M5 22h14M5 2h14M17 22v-4.17a2 2 0 0 0-.59-1.42L12 12l-4.41 4.41A2 2 0 0 0 7 17.83V22M7 2v4.17a2 2 0 0 0 .59 1.42L12 12l4.41-4.41A2 2 0 0 0 17 6.17V2"/>"#)
}

/// The brand kit's symbol: the spiral follows the text colour, the dot is
/// the accent.
let mark = #"<svg viewBox="8 6.5 32 35.5" aria-hidden="true"><path d="M33 26A9 9 0 0 1 15 26A12.5 12.5 0 0 1 40 26A16 16 0 0 1 8 26A19.5 19.5 0 0 1 27.5 6.5A2 2 0 0 1 27.5 10.5A15.5 15.5 0 0 0 12 26A12 12 0 0 0 36 26A8.5 8.5 0 0 0 19 26A5 5 0 0 0 29 26A2 2 0 0 1 33 26Z" fill="currentColor"/><path d="M22 25A2.5 2.5 0 1 0 27 25A2.5 2.5 0 1 0 22 25Z" fill="var(--vn-acc)"/></svg>"#

// Illustrations: drawn on a 240 × 150 canvas, in the SDK's own colours.

/// A number as JavaScript prints it: `44`, `89.5`, never `44.0`.
private func js(_ v: Double) -> String {
    v == v.rounded() && abs(v) < 1e15 ? String(Int(v)) : String(v)
}

private func corners(_ x: Int, _ y: Int, _ w: Int, _ h: Int) -> String {
    let l = 16
    return #"<g stroke="var(--vn-acc)" stroke-width="3.5" stroke-linecap="round" fill="none">"#
        + #"<path d="M\#(x) \#(y + l)V\#(y)H\#(x + l)"/><path d="M\#(x + w - l) \#(y)H\#(x + w)V\#(y + l)"/>"#
        + #"<path d="M\#(x + w) \#(y + h - l)V\#(y + h)H\#(x + w - l)"/><path d="M\#(x + l) \#(y + h)H\#(x)V\#(y + h - l)"/></g>"#
}

/// The paper CNI: one tall page, portrait at the top right, fingerprint at
/// the bottom right.
private func oldCardIllustration() -> String {
    let w = 96
    let h = 126
    let x = (240 - w) / 2
    let y = (150 - h) / 2
    func line(_ top: Int, _ width: Int) -> String {
        #"<rect x="\#(x + 10)" y="\#(top)" width="\#(width)" height="4" rx="2" fill="var(--vn-illo-2)"/>"#
    }
    let lines1 = [12, 20, 28, 36, 44].enumerated().map { line(y + $1, $0 % 2 == 1 ? 34 : 46) }.joined()
    let lines2 = [74, 82, 90, 98, 106].enumerated().map { line(y + $1, $0 % 2 == 1 ? 30 : 44) }.joined()
    return #"<svg viewBox="0 0 240 150" aria-hidden="true">"#
        + #"<rect x="\#(x)" y="\#(y)" width="\#(w)" height="\#(h)" rx="5" fill="var(--vn-illo-1)" stroke="var(--vn-illo-2)"/>"#
        + #"<rect x="\#(x + w - 34)" y="\#(y + 8)" width="26" height="32" rx="3" fill="var(--vn-illo-2)"/>"#
        + #"<circle cx="\#(x + w - 21)" cy="\#(y + 20)" r="6" fill="var(--vn-illo-3)"/>"#
        + lines1
        + #"<rect x="\#(x + 10)" y="\#(y + 56)" width="\#(w - 20)" height="9" rx="2" fill="none" stroke="var(--vn-illo-3)"/>"#
        + lines2
        + #"<rect x="\#(x + w - 30)" y="\#(y + 80)" width="22" height="30" rx="3" fill="var(--vn-illo-2)"/>"#
        + #"<ellipse cx="\#(x + w - 19)" cy="\#(y + 96)" rx="6" ry="9" fill="var(--vn-illo-3)"/>"#
        + corners(x - 10, y - 8, w + 20, h + 16) + "</svg>"
}

/// What the document illustration shows.
enum DocumentArt: Sendable, CaseIterable {
    /// A card's front.
    case cni
    /// The paper CNI.
    case cniOld
    /// A passport's data page.
    case passport
    /// A card's back.
    case back
}

/// A card (or a passport data page) lying flat inside the capture frame.
func documentIllustration(_ kind: DocumentArt) -> String {
    if kind == .cniOld { return oldCardIllustration() }
    let passport = kind == .passport
    let w = passport ? 150 : 152
    let h = passport ? 106 : 96
    let x = (240 - w) / 2
    let y = (150 - h) / 2
    let face = #"<rect x="\#(x + 12)" y="\#(y + 16)" width="\#(passport ? 34 : 32)" height="\#(passport ? 42 : 40)" rx="4" fill="var(--vn-illo-2)"/>"#
        + #"<circle cx="\#(x + 12 + 16)" cy="\#(y + 30)" r="7" fill="var(--vn-illo-3)"/><path d="M\#(x + 16) \#(y + 54)c2-8 22-8 24 0" fill="var(--vn-illo-3)"/>"#
    func lines(_ n: Int, _ top: Int, _ left: Int) -> String {
        (0..<n).map {
            #"<rect x="\#(left)" y="\#(top + $0 * 10)" width="\#($0 % 2 == 1 ? 44 : 64)" height="5" rx="2.5" fill="var(--vn-illo-2)"/>"#
        }.joined()
    }
    func mrz(_ top: Int, _ n: Int) -> String {
        (0..<n).map {
            #"<rect x="\#(x + 12)" y="\#(top + $0 * 8)" width="\#(w - 24)" height="4" rx="2" fill="var(--vn-illo-3)" opacity=".7"/>"#
        }.joined()
    }
    let inside: String
    if kind == .back {
        inside = lines(2, y + 14, x + 12)
            + #"<rect x="\#(x + w - 40)" y="\#(y + 12)" width="28" height="28" rx="3" fill="var(--vn-illo-2)"/>"#
            + mrz(y + h - 32, 3)
    } else if passport {
        inside = face + lines(4, y + 18, x + 56) + mrz(y + h - 22, 2)
    } else {
        inside = face + lines(4, y + 18, x + 54)
            + #"<rect x="\#(x + w - 30)" y="\#(y + 10)" width="18" height="12" rx="2" fill="var(--vn-illo-2)"/>"#
    }
    return #"<svg viewBox="0 0 240 150" aria-hidden="true">"#
        + #"<rect x="\#(x)" y="\#(y)" width="\#(w)" height="\#(h)" rx="\#(passport ? 6 : 9)" fill="var(--vn-illo-1)" stroke="var(--vn-illo-2)"/>"#
        + inside + corners(x - 10, y - 10, w + 20, h + 20) + "</svg>"
}

/// The welcome screen, when no branding logo or name stands there: a card
/// and a face in the scan frame, its line across the face. The same bytes
/// as the React Native and Flutter SDKs' `welcomeIllustration`.
let welcomeIllustration: String = #"<svg viewBox="0 0 240 150" aria-hidden="true">"#
    + #"<rect x="22" y="30" width="124" height="80" rx="9" fill="var(--vn-illo-1)" stroke="var(--vn-illo-2)"/>"#
    + #"<rect x="34" y="44" width="28" height="36" rx="4" fill="var(--vn-illo-2)"/>"#
    + #"<circle cx="48" cy="57" r="6.5" fill="var(--vn-illo-3)"/>"#
    + #"<path d="M37 78c2-7 20-7 22 0" fill="var(--vn-illo-3)"/>"#
    + #"<rect x="70" y="48" width="58" height="5" rx="2.5" fill="var(--vn-illo-2)"/>"#
    + #"<rect x="70" y="58" width="40" height="5" rx="2.5" fill="var(--vn-illo-2)"/>"#
    + #"<rect x="70" y="68" width="50" height="5" rx="2.5" fill="var(--vn-illo-2)"/>"#
    + #"<rect x="34" y="92" width="100" height="4" rx="2" fill="var(--vn-illo-3)" opacity=".7"/>"#
    + #"<rect x="134" y="38" width="76" height="98" rx="14" fill="var(--vn-illo-1)" stroke="var(--vn-illo-2)"/>"#
    + #"<circle cx="172" cy="76" r="17" fill="var(--vn-illo-3)"/>"#
    + #"<path d="M142 136c3-21 16-30 30-30s27 9 30 30z" fill="var(--vn-illo-3)"/>"#
    + #"<circle cx="166" cy="74" r="1.8" fill="var(--vn-illo-1)"/><circle cx="178" cy="74" r="1.8" fill="var(--vn-illo-1)"/>"#
    + #"<path d="M167 82c3 3 7 3 10 0" stroke="var(--vn-illo-1)" stroke-width="2" fill="none" stroke-linecap="round"/>"#
    + #"<rect x="128" y="93" width="88" height="3.5" rx="1.75" fill="var(--vn-acc)" opacity=".85"/>"#
    + #"<g stroke="var(--vn-acc)" stroke-width="3.5" stroke-linecap="round" fill="none"><path d="M126 46V30H142"/><path d="M202 30H218V46"/><path d="M218 128V144H202"/><path d="M142 144H126V128"/></g></svg>"#

/// Head and shoulders inside the selfie oval.
let selfieIllustration = #"<svg viewBox="0 0 240 150" aria-hidden="true">"#
    + #"<ellipse cx="120" cy="72" rx="44" ry="58" fill="none" stroke="var(--vn-acc)" stroke-width="3.5" stroke-dasharray="8 7"/>"#
    + #"<circle cx="120" cy="62" r="22" fill="var(--vn-illo-3)"/>"#
    + #"<path d="M84 124c4-24 20-34 36-34s32 10 36 34" fill="var(--vn-illo-3)"/>"#
    + #"<circle cx="112" cy="60" r="2" fill="var(--vn-illo-1)"/><circle cx="128" cy="60" r="2" fill="var(--vn-illo-1)"/>"#
    + #"<path d="M113 70c4 4 10 4 14 0" stroke="var(--vn-illo-1)" stroke-width="2" fill="none" stroke-linecap="round"/></svg>"#

/// The card turning over, between the front and the back.
let flipIllustration = #"<svg viewBox="0 0 240 150" aria-hidden="true">"#
    + #"<rect x="40" y="38" width="96" height="62" rx="7" fill="var(--vn-illo-1)" stroke="var(--vn-illo-2)" transform="rotate(-8 88 69)"/>"#
    + #"<rect x="52" y="50" width="22" height="26" rx="3" fill="var(--vn-illo-2)" transform="rotate(-8 88 69)"/>"#
    + #"<rect x="112" y="52" width="92" height="60" rx="7" fill="var(--vn-illo-1)" stroke="var(--vn-illo-2)" transform="rotate(6 158 82)"/>"#
    + #"<g transform="rotate(6 158 82)"><rect x="122" y="92" width="72" height="4" rx="2" fill="var(--vn-illo-3)" opacity=".7"/><rect x="122" y="100" width="72" height="4" rx="2" fill="var(--vn-illo-3)" opacity=".7"/></g>"#
    + #"<path d="M100 22c22-10 46-6 60 12" fill="none" stroke="var(--vn-acc)" stroke-width="3" stroke-linecap="round"/>"#
    + #"<path d="m152 20 9 14-16 2" fill="none" stroke="var(--vn-acc)" stroke-width="3" stroke-linecap="round" stroke-linejoin="round"/></svg>"#

/// The chip step: the back of the phone laid on the document, with the spot
/// where its reader is. Android phones read in the middle of the back, an
/// iPhone at its top edge; a card's chip is under its centre, a passport's
/// in its cover (drawn closed, with the ICAO chip symbol). The phone's
/// outline is `currentColor` (the text colour), its reader the accent. This
/// SDK always draws an iPhone; `ios` is kept so the drawing stays the other
/// SDKs' one, number for number.
func chipIllustration(ios: Bool = true, passport: Bool) -> String {
    func rect(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ rx: Double, _ fill: String, _ extra: String = "") -> String {
        #"<rect x="\#(js(x))" y="\#(js(y))" width="\#(js(w))" height="\#(js(h))" rx="\#(js(rx))" fill="\#(fill)" \#(extra)/>"#
    }
    func circle(_ cx: Double, _ cy: Double, _ r: Double, _ extra: String) -> String {
        #"<circle cx="\#(js(cx))" cy="\#(js(cy))" r="\#(js(r))" \#(extra)/>"#
    }

    let document: String
    if !passport {
        let x = 60.0
        let y = 37.0
        document = rect(x, y, 120, 76, 8, "var(--vn-illo-1)", #"stroke="var(--vn-illo-2)" stroke-width="1.5""#)
            + rect(x + 10, y + 12, 26, 32, 3, "var(--vn-illo-2)")
            + circle(x + 23, y + 24, 6, #"fill="var(--vn-illo-3)""#)
            + #"<path d="M\#(js(x + 14)) \#(js(y + 41))c2-7 16-7 18 0" fill="var(--vn-illo-3)"/>"#
            + [0, 1, 2, 3].map { rect(x + 44, y + 14 + Double($0) * 9, $0 % 2 == 1 ? 40 : 56, 4, 2, "var(--vn-illo-2)") }.joined()
            + rect(x + 94, y + 10, 16, 11, 2, "var(--vn-illo-3)")
    } else {
        let x = 78.0
        let y = 17.0
        let cx = x + 42
        let ink = #"fill="none" stroke="var(--vn-illo-1)" stroke-width="1.6""#
        document = rect(x, y, 84, 116, 6, "var(--vn-illo-3)")
            + rect(x + 78, y + 2, 4, 112, 2, "var(--vn-illo-2)")
            + rect(cx - 22, y + 16, 44, 4, 2, "var(--vn-illo-1)")
            + circle(cx, y + 40, 15, ink)
            // The ICAO chip symbol, as on the cover of an e-passport.
            + rect(cx - 11, y + 82, 22, 15, 3, "none", #"stroke="var(--vn-illo-1)" stroke-width="1.6""#)
            + circle(cx, y + 89.5, 3.6, ink)
    }

    // The back of the phone, half see-through so the document shows under it.
    let android = !ios
    let py = android ? 13.0 : 56.0
    let phone = rect(87, py, 66, 124, 12, "var(--vn-illo-1)", #"fill-opacity=".86" stroke="currentColor" stroke-width="2""#)
        + rect(95, py + 8, 20, 26, 7, "var(--vn-illo-2)")
        + circle(105, py + 16, 4, #"fill="var(--vn-illo-3)""#)
        + circle(105, py + 27, 4, #"fill="var(--vn-illo-3)""#)

    let (rx, ry) = android ? (120.0, 80.0) : (120.0, 68.0)
    let reader = circle(rx, ry, 5, #"fill="var(--vn-acc)""#)
        + circle(rx, ry, 12, #"fill="none" stroke="var(--vn-acc)" stroke-width="2" opacity=".55""#)
        + (android ? circle(rx, ry, 20, #"fill="none" stroke="var(--vn-acc)" stroke-width="2" opacity=".28""#) : "")

    return #"<svg viewBox="0 0 240 150" aria-hidden="true">"# + document + phone + reader + "</svg>"
}
