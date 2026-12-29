# OWASP MASVS self-assessment

How the VerifNer Swift SDK stands against the
[OWASP Mobile Application Security Verification Standard](https://mas.owasp.org/MASVS/)
(MASVS 2.1), at the **MAS-L1** testing profile, the baseline for apps that
handle sensitive data.

This is a self-assessment, written from the source code. It is not a
certification, and no third party has audited it. It covers the SDK only
(the `VerifNer` and `VerifNerNFC` libraries): not the app that embeds it, and
not the VerifNer API. An app is assessed as a whole, so each control below
says what the SDK does and what remains for the integrating app.

Assessed: the source of `0.1.0-alpha.1`, before its release.

## Summary

| Group      | The SDK                                             | Left to the integrating app                                         |
| ---------- | --------------------------------------------------- | ------------------------------------------------------------------- |
| STORAGE    | Addressed, with open items (below)                  | Its own backups and screenshots; the app switcher snapshot           |
| CRYPTO     | Addressed: the SDK does no cryptography of its own  | Nothing                                                             |
| AUTH       | Addressed                                           | Keep the secret key on its server; decide on the server              |
| NETWORK    | Addressed (HTTPS only in release builds)            | Keep App Transport Security on in release builds                    |
| PLATFORM   | Addressed                                           | Nothing                                                             |
| CODE       | Addressed                                           | Keep the SDK and its dependency up to date                          |
| RESILIENCE | Outside the L1 profile, and outside the SDK's design | Nothing for L1                                                      |
| PRIVACY    | Addressed; the manifest lists no collected data yet (open item) | Its App Store privacy details; telling the person why they are verified |

## MASVS-STORAGE

**STORAGE-1: the app securely stores sensitive data.**

The SDK stores nothing durable: no `UserDefaults`, keychain item, database
or file kept between flows.

Photos are the only files it writes, all in one folder, `verifner/` in the
app's temporary directory (`FileManager.default.temporaryDirectory`):

- the camera's shots (`Sources/VerifNer/Camera/Camera.swift`);
- the cropped and compressed uploads, and the smaller copies sent to the
  photo check (`Sources/VerifNer/Native/ImageOps.swift`);
- the copy of a photo picked from the library, when `gallery` is on
  (`Sources/VerifNer/UI/VerifNerFlow.swift`).

Never on disk: the camera's live preview frames, read in memory for the
quality hints and the face checks, and the liveness frames, encoded in memory
and sent as text.

- **Who can read them:** the app's container is private to the app.
- **Backups:** iOS does not back up the temporary directory, to iCloud or to
  a computer.
- **Deletion:** the flow deletes each file itself, as soon as it is done with
  it (`Sources/VerifNer/Core/Scratch.swift`,
  `Sources/VerifNer/Camera/Process.swift`): the camera's shot once cropped, a
  retaken photo at once, the photo check's copy once answered, the uploads
  once sent, and every file it still holds when it leaves the screen. Each
  new flow first empties the folder of whatever an earlier one left. The
  photo picked from the library stays in the library, untouched; the flow
  works on its own copy and deletes it.
- **Data Protection:** the files get the app's default Data Protection class;
  the SDK does not set a stricter one.

Other data stays in memory only and goes with the flow:

- the session id and client token;
- the MRZ key for the chip, read by the API from the photo or typed by the
  person;
- the chip's files;
- the liveness frames;
- the result shown to the person.

**STORAGE-2: the app prevents leakage of sensitive data.**

- **Logs:** the SDK writes nothing to the log: no `print`, `NSLog`, `os_log`
  or `Logger` in `Sources/`. `MrzKey` and `ChipData` print no values (their
  `description`, `debugDescription` and mirror are empty), and the errors
  name a code or a field, never a value.
- **The chip library's logs:** with `VerifNerNFC`, NFCPassportReader (2.3.x,
  checked in its source) logs through Apple's `Logger`: the steps ("Starting
  Basic Access Control", the data group being read) at info level, failures
  at error level, and values, including the MRZ key and session keys, at
  debug level only. `Logger` redacts interpolated strings as private unless
  marked public, which the library does not do, and the system does not keep
  debug messages by default.
