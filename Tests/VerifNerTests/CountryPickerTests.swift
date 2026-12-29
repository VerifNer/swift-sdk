// The picker's lines and the round flags (UI/CountryPicker.swift), after the
// Flutter SDK's lib/src/ui/country.dart and the React Native SDK's
// src/ui/Country.tsx. The search itself is CountriesTests (countries_test).
// No flag is fetched from the network here: a fake stands in for it.
import SwiftUI
import XCTest
@testable import VerifNer

/// Niger's round flag from Circle Flags (MIT), as the CDN serves it.
private let nigerFlag = ##"<svg xmlns="http://www.w3.org/2000/svg" width="512" height="512" viewBox="0 0 512 512"><mask id="a"><circle cx="256" cy="256" r="256" fill="#fff"/></mask><g mask="url(#a)"><path fill="#eee" d="m0 144.7 255.3-36.5L512 144.7v222.6L250.5 407 0 367.3z"/><path fill="#ff9811" d="M0 0h512v144.7H0z"/><path fill="#6da544" d="M0 367.3h512V512H0z"/><circle cx="256" cy="256.1" r="89" fill="#ff9811"/></g></svg>"##

/// The addresses asked for, in order. A lock rather than an actor: the
/// picker's test reads it from the main thread while the run loop turns,
/// where no await can wait. Safe because every access holds the lock.
private final class Asked: @unchecked Sendable {
    private let lock = NSLock()
    private var list: [URL] = []

    func add(_ url: URL) {
        lock.lock()
        list.append(url)
        lock.unlock()
    }

    var urls: [URL] {
        lock.lock()
        defer { lock.unlock() }
        return list
    }
}

/// A CDN that answers Niger's flag, a 404 for the others, and drops the
/// connection for `xx`.
private func fakeCdn(_ asked: Asked, delay: UInt64 = 0) -> FlagFetch {
    { url in
        asked.add(url)
        if delay > 0 { try? await Task.sleep(nanoseconds: delay) }
        switch url.lastPathComponent {
        case "ne.svg": return (200, Data(nigerFlag.utf8))
        case "xx.svg": throw URLError(.networkConnectionLost)
        default: return (404, Data("<html>not found</html>".utf8))
        }
    }
}

final class CountryPickerTests: XCTestCase {
    func testWithNothingTypedTheCountriesNearbyComeFirst() {
        let entries = pickerEntries(countryCodes, query: "", lang: .fr)
        XCTAssertEqual(entries.first, .label(.countryNearby))
        let all = entries.firstIndex(of: .label(.countryAll))
        XCTAssertEqual(all, nearby.count + 1)
        XCTAssertEqual(Array(entries[1..<(nearby.count + 1)]), nearby.map(PickerEntry.country))
        // Then every country by name, the nearby ones again among them.
        XCTAssertEqual(entries.count, countryCodes.count + nearby.count + 2)
        XCTAssertEqual(entries[nearby.count + 2], .country(searchCountries(countryCodes, "", .fr)[0]))
        XCTAssertTrue(pickerFound(entries))
    }

    func testAShortListOrASearchHasNoGroups() {
        // The nearby group helps only when the list is long.
        let few = ["SEN", "NER", "BEN", "FRA", "DEU", "GHA"]
        XCTAssertEqual(pickerEntries(few, query: "", lang: .fr), searchCountries(few, "", .fr).map(PickerEntry.country))
        let more = few + ["ITA", "ESP", "PRT"]
        XCTAssertEqual(pickerEntries(more, query: "", lang: .fr).first, .label(.countryNearby))
        // A list without a nearby country.
        XCTAssertEqual(
            pickerEntries(["FRA", "DEU", "ITA", "ESP", "PRT", "BEL", "NLD"], query: " ", lang: .fr).first,
            .country("DEU")
        )
        XCTAssertEqual(pickerEntries(countryCodes, query: "allem", lang: .fr), [.country("DEU")])
        XCTAssertEqual(pickerEntries(countryCodes, query: "germ", lang: .en), [.country("DEU")])
    }

