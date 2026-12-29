// The generated copy and the helpers the screens use around it. The React
// Native and Flutter SDKs test the copy in their outcome tests (ported in
// OutcomeTests.swift); these cover what the Swift SDK adds.
import XCTest
@testable import VerifNer

final class CopyTests: XCTestCase {
    func testTheCopyIsPickedByLanguage() {
        XCTAssertEqual(Copy.welcomeTitle.of(.fr), "Vérifiez votre identité")
        XCTAssertEqual(Copy.welcomeTitle.of(.en), "Verify your identity")
        XCTAssertEqual(Copy.continue.of(.fr), "Continuer", "a Swift keyword as a key")
        XCTAssertEqual(Lang(rawValue: "en"), .en)
    }

    func testTheOrganisationsNameFillsItsPlaceholder() {
        XCTAssertEqual(Copy.doneHelpApp.of(.en, app: "Example"), "All done. Example will let you know the result.")
        XCTAssertFalse(Copy.consentBrand.of(.fr, app: "Example").contains("{app}"))
        // Only those two lines carry a placeholder.
        let withPlaceholder = Copy.allCases.filter { $0.fr.contains("{") || $0.en.contains("{") }
        XCTAssertEqual(Set(withPlaceholder), [.consentBrand, .doneHelpApp])
    }

    func testAnOrganisationsOwnTextReplacesTheLineUnlessBlank() {
        XCTAssertEqual(Copy.start.of(.fr, override: "Allons-y"), "Allons-y")
        XCTAssertEqual(Copy.start.of(.fr, override: "  "), Copy.start.fr)
        XCTAssertEqual(Copy.start.of(.en, override: nil), Copy.start.en)
    }
}
