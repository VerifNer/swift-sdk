# swift-sdk

`VerifNer`: guided document and selfie capture for the VerifNer verification
API, in Swift. The iOS counterpart of `@verifner/web`,
`@verifner/react-native` and `verifner_flutter`.

## Public repository privacy gate

Treat this repository as public. Every pull request title and body, issue,
comment, review, commit message, branch name, changelog, release note,
screenshot, log, fixture, and test output must be safe for anyone on the
internet to read.

- Never publish customer or prospect names, organization names, contact names,
  email addresses, account, session (`ses_…`), verification (`vrf_…`) or key
  identifiers, client tokens or API keys (`vn_test_…`, `vn_live_…`,
  `vn_ct_…`), private support details, private tracker keys, or links to
  private repositories and internal tools.
- Never commit identity data: no photo of a real ID document or a real face,
  no MRZ, name, date of birth or document number read from one, in fixtures,
  tests, screenshots or logs. Use synthetic images or the ICAO specimen.
- Describe reports generically, for example "a physical-device report" or "an
  integrator", and keep anything that identifies the source out of the
  repository.
- Before posting or pushing, review the full text and every attached artifact.
  If any detail might identify a customer, person, account, or private system,
  stop and sanitize it first.
- Public GitHub content is permanent disclosure even when later edited. Treat
  this as a hard pre-publication gate, not a cleanup task.

## Engineering rules

- Read the relevant source and tests before editing.
- Ship the smallest change that fully solves the task.
- The secret key never reaches the app: the SDK only ever holds a session id
  and its client token. Never add an option that takes a secret key, and
  never bundle one in the example.
- The verdict in the app is for display; integrators decide from the webhook
  or `GET /v1/sessions/:id`. Keep the docs saying so.
- Stay in step with the React Native SDK (`VerifNer/react-native-sdk`), the
  reference for behaviour: the client's retries and timeouts, the quality
  thresholds, the copy (French is the master) and the flow. Its tests are
  ported here with the same names, as in the Flutter SDK
  (`VerifNer/flutter-sdk`); a change there usually belongs here too, and the
  reverse. Generated files (the copy, the country table, the face cascade)
  come from it through `tool/`: never edit them by hand.
- Never log, print or put in an error message what a document says or what
  the person is: the `description` of a key or of chip data never shows
  values. The SDK logs nothing.
- Pure logic lives in `Sources/VerifNer/API/` and `Sources/VerifNer/Core/`,
  without UIKit or SwiftUI, with tests in `Tests/VerifNerTests/`. Only what is
  marked `public` is the API; keep it small, and adding to it is a promise to
  keep it.
- The core product `VerifNer` depends on Apple frameworks only. The NFC chip
  reader is the separate product `VerifNerNFC`, the only place
  NFCPassportReader may be used, so an app that does not add it gets no NFC
  code, entitlement or dependency. Never add another dependency without a
  discussion first.
- Swift 6 language mode with strict concurrency; no `@unchecked Sendable`
  without a comment saying why it is safe.
- Run the tests of both products on an iOS simulator
  (`xcodebuild test -scheme VerifNer-Package -destination 'platform=iOS Simulator,name=iPhone 17' -xcconfig tool/strict.xcconfig`,
  any iPhone simulator will do) before opening a pull request. The
  xcconfig makes warnings errors in this package's targets only (a plain
  `SWIFT_TREAT_WARNINGS_AS_ERRORS=YES` stops in NFCPassportReader, whose
  warnings Xcode suppresses). The package is iOS only: `swift build` on a Mac
  is not a check. The simulator has no NFC: the chip reader is tested
  through a fake driver, and only a physical iPhone reads a chip.
