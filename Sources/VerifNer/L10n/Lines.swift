import Foundation

// The copy as the screens use it, around the generated table (Copy.swift).
// Kept identical to the React Native SDK (src/ui/VerifNerFlow.tsx) and the
// Flutter SDK (lib/src/ui/screens.dart), where these live next to the
// screens: the organisation's name fills `{app}`, and an organisation's own
// welcome texts replace VerifNer's.

extension Copy {
    /// In `lang`, with the organisation's public name in place of `{app}`.
    func of(_ lang: Lang, app: String) -> String {
        of(lang).replacingOccurrences(of: "{app}", with: app)
    }

    /// The organisation's own text (its branding's `texts`) when it set one
    /// that is not blank, else this line in `lang`.
    func of(_ lang: Lang, override mine: String?) -> String {
        if let mine, !mine.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return mine }
        return of(lang)
    }
}