    func testNothingFoundSaysSo() {
        let entries = pickerEntries(countryCodes, query: "zzz", lang: .fr)
        XCTAssertEqual(entries, [])
        XCTAssertFalse(pickerFound(entries))
        XCTAssertFalse(pickerFound([.label(.countryNearby)]))
    }

    func testAFlagsAddressIsHttpsUnderTheBase() {
        XCTAssertEqual(flagUrl(defaultFlagsUrl, "NE")?.absoluteString, "https://cdn.verifner.com/flags/ne.svg")
        XCTAssertEqual(flagUrl(defaultFlagsUrl + "/", "SN")?.absoluteString, "https://cdn.verifner.com/flags/sn.svg")
        XCTAssertNil(flagUrl(nil, "NE"), "flags off: the code instead")
        XCTAssertNil(flagUrl("http://cdn.example.com/flags", "NE"))
        XCTAssertNil(flagUrl("", "NE"))
    }

    func testOnlyASvgAnswerIsAFlag() throws {
        XCTAssertNotNil(flagDrawing(status: 200, body: Data(nigerFlag.utf8)))
        XCTAssertNil(flagDrawing(status: 404, body: Data(nigerFlag.utf8)))
        XCTAssertNil(flagDrawing(status: 200, body: Data("<html></html>".utf8)))
        XCTAssertNil(flagDrawing(status: 200, body: Data("<svg><path d=\"M 1 Q\"/></svg>".utf8)), "unreadable")
        XCTAssertNil(flagDrawing(status: 200, body: Data([0xFF, 0xFE, 0x00])))
    }

    @MainActor
    func testEachFlagIsFetchedOnceAndKept() async throws {
        let asked = Asked()
        let store = FlagStore(fetch: fakeCdn(asked, delay: 20_000_000))
        let ne = try XCTUnwrap(flagUrl(defaultFlagsUrl, "NE"))
        XCTAssertEqual(store.state(ne), .loading)
        XCTAssertEqual(store.state(nil), .none)
        // Two rows ask at once: one fetch.
        async let first = store.load(ne)
        async let second = store.load(ne)
        let (a, b) = await (first, second)
        guard case .ready = a else { return XCTFail("\(a)") }
        XCTAssertEqual(a, b)
        XCTAssertEqual(store.state(ne), a)
        _ = await store.load(ne)
        let count = asked.urls.count
        XCTAssertEqual(count, 1)
    }

    @MainActor
    func testAFlagThatCannotBeHadShowsTheCodeAndIsNotAskedAgain() async throws {
        let asked = Asked()
        let store = FlagStore(fetch: fakeCdn(asked))
        let sn = try XCTUnwrap(flagUrl(defaultFlagsUrl, "SN"))
        let xx = try XCTUnwrap(URL(string: defaultFlagsUrl + "/xx.svg"))
        let snState = await store.load(sn)
        let xxState = await store.load(xx)
        XCTAssertEqual(snState, .none)
        XCTAssertEqual(xxState, .none)
        _ = await store.load(sn)
        let count = asked.urls.count
        XCTAssertEqual(count, 2)
    }

    @MainActor
    func testOnlyTheRowsOnScreenFetchTheirFlags() throws {
        let asked = Asked()
        let store = FlagStore(fetch: fakeCdn(asked))
        let picker = CountryPicker(
            share: 20, countries: countryCodes, current: "NER", flags: defaultFlagsUrl, onPick: { _ in }, store: store
        )
        // Once Niger's flag is asked for, a moment for the other rows'.
        _ = renderView(
            picker.environment(\.flow, FlowScope(palette: palette(.light, systemDark: false), lang: .fr)),
            CGSize(width: 390, height: 844),
            wait: 0.5,
            until: { asked.urls.contains(URL(string: "https://cdn.verifner.com/flags/ne.svg")!) }
        )
        let urls = asked.urls
        XCTAssertTrue(urls.contains(URL(string: "https://cdn.verifner.com/flags/ne.svg")!), "\(urls)")
        // A screenful of rows, not the ~250 countries.
        XCTAssertGreaterThan(urls.count, 3)
        XCTAssertLessThan(urls.count, 60, "\(urls.count) flags fetched")
        XCTAssertEqual(Set(urls).count, urls.count, "each once")
    }
}
