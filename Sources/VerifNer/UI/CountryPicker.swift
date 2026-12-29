import Foundation
import SwiftUI

// Kept identical to the Flutter SDK (lib/src/ui/country.dart) and the React
// Native SDK (src/ui/Country.tsx).
//
// The issuing country: its round flag, and the picker the document screen
// opens (a search field, the countries nearby, then all of them by name), as
// in @verifner/web. Flags are Circle Flags (MIT) on cdn.verifner.com, one
// small SVG each, fetched only for the rows on screen and kept for the
// app's life; when they are off or cannot load, the alpha-2 code in a disc.
// The other SDKs work out which rows are on screen from the scroll offset;
// here the list is lazy, so a row exists only near the screen and fetches
// its flag when it appears.

/// Where the round flags are, one `<alpha-2>.svg` each, as for the other
/// SDKs.
let defaultFlagsUrl = "https://cdn.verifner.com/flags"

/// A flag that does not come within this is shown as its code.
let flagTimeout: TimeInterval = 10

/// The address of `alpha2`'s flag under `base`; nil when there is no base
/// or it is not https (the code is shown instead).
func flagUrl(_ base: String?, _ alpha2: String) -> URL? {
    guard let base, isHttps(base) else { return nil }
    var root = base.trimmingCharacters(in: .whitespacesAndNewlines)
    if root.hasSuffix("/") { root.removeLast() }
    return URL(string: "\(root)/\(alpha2.lowercased()).svg")
}

/// Where a flag stands.
enum FlagState: Sendable, Equatable {
    /// Not fetched yet, or on its way: an empty disc.
    case loading
    /// Fetched and read.
    case ready(SvgDrawing)
    /// No flag to show: the code in a disc.
    case none
}

/// What a flag's answer gives: a drawing only for a 200 that holds an SVG
/// this reader can draw.
func flagDrawing(status: Int, body: Data) -> SvgDrawing? {
    guard status == 200, let text = String(data: body, encoding: .utf8), text.contains("<svg") else { return nil }
    return try? parseSvg(text)
}

/// Fetches an address: its status and body. URLSession in the app, a fake
/// in the tests.
typealias FlagFetch = @Sendable (URL) async throws -> (status: Int, body: Data)

/// The flags fetched so far, kept for the app's life, and those on their
/// way: each address is fetched once, whatever asks for it.
@MainActor
final class FlagStore {
    /// The app's flags.
    static let shared = FlagStore()

    private let fetch: FlagFetch
    private var done: [URL: SvgDrawing?] = [:]
    private var loads: [URL: Task<SvgDrawing?, Never>] = [:]

    /// Fetches with `fetch`, by default the SDK's own ephemeral URLSession
    /// within `flagTimeout`, so nothing lands in the app's disk cache.
    init(fetch: FlagFetch? = nil) {
        self.fetch = fetch ?? { url in
            var request = URLRequest(url: url)
            request.timeoutInterval = flagTimeout
            let (body, response) = try await URLSessionTransport.session.data(for: request)
            return ((response as? HTTPURLResponse)?.statusCode ?? 0, body)
        }
    }

    /// Where the flag at `url` stands, without fetching it.
    func state(_ url: URL?) -> FlagState {
        guard let url else { return .none }
        guard let hit = done[url] else { return .loading }
        return hit.map(FlagState.ready) ?? .none
    }

    /// The flag at `url`, fetched once; nil when it cannot be had.
    func load(_ url: URL) async -> FlagState {
        if done[url] != nil { return state(url) }
        let task: Task<SvgDrawing?, Never>
        if let running = loads[url] {
            task = running
        } else {
            let fetch = self.fetch
            // Fetched and read off the main thread; not cancelled with the
            // row that asked, since another row may want it.
            task = Task.detached {
                guard let (status, body) = try? await fetch(url) else { return nil }
                return flagDrawing(status: status, body: body)
            }
            loads[url] = task
        }
        let drawing = await task.value
        done[url] = .some(drawing)
        loads[url] = nil
        return state(url)
    }
}

/// A country's round flag, or its code in a disc.
struct Flag: View {
    /// Alpha-3.
    let code: String
    /// Base URL of the flags, or nil for the code instead.
    let base: String?
    /// Diameter.
    var size: CGFloat = 24
    /// Where the flags are kept.
    var store: FlagStore = .shared

    @Environment(\.flow) private var flow
    @State private var fetched: FlagState?

    private var url: URL? {
        countryOf(code).flatMap { flagUrl(base, $0.alpha2) }
    }

