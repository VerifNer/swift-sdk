import CoreText
import SwiftUI
import UIKit

// Kept identical to the Flutter SDK (lib/src/ui/kit.dart, `FlowScope` and
// `Txt`) and the React Native SDK (src/ui/kit.tsx, `FlowContext`, and
// src/core/theme.ts, `fontFor`).
//
// What the screens read from the theme of Core/Theme.swift: an `RGBA` as a
// SwiftUI colour, the palette and the language in the environment, the
// app's fonts (or Figtree, shipped with the SDK) at the person's text size,
// and the corners a branding chooses.

extension RGBA {
    /// The colour for SwiftUI, in sRGB.
    var color: Color {
        Color(.sRGB, red: red, green: green, blue: blue, opacity: alpha)
    }
}

/// What every screen reads: the colours, the language, the fonts and the
/// branding switches.
struct FlowScope {
    /// The colours.
    var palette: Palette
    /// The language shown.
    var lang: Lang
    /// The native photo work; nil only outside the flow (previews, tests).
    var ops: (any ImageOps)?
    /// The settings and links the screens open; nil only outside the flow.
    var links: (any SystemLinks)?
    /// The app's font family, or Figtree (`defaultFontFamily`) when nil.
    var fontFamily: String?
    /// The titles' font family; `fontFamily` when nil.
    var headingFontFamily: String?
    /// The "Sécurisé par VerifNer" line.
    var showSecured = true
    /// The progress bar.
    var showProgress = true
    /// An Entreprise branding applies: the progress fill takes its colour.
    var branded = false

    /// `c` in the flow's language.
    func t(_ c: Copy) -> String { c.of(lang) }

    /// The theme's colours for the drawings' `var(--vn-…)`.
    var vars: [String: RGBA] {
        [
            "--vn-acc": palette.acc,
            "--vn-illo-1": palette.illo1,
            "--vn-illo-2": palette.illo2,
            "--vn-illo-3": palette.illo3,
        ]
    }
}

private struct FlowScopeKey: EnvironmentKey {
    // VerifNer's light theme in French: what a kit view shows outside the
    // flow (a preview).
    static var defaultValue: FlowScope {
        FlowScope(palette: palette(.light, systemDark: false), lang: .fr)
    }
}

extension EnvironmentValues {
    /// The flow's theme, language and switches.
    var flow: FlowScope {
        get { self[FlowScopeKey.self] }
        set { self[FlowScopeKey.self] = newValue }
    }

    /// Leaving the flow from its first page: a screen with no back button
    /// shows a close button in its place.
    var flowExit: FlowExit? {
        get { self[FlowExitKey.self] }
        set { self[FlowExitKey.self] = newValue }
    }
}

/// What the first page's close button does: the app's `onExit`.
struct FlowExit: Sendable {
    let run: @MainActor @Sendable () -> Void
}

private struct FlowExitKey: EnvironmentKey {
    static let defaultValue: FlowExit? = nil
}

// ── Corners ───────────────────────────────────────────────────────────────

/// A card's corners (illustrations): the branding's square corners stay
/// square, anything else is 18.
func cardRadius(_ p: Palette) -> CGFloat { p.radius == 4 ? 4 : 18 }

/// A text field's corners: square with square buttons, else 12.
func fieldRadius(_ p: Palette) -> CGFloat { p.radius == 4 ? 4 : 12 }

/// A corner radius no larger than half the shorter side: `pill` (999) is a
/// capsule whatever the height.
func clampedRadius(_ radius: CGFloat, in size: CGSize) -> CGFloat {
    max(0, min(radius, min(size.width, size.height) / 2))
}

/// A rounded rectangle whose radius never exceeds half its shorter side.
struct Rounded: Shape {
    /// The radius asked for.
    let radius: CGFloat

    func path(in rect: CGRect) -> Path {
        let r = clampedRadius(radius, in: rect.size)
        return Path(roundedRect: rect, cornerRadius: r, style: .continuous)
    }
}

// ── Type ──────────────────────────────────────────────────────────────────

