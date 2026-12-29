# Contributing

Thank you for helping. Please read the [code of conduct](./CODE_OF_CONDUCT.md)
first; it applies to every interaction with the project.

## Protect private information

Treat this repository as public. Do not include customer, prospect,
organization, or contact names; email addresses; account, session,
verification or key identifiers; client tokens or API keys; private support
details; private tracker keys; or links to private repositories and internal
tools in issues, pull requests, comments, commits, screenshots, logs, fixtures,
or release notes. Never attach a photo of a real identity document or a real
face, or data read from one: use a synthetic image or the ICAO specimen.
Describe a report anonymously; if a maintainer needs more, they will ask for
it by e-mail.

Security issues follow [SECURITY.md](./SECURITY.md), never a public issue.

## Development workflow

This is a Swift package with two products:

- `VerifNer` in `Sources/VerifNer/`: `API/` holds the client-token calls,
  `Core/` the pure logic (retries, the liveness challenge, quality checks,
  guides, the order of the screens, colours, countries, the face finder),
  and the rest the camera, the photo crop and the screens. It depends on
  Apple's frameworks only.
- `VerifNerNFC` in `Sources/VerifNerNFC/`: the chip reader, on
  NFCPassportReader. Apps that do not add this product get no NFC code.
- Tests in `Tests/VerifNerTests/` and `Tests/VerifNerNFCTests/`, one file
  per module, under the same names as the React Native SDK's.

You need Xcode 16 or newer. Then:

```sh
xcodebuild test -scheme VerifNer-Package \
  -destination 'platform=iOS Simulator,name=iPhone 17' \
  -xcconfig tool/strict.xcconfig
```

`VerifNer-Package` builds and tests both products. `tool/strict.xcconfig`
makes warnings errors in this package's own targets, as CI does, and leaves
NFCPassportReader's alone (Xcode suppresses a dependency's warnings, and
`SWIFT_TREAT_WARNINGS_AS_ERRORS=YES` on the command line conflicts with that).
Use any iPhone simulator you have (`xcrun simctl list devices available`).
The package is iOS only: `swift build` on a Mac builds for macOS and is not a
check. Changes that touch the camera or image processing
must be tried on a physical iPhone: the simulator has no camera. Neither has
it NFC: changes to the chip reader must be tried on an iPhone with a real
passport or ID card with a chip (see [docs/nfc.md](./docs/nfc.md)), and
nothing read from it goes into the repository.

### Staying in step with the React Native SDK

The React Native SDK is the reference for behaviour: the client's retries and
timeouts, the quality thresholds, the copy (French is the master) and the
order of the screens. Its tests are ported here under the same names, so a
behaviour one SDK has is one the other has. When you change one of them, say
in the pull request whether the React Native and Flutter SDKs need the same
change.

The copy (`Sources/VerifNer/L10n/Copy.swift`), the country table
(`Sources/VerifNer/Core/CountryData.swift`) and pico's face cascade
(`Sources/VerifNer/Resources/facefinder`, with its licence) are generated from
the React Native SDK's sources; never edit them by hand. After a change there, with
both repositories side by side, run (Node 22.6 or later):

```sh
node tool/sync_from_react_native.mjs ../react-native-sdk
```

and commit what it wrote. Running it again must change nothing.

### Commit messages

A short first line saying what changes, in plain words, then the why when it
is not obvious.

### Sending a pull request

- Keep it small and focused on one change.
- Make sure the build and the tests pass.
- Update the README and the `## [Unreleased]` section of `CHANGELOG.md` when
  the change is visible to integrators.
- Follow the pull request template.
- For a change to the public API or a new dependency, open an issue first.

## Releasing

Maintainers only. A version is a Git tag: Swift Package Manager resolves
versions from the repository's tags, and there is no registry to publish to.

1. In a pull request, set `VerifNerSDK.version` in
   `Sources/VerifNer/Version.swift`, and turn `## [Unreleased]` in
   `CHANGELOG.md` into `## [x.y.z] - YYYY-MM-DD`, with a new empty
   `## [Unreleased]` above it. Update the version in the install lines of
   `docs/integration.md` and `docs/integration.fr.md` if it changed. Before
   a release, run the tests and the example app's flow on a physical iPhone,
   including the chip step on a passport or ID card with a chip; nothing read
   from it goes into the repository.
2. Once it is merged, tag the merge commit and push the tag:
   `git tag vX.Y.Z <merge commit> && git push origin vX.Y.Z`. Never move or
   delete a pushed tag: Swift Package Manager remembers what a version
   resolved to, and refuses a tag that changed.
3. `.github/workflows/release.yml` runs the tests and the release build again
   on the tagged commit, checks that the tag matches `VerifNerSDK.version`
   and that `CHANGELOG.md` has a dated section for it, and creates the GitHub
   Release from that section (a prerelease for `-alpha.N` and the like).

For the first release, also replace the README's « In development » note and
its install line, which point at the `main` branch.