    var body: some View {
        let p = flow.palette
        let shown = fetched ?? store.state(url)
        Group {
            switch shown {
            case let .ready(drawing):
                Canvas { context, box in
                    context.withCGContext { cg in
                        paint(drawing, in: cg, size: box, color: p.text, vars: flow.vars)
                    }
                }
                .frame(width: size, height: size)
                .accessibilityHidden(true)
            case .loading:
                // An empty disc of the same size, so the row does not jump.
                disc(p)
            case .none:
                disc(p).overlay(
                    Txt(countryOf(code)?.alpha2 ?? code, size: size * 0.38, weight: .medium, color: p.mid, letterSpacing: 0.3, maxLines: 1)
                        .accessibilityHidden(true)
                )
            }
        }
        // Runs when the row appears: a lazy list makes only the rows near
        // the screen.
        .task(id: url) {
            fetched = nil
            guard let url, case .loading = store.state(url) else { return }
            let state = await store.load(url)
            if !Task.isCancelled { fetched = state }
        }
    }

    private func disc(_ p: Palette) -> some View {
        Circle()
            .fill(p.surface.color)
            .overlay(Circle().strokeBorder(p.soft.color, lineWidth: 0.5))
            .frame(width: size, height: size)
    }
}

/// A line of the picker: a group's heading or a country.
enum PickerEntry: Sendable, Equatable {
    /// « Pays proches », « Tous les pays ».
    case label(Copy)
    /// Alpha-3.
    case country(String)
}

/// The picker's lines for what was typed: with nothing typed, the countries
/// nearby first under their heading (only when the list is long enough for
/// it to help), then every country by name; else the countries found.
func pickerEntries(_ countries: [String], query: String, lang: Lang) -> [PickerEntry] {
    var entries: [PickerEntry] = []
    if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        let near = nearby.filter(countries.contains)
        if !near.isEmpty && countries.count > near.count + 4 {
            entries.append(.label(.countryNearby))
            entries += near.map(PickerEntry.country)
            entries.append(.label(.countryAll))
        }
    }
    entries += searchCountries(countries, query, lang).map(PickerEntry.country)
    return entries
}

/// Some country was found: else the picker says none was.
func pickerFound(_ entries: [PickerEntry]) -> Bool {
    entries.contains { if case .country = $0 { true } else { false } }
}

/// The picker: the countries offered, found by name in either language or
/// by code.
///
/// The flow passes the progress (`share`), the back button (`onBack`), the
/// alpha-3 codes offered (`countries`, `allowedCountries`), the country
/// chosen so far (`current`) and the flags' base URL (`flags`, nil for the
/// codes); `onPick` gets the alpha-3 code tapped. The search is the
/// picker's own.
struct CountryPicker: View {
    /// Progress, 0 to 100.
    let share: Int
    /// The back button.
    var onBack: (() -> Void)?
    /// Alpha-3 codes offered.
    let countries: [String]
    /// The country chosen so far.
    let current: String
    /// Base URL of the flags, or nil.
    let flags: String?
    /// A country was tapped.
    let onPick: (String) -> Void
    /// Where the flags are kept.
    var store: FlagStore = .shared

    @Environment(\.flow) private var flow
    @State private var query = ""

    private static let row: CGFloat = 52
    private static let label: CGFloat = 40

    var body: some View {
        let p = flow.palette
        let entries = pickerEntries(countries, query: query, lang: flow.lang)
        // Keyed by place and code, as the other SDKs: a nearby country is
        // listed twice.
        let keyed = entries.enumerated().map { i, e -> (id: String, entry: PickerEntry) in
            switch e {
            case let .label(c): ("l\(i)-\(c.rawValue)", e)
            case let .country(code): ("\(i)-\(code)", e)
            }
        }
        Screen(share: Double(share), onBack: onBack, title: flow.t(.countryTitle), help: flow.t(.countryHelp)) {
            Field(text: $query, placeholder: flow.t(.countrySearch), search: true)
                .padding(.top, 20)
                .padding(.bottom, 4)
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(keyed, id: \.id) { item in
                    switch item.entry {
                    case let .label(c):
                        Txt(flow.t(c).uppercased(), size: 13, weight: .medium, color: p.soft, letterSpacing: 0.9)
                            .padding(.bottom, 6)
                            .frame(maxWidth: .infinity, minHeight: Self.label, maxHeight: Self.label, alignment: .bottomLeading)
                    case let .country(code):
                        countryRow(code, p)
                    }
                }
                if !pickerFound(entries) {
                    Txt(flow.t(.countryNone), size: 15, color: p.mid, height: 21)
                        .padding(.top, 16)
                }
            }
        }
    }

    private func countryRow(_ code: String, _ p: Palette) -> some View {
        let on = code == current
        let name = countryName(code, flow.lang)
        return Tap(onTap: { onPick(code) }, label: name, pressedColor: p.surface, cornerRadius: 10, selected: on) {
            HStack(spacing: 14) {
                Flag(code: code, base: flags, store: store)
                Txt(name, size: 16.5, weight: on ? .medium : .regular, maxLines: 1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if on {
                    Ico(VnIcons.check, width: 20, color: p.acc)
                }
            }
            .padding(.horizontal, 6)
            .frame(height: Self.row)
        }
    }
}
