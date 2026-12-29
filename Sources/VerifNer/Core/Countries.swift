import Foundation

// Kept identical to @verifner/web (src/countries.ts), the React Native SDK
// (src/core/countries.ts) and the Flutter SDK (lib/src/core/countries.dart).
//
// The issuing country the person picks on the document screen. Pure: the
// list, the documents read for each country, the search. The table is
// generated (CountryData.swift).
//
// What each country offers follows the API's supported documents: a
// passport for every ICAO state; an identity card only where the extraction
// prompt describes it.

/// A country, by its codes.
struct Country: Sendable, Equatable, Hashable, CustomStringConvertible {
    /// Alpha-3, as a passport's MRZ writes it: NER, SEN.
    let code: String
    /// Alpha-2, for the name and the flag: NE, SN.
    let alpha2: String

    var description: String { "Country(\(code))" }
}

/// Alpha-2 → alpha-3.
let alpha3: [String: String] = Dictionary(
    alpha3Table.map { ($0.alpha2, $0.alpha3) },
    uniquingKeysWith: { first, _ in first }
)

/// Alpha-3 → alpha-2.
private let alpha2: [String: String] = Dictionary(
    alpha3Table.map { ($0.alpha3, $0.alpha2) },
    uniquingKeysWith: { first, _ in first }
)

/// Every country the picker offers, alpha-3.
let countryCodes: [String] = alpha3Table.map(\.alpha3)

/// Shown first, before the alphabetical list: the countries whose cards are
/// read, and their neighbours.
let nearby = ["NER", "MLI", "BFA", "SEN", "CIV", "GHA", "NGA", "BEN", "TGO", "TCD"]

/// Which identity card is read for a country, and how the picker describes
/// it.
enum CardKind: Sendable, Equatable {
    /// The AES card (Mali, Burkina Faso).
    case aes
    /// Niger's cards: the AES card and the older plastic one.
    case ner
    /// The ECOWAS biometric card.
    case ecowas
    /// The Ghana Card.
    case ghana
}

private let cards: [String: CardKind] = [
    "NER": .ner,
    "MLI": .aes,
    "BFA": .aes,
    "SEN": .ecowas,
    "CIV": .ecowas,
    "GHA": .ghana,
]

/// The card read for this country, or nil: then only the passport is
/// offered.
func cardOf(_ code: String) -> CardKind? {
    cards[code]
}

/// The paper CNI (one page, no MRZ) exists only in Niger.
func hasPaperCard(_ code: String) -> Bool {
    code == "NER"
}

/// NER, ner, NE or ne → the country; anything else → nil.
func countryOf(_ input: String?) -> Country? {
    guard let input else { return nil }
    let c = input.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    if c.count == 3, let a2 = alpha2[c] { return Country(code: c, alpha2: a2) }
    if c.count == 2, let a3 = alpha3[c] { return Country(code: a3, alpha2: c) }
    return nil
}

/// The country's name in the flow's language; the code when it has none.
func countryName(_ code: String, _ lang: Lang) -> String {
    guard let c = countryOf(code) else { return code }
    guard let n = countryNames[c.alpha2] else { return c.code }
    return lang == .fr ? n.fr : n.en
}

/// Lower case, without accents or apostrophes: « Côte d’Ivoire » →
/// « cote d ivoire ».
func fold(_ s: String) -> String {
    // NFD, then the combining marks (U+0300 to U+036F) dropped, as the React
    // Native SDK does.
    var scalars = String.UnicodeScalarView()
    for u in s.decomposedStringWithCanonicalMapping.unicodeScalars where !(0x300...0x36F).contains(u.value) {
        switch u {
        case "’", "'", "`", "-", ".": scalars.append(" ")
        default: scalars.append(u)
        }
    }
    // Whitespace runs as one space, as JavaScript's \s+ reads them.
    return String(scalars)
        .split(whereSeparator: { $0.isWhitespace })
        .joined(separator: " ")
        .lowercased()
}

/// The countries matching what the person typed: a word of the name starts
/// with it (in either language, so « Allemagne » and « Germany » both find
/// DEU), or it is the code. Sorted by name in the flow's language.
func searchCountries(_ codes: [String], _ query: String, _ lang: Lang) -> [String] {
    let q = fold(query)
    let other: Lang = lang == .fr ? .en : .fr
    // Compared folded, and by UTF-16 code units as JavaScript and Dart
    // compare strings, so the order does not depend on a collation. Equal
    // names keep their order.
    func sorted(_ list: [String]) -> [String] {
        list.enumerated()
            .map { (key: Array(fold(countryName($0.element, lang)).utf16), index: $0.offset, code: $0.element) }
            .sorted { a, b in
                a.key == b.key ? a.index < b.index : a.key.lexicographicallyPrecedes(b.key)
            }
            .map(\.code)
    }
    if q.isEmpty { return sorted(codes) }
    func hit(_ name: String) -> Bool {
        let f = fold(name)
        return f.hasPrefix(q) || f.contains(" " + q)
    }
    return sorted(codes.filter { code in
        guard let c = countryOf(code) else { return false }
        return hit(countryName(code, lang))
            || hit(countryName(code, other))
            || q == c.code.lowercased()
            || q == c.alpha2.lowercased()
    })
}

/// The countries a flow offers: `option` when given (unknown codes dropped),
/// else all (also when no code given is known); a flow that asks for a card
/// keeps the countries whose card is read.
func allowedCountries(_ option: [String]?, cardOnly: Bool) -> [String] {
    var named: [String] = []
    for c in option ?? [] {
        if let country = countryOf(c), !named.contains(country.code) {
            named.append(country.code)
        }
    }
    // No usable code given: every country, rather than a flow nobody can get
    // through.
    var list = named.isEmpty ? countryCodes : named
    if cardOnly {
        list = list.filter { cardOf($0) != nil }
    }
    return list.isEmpty ? ["NER"] : list
}
