// Nafa's look (a fictional fintech), and the same colours handed to the
// VerifNer flow through `appearance`, so it feels like part of the app.
import SwiftUI
import VerifNer

/// Nafa's colours, as numbers: the app's and the flow's come from here.
enum Hex {
    static let bg: UInt32 = 0x0C0D10
    static let surface: UInt32 = 0x16181D
    static let surface2: UInt32 = 0x111317
    static let border: UInt32 = 0x23262E
    static let line: UInt32 = 0x333842
    static let text: UInt32 = 0xECEEF1
    static let mid: UInt32 = 0x9AA1AB
    static let soft: UInt32 = 0x6F7682
    static let accent: UInt32 = 0xF5A524
    static let onAccent: UInt32 = 0x15120A
    static let ok: UInt32 = 0x6FE0A0
    static let okBg: UInt32 = 0x17301F
    static let warnBg: UInt32 = 0x33270F
    static let bad: UInt32 = 0xF26B6B
    static let badBg: UInt32 = 0x3A1A1C
    static let info: UInt32 = 0x8FB0FF
    static let infoBg: UInt32 = 0x1A2340
    static let code: UInt32 = 0x0A0B0D
    static let handle: UInt32 = 0x39424C
}

/// Nafa's colours.
enum C {
    static let bg = Color(Hex.bg)
    static let surface = Color(Hex.surface)
    static let surface2 = Color(Hex.surface2)
    static let border = Color(Hex.border)
    static let line = Color(Hex.line)
    static let text = Color(Hex.text)
    static let mid = Color(Hex.mid)
    static let soft = Color(Hex.soft)
    static let accent = Color(Hex.accent)
    static let onAccent = Color(Hex.onAccent)
    static let ok = Color(Hex.ok)
    static let okBg = Color(Hex.okBg)
    static let warn = Color(Hex.accent)
    static let warnBg = Color(Hex.warnBg)
    static let bad = Color(Hex.bad)
    static let badBg = Color(Hex.badBg)
    static let info = Color(Hex.info)
    static let infoBg = Color(Hex.infoBg)
    static let code = Color(Hex.code)
    static let handle = Color(Hex.handle)
}

extension Color {
    init(_ rgb: UInt32) {
        self.init(
            .sRGB,
            red: Double((rgb >> 16) & 0xFF) / 255,
            green: Double((rgb >> 8) & 0xFF) / 255,
            blue: Double(rgb & 0xFF) / 255
        )
    }
}

/// The flow in Nafa's colours. Fonts: the system's (an app passes its own
/// with `fontFamily`, registered in its Info.plist).
let flowAppearance = Appearance(
    colors: AppearanceColors(
        accent: RGBA(rgb: Hex.accent),
        onAccent: RGBA(rgb: Hex.onAccent),
        background: RGBA(rgb: Hex.bg),
        surface: RGBA(rgb: Hex.surface),
        border: RGBA(rgb: Hex.border),
        text: RGBA(rgb: Hex.text),
        textSecondary: RGBA(rgb: Hex.mid),
        textMuted: RGBA(rgb: Hex.soft)
    )
)