/// The largest text size the flow follows: the layouts stay as designed
/// up to it, bigger sizes read at this one.
let largestTypeSize = DynamicTypeSize.accessibility2

private func category(_ size: DynamicTypeSize) -> UIContentSizeCategory {
    switch size {
    case .xSmall: return .extraSmall
    case .small: return .small
    case .medium: return .medium
    case .large: return .large
    case .xLarge: return .extraLarge
    case .xxLarge: return .extraExtraLarge
    case .xxxLarge: return .extraExtraExtraLarge
    case .accessibility1: return .accessibilityMedium
    case .accessibility2: return .accessibilityLarge
    case .accessibility3: return .accessibilityExtraLarge
    case .accessibility4: return .accessibilityExtraExtraLarge
    case .accessibility5: return .accessibilityExtraExtraExtraLarge
    @unknown default: return .large
    }
}

/// `size` as designed (at the default text size, Large) scaled to the
/// person's text size, the way body text grows, up to `largestTypeSize`.
func scaledSize(_ size: CGFloat, for typeSize: DynamicTypeSize) -> CGFloat {
    let capped = min(typeSize, largestTypeSize)
    let traits = UITraitCollection(preferredContentSizeCategory: category(capped))
    return UIFontMetrics(forTextStyle: .body).scaledValue(for: size, compatibleWith: traits)
}

/// The UIKit weight of a SwiftUI one; the flow uses 400 and 500.
func uiWeight(_ w: Font.Weight) -> UIFont.Weight {
    switch w {
    case .ultraLight: return .ultraLight
    case .thin: return .thin
    case .light: return .light
    case .medium: return .medium
    case .semibold: return .semibold
    case .bold: return .bold
    case .heavy: return .heavy
    case .black: return .black
    default: return .regular
    }
}

/// The flow's font when the app gives none: Figtree (SIL Open Font License
/// 1.1), regular and medium, shipped in `Resources/Fonts` with its licence.
let defaultFontFamily = "Figtree"

/// Registers the package's Figtree faces for this process, once, before
/// the first font is looked up. A face already registered (by an earlier
/// call, or by an app that ships Figtree itself) is left as it is.
private enum BundledFonts {
    static let registered: Void = {
        for name in ["Figtree-Regular", "Figtree-Medium"] {
            guard let url = Bundle.module.url(forResource: name, withExtension: "ttf", subdirectory: "Fonts") else { continue }
            // False with "already registered" on a second call: harmless.
            _ = CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }()
}

/// The faces already chosen, by family and weight.
@MainActor
private var faces: [String: String?] = [:]

/// The face of `family` nearest `weight`, upright ones only; nil when the
/// app did not register that family.
@MainActor
private func faceName(_ family: String, _ weight: UIFont.Weight) -> String? {
    let key = "\(family)|\(weight.rawValue)"
    if let hit = faces[key] { return hit }
    var best: (name: String, distance: CGFloat)?
    for name in UIFont.fontNames(forFamilyName: family) {
        guard let f = UIFont(name: name, size: 12) else { continue }
        if f.fontDescriptor.symbolicTraits.contains(.traitItalic) { continue }
        let traits = f.fontDescriptor.object(forKey: .traits) as? [UIFontDescriptor.TraitKey: Any]
        let w = (traits?[.weight] as? CGFloat) ?? 0
        let d = abs(w - weight.rawValue)
        if d < best?.distance ?? .infinity { best = (name, d) }
    }
    faces[key] = best?.name
    return best?.name
}

/// The flow's font at `size` points and `weight`: `family` when the app
/// gives one, Figtree when it gives none (nil or empty). A family the app
/// did not register (`UIAppFonts`) falls back to the system font.
@MainActor
func flowFont(family: String?, size: CGFloat, weight: Font.Weight) -> UIFont {
    _ = BundledFonts.registered
    let w = uiWeight(weight)
    let wanted = family.flatMap { $0.isEmpty ? nil : $0 } ?? defaultFontFamily
    if let name = faceName(wanted, w), let f = UIFont(name: name, size: size) {
        return f
    }
    return .systemFont(ofSize: size, weight: w)
}
