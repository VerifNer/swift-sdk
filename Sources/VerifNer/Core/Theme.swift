import Foundation

// Kept identical to @verifner/web, the React Native SDK (src/core/theme.ts)
// and the Flutter SDK (lib/src/core/theme.dart).
//
// Colours of the flow: the tokens of @verifner/web (light and dark), with an
// Entreprise branding laid on top, then the app's own colours. No UIKit or
// SwiftUI here: the screens turn an `RGBA` into their own colour.

/// A colour in sRGB, each channel from 0 to 1.
public struct RGBA: Sendable, Hashable {
    /// Red, 0 to 1.
    public let red: Double
    /// Green, 0 to 1.
    public let green: Double
    /// Blue, 0 to 1.
    public let blue: Double
    /// Opacity, 0 to 1.
    public let alpha: Double

    /// A colour from its channels, each from 0 to 1 (clamped).
    public init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
        self.red = min(max(red, 0), 1)
        self.green = min(max(green, 0), 1)
        self.blue = min(max(blue, 0), 1)
        self.alpha = min(max(alpha, 0), 1)
    }

    /// A colour written as `0xRRGGBB`: `RGBA(rgb: 0x2E5BFF)`.
    public init(rgb: UInt32, alpha: Double = 1) {
        self.init(
            red: Double((rgb >> 16) & 0xFF) / 255,
            green: Double((rgb >> 8) & 0xFF) / 255,
            blue: Double(rgb & 0xFF) / 255,
            alpha: alpha
        )
    }

    /// The same colour at another opacity.
    func withAlpha(_ alpha: Double) -> RGBA {
        RGBA(red: red, green: green, blue: blue, alpha: alpha)
    }
}

/// Every colour the screens use.
struct Palette: Sendable, Equatable {
    /// The dark theme.
    let dark: Bool
    /// The screen.
    var bg: RGBA
    /// Cards, tips, fields.
    var surface: RGBA
    /// Lines around cards and fields.
    var border: RGBA
    /// Titles and body text.
    var text: RGBA
    /// Help text under titles.
    var mid: RGBA
    /// Hints, captions.
    var soft: RGBA
    /// Buttons, progress, selection, the camera guides.
    var acc: RGBA
    /// A light wash of the accent.
    var accTint: RGBA
    /// Text and icons on the accent.
    var onAcc: RGBA
    /// Success text.
    let ok: RGBA
    /// Success dot.
    let okDot: RGBA
    /// Success wash.
    let okTint: RGBA
    /// Warning text.
    let warn: RGBA
    /// Warning wash.
    let warnTint: RGBA
    /// Error text.
    let bad: RGBA
    /// Error wash.
    let badTint: RGBA
    /// Illustrations, lightest.
    let illo1: RGBA
    /// Illustrations, middle.
    let illo2: RGBA
    /// Illustrations, darkest.
    let illo3: RGBA
    /// Button corner radius, in points.
    var radius: Double
    /// Screen titles.
    var titleColor: RGBA
}

private let ink = RGBA(rgb: 0x0B0C0E)
private let white = RGBA(rgb: 0xFFFFFF)

private let light = Palette(
    dark: false,
    bg: RGBA(rgb: 0xFFFFFF),
    surface: RGBA(rgb: 0xF5F5F7),
    border: RGBA(rgb: 0xE3E3E5),
    text: RGBA(rgb: 0x1D1D1F),
    mid: RGBA(rgb: 0x5F6168),
    soft: RGBA(rgb: 0x8B8E94),
    acc: RGBA(rgb: 0x2E5BFF),
    accTint: RGBA(rgb: 0xE9EFFD),
    onAcc: white,
    ok: RGBA(rgb: 0x3B7E52),
    okDot: RGBA(rgb: 0x22A052),
    okTint: RGBA(rgb: 0xE2F5E3),
    warn: RGBA(rgb: 0xC25A1F),
    warnTint: RGBA(rgb: 0xFBE7D8),
    bad: RGBA(rgb: 0xD93F37),
    badTint: RGBA(rgb: 0xF8D9D9),
    illo1: RGBA(rgb: 0xFFFFFF),
    illo2: RGBA(rgb: 0xDFE3EA),
    illo3: RGBA(rgb: 0xB9C1CE),
    radius: 12,
    titleColor: RGBA(rgb: 0x1D1D1F)
)

private let dark = Palette(
    dark: true,
    bg: RGBA(rgb: 0x0B0C0E),
    surface: RGBA(rgb: 0x16181D),
    border: RGBA(rgb: 0x262930),
    text: RGBA(rgb: 0xECEEF1),
    mid: RGBA(rgb: 0xA4A9B3),
    soft: RGBA(rgb: 0x7C828D),
    acc: RGBA(rgb: 0x4D74FF),
    accTint: RGBA(rgb: 0x4D74FF, alpha: 0.16),
    onAcc: white,
    ok: RGBA(rgb: 0x4CC382),
    okDot: RGBA(rgb: 0x2FBF7A),
    okTint: RGBA(rgb: 0x2FBF7A, alpha: 0.16),
    warn: RGBA(rgb: 0xF09A5F),
    warnTint: RGBA(rgb: 0xEE7B3D, alpha: 0.18),
    bad: RGBA(rgb: 0xF26B6B),
    badTint: RGBA(rgb: 0xF26B6B, alpha: 0.2),
    illo1: RGBA(rgb: 0x1D2026),
    illo2: RGBA(rgb: 0x2E323A),
    illo3: RGBA(rgb: 0x4A505B),
    radius: 12,
    titleColor: RGBA(rgb: 0xECEEF1)
)