- **Keyboard:** the fields where the person types the chip key turn
  autocorrection off.
- **Clipboard:** nothing is copied to the pasteboard.
- **Screenshots and the app switcher:** the SDK does not block screenshots or
  screen recording, and does not cover its screens when the app goes to the
  background, so the system's app switcher snapshot may show a document under
  review. That is the app's choice to make.
- **Errors:** `onError` receives a code and the sentence the person read,
  never personal data.

## MASVS-CRYPTO

**CRYPTO-1 and CRYPTO-2: strong cryptography and key management.**

The SDK implements no cryptography and holds no long-lived key.

- **Transport:** TLS comes from `URLSession` and the system's trusted
  certificates. No code overrides certificate validation.
- **Chip access:** reading the chip uses ICAO 9303 access control (PACE when
  the chip offers it, else BAC), implemented by NFCPassportReader on OpenSSL.
  The key is derived from the MRZ for one reading.
- **No decision on the phone:** the phone does not verify the chip's
  signatures. It sends the raw files to the API, which does passive
  authentication on the server ([docs/nfc.md](../nfc.md)).

## MASVS-AUTH

**AUTH-1: secure authentication and authorization.**

- **The secret key never reaches the app.** The integrator's server opens
  the session with its secret key. The SDK only ever receives a session id
  and a client token, and no parameter accepts a secret key.
- **The client token is narrow:** it is valid only for its own session's
  routes, for 15 minutes, and the session closes once a verification is
  accepted. The SDK sends it in the `Authorization` header to the API only.
- **The verdict is not decided in the app.** The result the app shows is for
  display only. The integrator decides from the webhook or from
  `GET /v1/sessions/:id` on its server, so a modified app cannot approve
  itself.

AUTH-2 (local authentication) does not apply: the SDK has no local sign-in.
AUTH-3 (step-up authentication) is outside MAS-L1.

## MASVS-NETWORK

**NETWORK-1: the app secures all network traffic.**

- **HTTPS only:** a release build sends nothing to an `apiUrl` that does not
  start with `https://`. Every call fails with `insecure_api_url` before any
  photo or token is sent (`insecureApiUrl` in
  `Sources/VerifNer/API/Client.swift`). Debug builds also accept `http://`,
  for a local API, which App Transport Security still refuses unless the app
  allows it.
- **No cache, no cookies:** the API calls go through one ephemeral
  `URLSession` with no URL cache and no cookie storage
  (`Sources/VerifNer/API/Transport.swift`), so no answer is written to disk.
  A face cascade downloaded with `faceModel: .url(…)` uses the same session.
- **Few destinations:** API calls go only to `apiUrl`. Besides, the flow
  fetches over HTTPS the country picker's flags (cdn.verifner.com unless
  `flagsUrl` says otherwise), a face cascade only if `faceModel` names a URL,
  and the logo of the console's branding when it is an `https://` link
  rather than embedded data. The flags use the same ephemeral session; that
  logo goes through SwiftUI's `AsyncImage`, which may keep it in the app's
  URL cache: a public image, sent without a token.
  There are no analytics, no crash reporting and no other endpoints.

**NETWORK-2 (certificate pinning) is outside MAS-L1.** The SDK does not pin
certificates: pinning in a library breaks every app that embeds it whenever
the API's certificate rotates.

## MASVS-PLATFORM

**PLATFORM-1: secure use of IPC mechanisms.**

- **No IPC surface:** the SDK registers no URL scheme, universal link, app
  extension or pasteboard type, and adds nothing to the app's `Info.plist` or
  entitlements.
- **Links it opens** (`Sources/VerifNer/Native/System.swift`):
  - the app's page in Settings, after the camera was refused;
  - the organisation's privacy policy, from the session's branding, only when
    it is an `https://` link: any other scheme could open another app.

**PLATFORM-2: secure use of WebViews.** The SDK uses no WebView.

