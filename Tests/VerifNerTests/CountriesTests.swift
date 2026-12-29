// Kept in step with the React Native SDK's src/__tests__/countries.test.ts.
import XCTest
@testable import VerifNer

final class CountriesTests: XCTestCase {
    func testCodesAlpha3AndAlpha2BothNameTheCountryUnknownOnesNothing() {
        XCTAssertEqual(countryOf("ner"), Country(code: "NER", alpha2: "NE"))
        XCTAssertEqual(countryOf("SN"), Country(code: "SEN", alpha2: "SN"))
        XCTAssertEqual(countryOf("XK"), Country(code: "RKS", alpha2: "XK"))
        XCTAssertNil(countryOf("UTO"))
        XCTAssertNil(countryOf(""))
        XCTAssertNil(countryOf(nil))
    }

    func testTheListEveryCodeOnceAlpha3AndTheCountriesNearbyAreInIt() {
        XCTAssertEqual(Set(countryCodes).count, countryCodes.count)
        XCTAssertGreaterThanOrEqual(countryCodes.count, 195)
        for c in countryCodes {
            XCTAssertNotNil(c.range(of: "^[A-Z]{3}$", options: .regularExpression), c)
        }
        for c in nearby {
            XCTAssertTrue(countryCodes.contains(c), c)
        }
    }

    func testCardsOnlyWhereTheExtractionPromptDescribesOneThePaperCardIsNigers() {
        XCTAssertEqual(cardOf("NER"), .ner)
        XCTAssertEqual(cardOf("MLI"), .aes)
        XCTAssertEqual(cardOf("BFA"), .aes)
        XCTAssertEqual(cardOf("SEN"), .ecowas)
        XCTAssertEqual(cardOf("CIV"), .ecowas)
        XCTAssertEqual(cardOf("GHA"), .ghana)
        XCTAssertNil(cardOf("NGA"))
        XCTAssertNil(cardOf("FRA"))
        XCTAssertTrue(hasPaperCard("NER"))
        XCTAssertFalse(hasPaperCard("MLI"))
    }

    func testNamesComeFromTheGeneratedTableInTheFlowsLanguage() {
        XCTAssertEqual(countryName("NER", .fr), "Niger")
        XCTAssertEqual(countryName("DEU", .fr), "Allemagne")
        XCTAssertEqual(countryName("DEU", .en), "Germany")
        XCTAssertEqual(countryName("UTO", .fr), "UTO")
    }

    func testFoldDropsAccentsAndApostrophes() {
        XCTAssertEqual(fold("Côte d’Ivoire"), "cote d ivoire")
        XCTAssertEqual(fold("  Émirats  arabes unis "), "emirats arabes unis")
        XCTAssertEqual(fold("Ça été"), "ca ete")
    }

    func testSearchAWordStartInEitherLanguageOrTheCodeSortedByName() {
        XCTAssertEqual(searchCountries(countryCodes, "allem", .fr), ["DEU"])
        XCTAssertEqual(searchCountries(countryCodes, "germ", .fr), ["DEU"])
        XCTAssertTrue(searchCountries(countryCodes, "ivoire", .fr).contains("CIV"))
        XCTAssertTrue(searchCountries(countryCodes, "côte", .fr).contains("CIV"))
        XCTAssertEqual(searchCountries(countryCodes, "sen", .fr), ["SEN"])
        XCTAssertTrue(searchCountries(countryCodes, "ne", .fr).contains("NER"))
        XCTAssertEqual(searchCountries(countryCodes, "zzz", .fr), [])
        XCTAssertEqual(searchCountries(["SEN", "NER", "BEN"], "", .fr), ["BEN", "NER", "SEN"])
    }

    func testAllowedCountriesTheOptionCleanedACardFlowKeepsTheCountriesWhoseCardIsRead() {
        XCTAssertEqual(allowedCountries(nil, cardOnly: false).count, countryCodes.count)
        XCTAssertEqual(allowedCountries(["sn", "NER", "SEN", "UTO"], cardOnly: false), ["SEN", "NER"])
        XCTAssertEqual(allowedCountries(nil, cardOnly: true).sorted(), ["BFA", "CIV", "GHA", "MLI", "NER", "SEN"])
        XCTAssertEqual(allowedCountries(["FRA", "SEN"], cardOnly: true), ["SEN"])
        XCTAssertEqual(allowedCountries(["FRA"], cardOnly: true), ["NER"])
        XCTAssertEqual(allowedCountries(["UTO"], cardOnly: false), countryCodes)
    }

    func testTheGeneratedTableNamesEveryCountryInBothLanguages() {
        for c in countryCodes {
            XCTAssertNotEqual(countryName(c, .fr), c)
            XCTAssertNotEqual(countryName(c, .en), c)
        }
    }
}