private let radii: [String: Double] = ["pill": 999, "soft": 10, "square": 4]

private func channel(_ c: Double) -> Double {
    c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
}

/// Relative luminance of a colour, to pick readable text on it.
func luminance(_ c: RGBA) -> Double {
    0.2126 * channel(c.red) + 0.7152 * channel(c.green) + 0.0722 * channel(c.blue)
}

/// The text colour for a background: white or near-black, whichever
/// contrasts more (WCAG ratio). White stays only where it reads, from about
/// 4.6:1.
func textOn(_ background: RGBA) -> RGBA {
    let l = luminance(background)
    let onWhite = 1.05 / (l + 0.05)
    let onInk = (l + 0.05) / (luminance(ink) + 0.05)
    return onWhite >= onInk ? white : ink
}

/// `#RRGGBB` as a colour; nil for anything else.
func parseHex(_ hex: String?) -> RGBA? {
    guard let hex, hex.utf8.count == 7, hex.first == "#" else { return nil }
    let digits = hex.dropFirst()
    guard digits.allSatisfy(\.isHexDigit), digits.allSatisfy(\.isASCII),
          let value = UInt32(digits, radix: 16) else { return nil }
    return RGBA(rgb: value)
}

/// The colours an app may set; one left out keeps VerifNer's.
public struct AppearanceColors: Sendable, Equatable {
    /// Buttons, progress, selection, the camera guides.
    public var accent: RGBA?
    /// Text and icons on the accent; by default white or near-black from the
    /// accent's lightness.
    public var onAccent: RGBA?
    /// The screen.
    public var background: RGBA?
    /// Cards, tips, fields.
    public var surface: RGBA?
    /// Lines around cards and fields.
    public var border: RGBA?
    /// Titles and body text.
    public var text: RGBA?
    /// Help text under titles.
    public var textSecondary: RGBA?
    /// Hints, captions.
    public var textMuted: RGBA?

    /// The colours an app may set.
    public init(
        accent: RGBA? = nil,
        onAccent: RGBA? = nil,
        background: RGBA? = nil,
        surface: RGBA? = nil,
        border: RGBA? = nil,
        text: RGBA? = nil,
        textSecondary: RGBA? = nil,
        textMuted: RGBA? = nil
    ) {
        self.accent = accent
        self.onAccent = onAccent
        self.background = background
        self.surface = surface
        self.border = border
        self.text = text
        self.textSecondary = textSecondary
        self.textMuted = textMuted
    }
}

/// The app's own look for the flow. Logo, texts and button shape come from
/// the console's branding (Entreprise plan).
public struct Appearance: Sendable, Equatable {
    /// Used in the light theme, and in the dark one when `darkColors` is not
    /// set.
    public var colors: AppearanceColors?
    /// Used in the dark theme.
    public var darkColors: AppearanceColors?
    /// A font family the app registers (`UIAppFonts`), with its regular
    /// and medium weights. Figtree, shipped with the SDK, when not set.
    public var fontFamily: String?
    /// Screen titles; `fontFamily` when not set.
    public var headingFontFamily: String?

    /// The app's own look for the flow.
    public init(
        colors: AppearanceColors? = nil,
        darkColors: AppearanceColors? = nil,
        fontFamily: String? = nil,
        headingFontFamily: String? = nil
    ) {
        self.colors = colors
        self.darkColors = darkColors
        self.fontFamily = fontFamily
        self.headingFontFamily = headingFontFamily
    }
}

/// The flow's theme.
public enum ThemeChoice: String, Sendable, Equatable, CaseIterable {
    /// Light.
    case light
    /// Dark.
    case dark
    /// The phone's.
    case auto
}

private func tint(_ c: RGBA, dark: Bool) -> RGBA {
    c.withAlpha(dark ? Double(0x33) / 255 : Double(0x1F) / 255)
}

/// The colours for a theme. `systemDark` is the phone's appearance, used
/// when neither the option nor the branding sets a theme.
func palette(
    _ theme: ThemeChoice,
    systemDark: Bool,
    brand: Branding? = nil,
    appearance: Appearance? = nil
) -> Palette {
    let isDark: Bool
    switch brand?.theme {
    case "dark": isDark = true
    case "light": isDark = false
    default: isDark = theme == .auto ? systemDark : theme == .dark
    }
    var out = isDark ? dark : light
    let titleInAccent = brand?.titleColor ?? false
    if let brandColor = parseHex(brand?.color) {
        out.acc = brandColor
        out.accTint = tint(brandColor, dark: isDark)
        out.onAcc = textOn(brandColor)
    }
    out.radius = brand?.radius.flatMap { radii[$0] } ?? 12
    out.titleColor = titleInAccent ? out.acc : out.text
    // The app's own colours, the most specific: over VerifNer's and the
    // console's.
    let mine = isDark ? (appearance?.darkColors ?? appearance?.colors) : appearance?.colors
    guard let mine else { return out }
    if let accent = mine.accent {
        out.acc = accent
        out.accTint = tint(accent, dark: isDark)
        out.onAcc = mine.onAccent ?? textOn(accent)
    } else if let onAccent = mine.onAccent {
        out.onAcc = onAccent
    }
    if let c = mine.background { out.bg = c }
    if let c = mine.surface { out.surface = c }
    if let c = mine.border { out.border = c }
    if let c = mine.text { out.text = c }
    if let c = mine.textSecondary { out.mid = c }
    if let c = mine.textMuted { out.soft = c }
    if titleInAccent, let accent = mine.accent {
        out.titleColor = accent
    } else if !titleInAccent, let text = mine.text {
        out.titleColor = text
    }
    return out
}