**PLATFORM-3: secure use of the user interface.** Nothing sensitive is shown
beyond what the person is photographing and, at the chip step, the form where
they type the chip key (document number and dates) when it could not be read
from the photo, or the chip refused it. The result screen never shows the
reasons for a verdict.

## MASVS-CODE

**CODE-1: up-to-date platform.** iOS 15 or newer, Swift 6 language mode with
strict concurrency, built with Xcode 16 or newer.

**CODE-2 (forced updates) is outside MAS-L1.** It belongs to the app in any
case.

**CODE-3: no components with known vulnerabilities.**

- **Dependencies:** `VerifNer` depends on Apple's frameworks only.
  `VerifNerNFC` adds NFCPassportReader 2.x (2.3.1 or later), which brings a
  prebuilt OpenSSL. An app that does not add `VerifNerNFC` gets neither.
- **Checks:** Dependabot watches the Swift package dependencies and the
  GitHub Actions, and CI runs the tests of both libraries and a release
  build on every change, with warnings as errors.
- **Releases:** a version is a Git tag, which Swift Package Manager resolves;
  there is no package registry. The release workflow runs the same checks on
  the tagged commit before it creates the GitHub Release.

**CODE-4: untrusted input is validated.** Everything the API returns is
read defensively:

- unknown fields are ignored, and an unknown verdict, status or error code
  falls back to `unknown` or a generic error, never a crash;
- a branding colour that is not a `#RRGGBB` value is ignored;
- the privacy link must be `https://`, and the logo a `data:image/` URL or
  an `https://` link;
- the SVG flags are read by the package's own small reader, which draws
  basic shapes and nothing else (no scripts, no external references);
- a typed MRZ key is checked against the MRZ alphabet and date form before
  it is used;
- chip files are passed through untouched to the API and never parsed on
  the phone beyond what the reader needs.

## MASVS-RESILIENCE

Outside the MAS-L1 profile (it is the separate MAS-R profile), and outside
the SDK's design on purpose. Every decision is made on the server:

- the face match, liveness and document checks run in the API;
- the chip's signatures are verified by the API;
- the verdict is read by the integrator's server.

A tampered app can at most send other photos, which the API then judges like
any others. It cannot change a verdict.

## MASVS-PRIVACY

- **PRIVACY-1, minimal access:** the camera only. NFC only when the app adds
  `VerifNerNFC` and its own NFC entitlement. The gallery uses the system's
  photo picker (`PHPickerViewController`), which needs no photo library
  permission and hands over only the photo chosen. No microphone, location
  or contacts.
- **PRIVACY-2, no identification beyond the purpose:**
  - no advertising or vendor identifiers;
  - no device fingerprinting;
  - no analytics;
  - the uploads are drawn again from their pixels, so a picked photo's
    metadata (its location, for example) is not sent.
- **PRIVACY-3, transparency:** the welcome screen's consent line says what
  the photos are for, and links the organisation's privacy policy when it
  has one. When the organisation allows model training, the line says so. An
  organisation that turns the welcome screen off in the console takes on
  that notice in its own app.
- **PRIVACY-4, user control:** the person can stop at any step. A photo goes
  to the API only once they have taken it: the photo check on the review
  screen, then the upload. Deletion and access requests go to the
  organisation that asked for the verification, under its own policy.

## Open items

- **Privacy manifest, collected data:** the package's `PrivacyInfo.xcprivacy`
  declares no tracking and the one required-reason API it calls
  (`ProcessInfo.systemUptime`, system boot time, reason `35F9.1`, to time
  uploads and the camera). It does not yet list the data types the flow sends
  to the API (photos of a document and a face); the app declares them in its
  App Store privacy details. NFCPassportReader ships its own manifest.
- **A killed app:** photos written just before the app is killed stay in the
  temporary directory until the next flow opens or the system clears it.
- **Data Protection:** the photos get the app's default class, not
  `complete`.
- **Device testing:** not yet run on a range of iPhones, and the chip reader
  has not yet read a chip on an iPhone ([docs/nfc.md](../nfc.md)).
- **Penetration testing:** an independent penetration test belongs to the
  MAS-L2 profile and has not been done.
