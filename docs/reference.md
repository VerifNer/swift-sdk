# Reference

[← README](../README.md) · **English** · [Français](reference.fr.md)

Every public type of the two libraries, `VerifNer` and `VerifNerNFC`. How to
put them together: the [integration guide](integration.md).

- [The flow](#the-flow): [`VerifNerFlow`](#verifnerflow),
  [`VerifNerViewController`](#verifnerviewcontroller),
  [`VerifNerFlowOptions`](#verifnerflowoptions),
  [`VerifNerFlowError`](#verifnerflowerror), [`FlowStep`](#flowstep),
  [`VerificationResult`](#verificationresult), [`Verdict`](#verdict)
- [Errors shown in the app](#errors-shown-in-the-app)
- [Look and language](#look-and-language): [`Appearance`](#appearance),
  [`AppearanceColors`](#appearancecolors), [`RGBA`](#rgba),
  [`ThemeChoice`](#themechoice), [`Lang`](#lang), [`Branding`](#branding)
- [Documents and selfie](#documents-and-selfie):
  [`DocumentType`](#documenttype), [`Side`](#side),
  [`FaceModel`](#facemodel), [`Direction`](#direction),
  [`LivenessBurst`](#livenessburst)
- [Headless use](#headless-use): [`VerifNerClient`](#verifnerclient),
  [`ClientSession`](#clientsession), [`SessionMode`](#sessionmode),
  [`SessionStatus`](#sessionstatus), [`UploadFiles`](#uploadfiles),
  [`UploadOptions`](#uploadoptions), [`VerifyOutcome`](#verifyoutcome),
  [`APIError`](#apierror), [`VerifNerError`](#verifnererror),
  [`RetryReason`](#retryreason), [`PrecheckAnswer`](#precheckanswer),
  [`ImageFile`](#imagefile)
- [NFC chip](#nfc-chip): [`NfcPolicy`](#nfcpolicy), [`NfcState`](#nfcstate),
  [`ChipReading`](#chipreading), [`NFCChipReader`](#nfcchipreader),
  [`ChipReadProgress`](#chipreadprogress), [`ChipReadStep`](#chipreadstep),
  [`ChipReadError`](#chipreaderror), [`ChipData`](#chipdata),
  [`AccessProtocol`](#accessprotocol), [`MrzKey`](#mrzkey),
  [`MrzKeyError`](#mrzkeyerror)
- [`VerifNerSDK`](#verifnersdk)

## The flow

### `VerifNerFlow`

A SwiftUI `View`: the guided capture, to show full screen.

```swift
public init(
    sessionId: String,
    clientToken: String,
    apiUrl: URL = URL(string: "https://api.verifner.com")!,
    options: VerifNerFlowOptions = VerifNerFlowOptions(),
    onComplete: (@MainActor (VerificationResult?) -> Void)? = nil,
    onError: (@MainActor (VerifNerFlowError) -> Void)? = nil,
    onStep: (@MainActor (FlowStep) -> Void)? = nil,
    onExit: (@MainActor () -> Void)? = nil
)
```

| Parameter | Description |
|---|---|
| `sessionId` | The session `id` (`ses_…`) your server got from `POST /v1/sessions` |
| `clientToken` | The session's `client_token` (`vn_ct_…`), never your secret key |
| `apiUrl` | The API's origin. A release build accepts `https://` only: anything else fails with `insecure_api_url` before anything is sent. `http://` works in debug builds, for a local API |
| `options` | Everything else: [`VerifNerFlowOptions`](#verifnerflowoptions) |
| `onComplete` | The photos were received, as the last screen shows; once per flow. `nil` result: the photos went through but the answer was lost on the network. For display only |
| `onError` | An error screen was shown: [`VerifNerFlowError`](#verifnerflowerror) |
| `onStep` | Each change of [`FlowStep`](#flowstep), starting with the first |
| `onExit` | The person leaves. Given, it adds a close button on the first screen (where later screens have back) and « Fermer » on the last screen and on error screens, and a swipe from the left edge on the first screen calls it |

The flow reads the session once: for another session, show a new flow (a new
`fullScreenCover` item, or `.id(sessionId)`). Taking it off the screen ends
it: an upload in progress stops and its photos are deleted. With SwiftUI, a
new `options.lang` switches the language of a flow already showing. The
callbacks' semantics are in the
[integration guide](integration.md#callbacks).

### `VerifNerViewController`

`VerifNerFlow` in a `UIViewController`, for UIKit apps. Same `init`
parameters. It sets `modalPresentationStyle = .fullScreen` and
`isModalInPresentation = true`: present it, and dismiss it from `onExit` (and
from `onComplete` if you do not want the person to see the last screen). Not
available from a storyboard (`init(coder:)` is unavailable).

### `VerifNerFlowOptions`

A struct; every field is a `var` with a default, all set through
`init(lang:documentType:selfie:theme:appearance:showVerdict:autoCapture:precheck:liveness:faceModel:country:countries:flagsUrl:nfc:chipReader:gallery:)`.

| Field | Type | Default | Description |
|---|---|---|---|
| `lang` | [`Lang`](#lang) | `.fr` | The language shown first. The person can switch on the welcome screen |
| `documentType` | [`DocumentType`](#documenttype)`?` | `nil` | `.passport` skips the document page; `.cni` offers identity cards only, in the countries where VerifNer reads one; `nil`, the person chooses. `.cniOld` only preselects the paper card where it exists |
| `selfie` | `Bool` | `true` | Ask for a selfie, compared with the document's portrait |
| `theme` | [`ThemeChoice`](#themechoice) | `.auto` | `.auto` follows the phone. A theme set in the console's branding wins |
| `appearance` | [`Appearance`](#appearance)`?` | `nil` | Your colours and fonts, on every plan |
| `showVerdict` | `Bool` | `false` | Show the verdict at the end, without its reasons. Default: « Vérification envoyée » |
| `autoCapture` | `Bool` | `false` | Document photos take themselves once sharp and steady. Default: a shutter that lights up when the view is right, and works anyway after 8 s |
| `precheck` | `Bool` | `true` | Check each document photo with VerifNer's vision model and say what to fix before confirming. Advice only. It gets a copy of at most 1024 px at JPEG quality 0.6; after one check unanswered for 7 s the next ones are skipped |
| `liveness` | `Bool` | `true` | After the selfie, the head-turn challenge (left and right, random order, 2.2 s each), with up to 12 frames of 320 px sent with the selfie. Needs `selfie` |
| `faceModel` | [`FaceModel`](#facemodel) | `.builtin` | The selfie's face detector |
| `country` | `String?` | `nil` | The issuing country picked at first, alpha-3 (`"SEN"`) or alpha-2. Default Niger when offered, else the first of `countries` |
| `countries` | `[String]?` | `nil` | The countries offered, alpha-3 or alpha-2; unknown codes are dropped. `nil`: every country. A passport is offered for each, an identity card only where VerifNer reads one. One country: no picker |
| `flagsUrl` | `URL?` | `https://cdn.verifner.com/flags` | Base URL of the round flags (`<url>/sn.svg`), or `nil` for the country code in a disc |
| `nfc` | [`NfcPolicy`](#nfcpolicy) | `.off` | Read the document's chip after its photos |
| `chipReader` | `(any `[`ChipReading`](#chipreading)`)?` | `nil` | The chip reader, `NFCChipReader()`. Without one the phone counts as having no reader: an optional chip step is skipped, a required one says the verification cannot go on |
| `gallery` | `Bool` | `false` | Offer a photo from the library for the document (never the selfie), through `PHPickerViewController`: no permission asked. The flow works on a copy and deletes it |

### `VerifNerFlowError`

`struct VerifNerFlowError: Error, Sendable, Equatable`, passed to `onError`.

| Member | Description |
|---|---|
| `code: String` | Why: see [errors shown in the app](#errors-shown-in-the-app) |
| `message: String` | What the person read, in the flow's language |
| `init(code:message:)` | For your tests |

Its `description` shows the code only.

### `FlowStep`

`enum FlowStep: String`, reported by `onStep`; the raw values are the same as
in the other VerifNer SDKs.

| Case | The person is on |
|---|---|
| `intro` | The welcome screen |
| `document` | The choice of document, or the country picker |
| `prepare` | The tips before the document photos, « turn the card over », or the tips before the selfie |
| `front` | The camera, front of the document (a passport's data page) |
| `back` | The camera, back of a card |
| `chip` | The chip step |
| `selfie` | The selfie camera, head-turn challenge included |
| `review` | Checking a photo (or preparing one picked from the library) |
| `uploading` | Sending |
| `result` | The last screen |
| `error` | An error screen |

### `VerificationResult`

What `onComplete` and `VerifyOutcome.sent` carry. For display only: your
server decides from the webhook or `GET /v1/sessions/:id`.

| Member | Type | Description |
|---|---|---|
| `id` | `String` | The verification's id (`vrf_…`), to look it up from your server |
| `verdict` | [`Verdict`](#verdict) | For display only |
| `score` | `Double` | The weighted score of the checks, 0 to 1 |
| `documentType` | `String` | `passport`, `cni` or `unknown` |
| `latency` | `TimeInterval` | How long the API took, in seconds |
| `createdAt` | `Date?` | When the verification was recorded |

### `Verdict`

`enum Verdict: String`: `verified` (every check passed), `review` (a person
at your organisation should look), `rejected` (the document or the face did
not hold), `unknown` (a verdict this version of the SDK does not know).

## Errors shown in the app

The `code` of [`VerifNerFlowError`](#verifnerflowerror), with what the person
sees (French by default, English with `lang: .en`). Every error screen also
has « Fermer » when `onExit` is given.

| `code` | Cause | What the person sees |
|---|---|---|
| `unreadable`, `not_an_image`, `extraction_failed` | The API could not read the photos (422) | « Document illisible » (Document unreadable). « Réessayer » goes back to the document tips for new photos. The session stays usable |
| `session_expired`, `session_completed`, `session_invalid`, any other `session_…` | The session is past its 15 minutes, already used, or not found with this token | « Session expirée » (Session expired), no retry: open a new session |
| `unauthorized` | The client token does not match the session | « Session expirée », no retry |
| `insecure_api_url` | A release build was given an `apiUrl` that is not `https://`; nothing was sent | « Session expirée », no retry. Use the `https://` address |
| `service_busy` | VerifNer is busy (503); the SDK already waited about 30 s | « Service momentanément indisponible » (Service temporarily unavailable). « Réessayer » sends the same photos |
| `insufficient_balance`, `business_verification_required` | Live mode: the prepaid wallet is empty (402), or the organisation's own verification is not finished | « Service momentanément indisponible ». « Réessayer » sends the same photos |
| `network` | No connection after three tries | « Pas de connexion » (No connection). « Réessayer » sends the same photos, or checks the session again when that is what failed |
| `camera_denied` | The camera permission was refused | « Caméra inaccessible » (Camera unavailable), « Réessayer » and « Ouvrir les réglages » |
| `camera_unavailable` | No camera (the simulator), or it would not start | « Caméra inaccessible », « Réessayer » |
| `capture_failed` | The photo could not be taken | « Une erreur est survenue » (Something went wrong). « Réessayer » opens the camera again |
| `file_unreadable` | A photo picked from the library could not be read, or a photo file was missing at upload | « Fichier non reconnu » (File not recognised). « Réessayer » goes back to the screen |
| `http_<status>`, any other code | Any other API error | « Une erreur est survenue ». « Réessayer » sends the same photos |

When the session check that opens the flow fails with an API error that is
not a `session_…` code or `insecure_api_url`, the flow reports
`session_invalid`. New codes may be added: keep a default branch when you
switch on `code`.

## Look and language

### `Appearance`

Your look for the flow, on every plan. Logo, texts and button shape come from
the console's branding (Entreprise).

| Field | Type | Description |
|---|---|---|
| `colors` | [`AppearanceColors`](#appearancecolors)`?` | The light theme's colours, and the dark theme's when `darkColors` is not set |
| `darkColors` | `AppearanceColors?` | The dark theme's colours |
| `fontFamily` | `String?` | A font family your app registers (`UIAppFonts`); the face closest to the flow's two weights (regular 400, medium 500) is used. Not set: Figtree, shipped with the SDK. Not found: the system font |
| `headingFontFamily` | `String?` | Screen titles; `fontFamily` when not set |

`init(colors:darkColors:fontFamily:headingFontFamily:)`, every argument
defaulting to `nil`.

### `AppearanceColors`

Every field is an [`RGBA`](#rgba)`?`; one left out keeps VerifNer's.
`init` takes them all, each defaulting to `nil`.

| Field | Used for |
|---|---|
| `accent` | Buttons, progress, selection, the camera guides |
| `onAccent` | Text and icons on the accent. Default: white or near-black, from the accent's lightness |
| `background` | The screen |
| `surface` | Cards, tips, fields |
| `border` | Lines around cards and fields |
| `text` | Titles and body text |
| `textSecondary` | Help text under titles |
| `textMuted` | Hints, captions |

Your colours apply over the console's branding colour.

### `RGBA`

A colour in sRGB: `red`, `green`, `blue`, `alpha`, each `Double` from 0 to 1.
`init(red:green:blue:alpha:)` (values clamped, `alpha` defaults to 1) and
`init(rgb:alpha:)` from `0xRRGGBB`: `RGBA(rgb: 0x2E5BFF)`.

### `ThemeChoice`

`enum ThemeChoice: String`: `light`, `dark`, `auto` (the phone's).

### `Lang`

`enum Lang: String`: `fr`, `en`. The flow's copy is French and English;
French is the master.

### `Branding`

The console's branding (Entreprise), read from the session: you do not
create it, [`ClientSession`](#clientsession) carries it. All fields are
optional.

| Field | Description |
|---|---|
| `color` | `#RRGGBB`: buttons, progress, selection, accents. Any other value is ignored |
| `radius` | `pill`, `soft` or `square` |
| `theme` | `light` or `dark` |
| `logo` | A `data:image/…;base64,` URL or an `https://` link, shown at the top of the welcome screen. Anything else is not shown. Without a logo, the initial of `appName`; without branding, an illustration |
| `titleColor` | Titles in `color` |
| `showWelcome` | Show the welcome screen |
| `showProgress` | Show the progress bar |
| `showSecured` | Show « Sécurisé par VerifNer » |
| `appName` | Public name, in the consent line and on the last screen |
| `privacyUrl` | The organisation's privacy policy, linked from the consent line when it is `https://` |
| `welcomeTitle`, `welcomeHelp`, `start` | Replace the welcome title, help line and start button |

## Documents and selfie

### `DocumentType`

`enum DocumentType: String`: `cni` (an identity card with a back), `cniOld`
(raw value `cni_old`: the older one-page Nigerien card, no back, no chip,
sent as a `cni`), `passport` (the data page). `wire` is the API's value.

### `Side`

`enum Side: String`: `front` (the side with the portrait), `back`.

### `FaceModel`

Where the selfie's face detector comes from.

| Case | Description |
|---|---|
| `builtin` | The cascade shipped in the package; no download. The default |
| `url(URL)` | A cascade downloaded from this address, given up after 10 s |
| `off` | No face detector: the selfie checks sharpness and light only |

The camera asks for one face, near enough, centred in the oval. A cascade
that cannot load just drops the face checks.

### `Direction`

`enum Direction: String`: `left`, `right`, `up`, from the person's point of
view (`left` is towards their left shoulder).

### `LivenessBurst`

What goes up with the selfie as the `liveness` field: `challenge:
[Direction]` (as the frames show them) and `frames: [String]` (small JPEGs,
base64, in the order taken). `init(challenge:frames:)`. Sent only with a
selfie and at least three frames.

## Headless use

For apps that build their own screens. The flow uses these same calls.

### `VerifNerClient`

The client-token routes of one session. `final class`, `Sendable`.

```swift
let vn = VerifNerClient(apiUrl: URL(string: "https://api.verifner.com")!,
                        sessionId: sessionId, clientToken: clientToken)

let session = try await vn.session()                          // mode, status, branding, training
let issue = await vn.precheck(front, document: .cni, side: .front)  // .ok, an issue, or nil
let key = await vn.mrzKey(back)                               // the chip key, or nil

let upload = Task {
    try await vn.verify(
        UploadFiles(front: front, back: back, selfie: selfie),  // ImageFile: JPEGs on disk
        options: UploadOptions(
            onProgress: { f in },                              // 0 to 1, any thread
            onRetry: { attempt, reason in }                    // .network or .busy
        )
    )
}
// upload.cancel() stops the upload and its retries: verify throws .aborted.
switch try await upload.value {
case let .sent(result): _ = result?.verdict                   // nil: sent, answer lost
case let .failed(status, error): _ = (status, error.code)
}
```

| Member | Description |
|---|---|
| `init(apiUrl: URL, sessionId: String, clientToken: String)` | `apiUrl` is the API's origin. A release build accepts `https://` only; `http://` works in debug builds |
| `sessionId: String` | The session's id |
| `session() async throws -> ClientSession` | `GET /v1/sessions/:id/client`. Throws `VerifNerError.api` when the API refuses (`session_expired`, `unauthorized`…, or `insecure_api_url` with status 0 before anything is sent), `.network` when it cannot be reached, `.aborted` when the task is cancelled |
| `precheck(_:document:side:onTimeout:) async -> PrecheckAnswer?` | The photo check: `.ok`, an issue, or `nil` on any failure. Advice only, never stored or billed. Gives up after 7 s and calls `onTimeout` |
| `mrzKey(_ image: ImageFile) async -> MrzKey?` | The chip access key read by the API from the photo that shows the MRZ (a passport's data page, a card's back). `nil` when it could not be read with certainty, after 10 s, or on any failure: ask the person instead |
| `verify(_:options:) async throws -> VerifyOutcome` | `POST /v1/sessions/:id/verify` with the photos. Returns `.sent` or `.failed`; throws `.network` when nothing got through and `.aborted` when the task is cancelled |

`verify` retries a dropped connection or a 5xx (1 s, then 2 s: three tries in
all) and never retries a 4xx. While the API answers 503 (busy) it waits about
5 s and tries again, six tries in all (about 30 s). It has no fixed time
limit, since a slow connection can take minutes and still get there: a try is
given up when it sends nothing for 30 s, or after 5 minutes in all. If a
retry finds the session already completed, the try before it went through and
only its answer was lost: `verify` returns `.sent(nil)`. Send JPEGs of about
1600 px on the long edge, as the flow does. The client never deletes the
files you give it.

### `ClientSession`

What `session()` returns.

| Member | Type | Description |
|---|---|---|
| `id` | `String` | The session's id (`ses_…`) |
| `mode` | [`SessionMode`](#sessionmode) | Live or test |
| `status` | [`SessionStatus`](#sessionstatus) | Where the session stands |
| `documentType` | `DocumentType?` | The document your server asked for, or `nil`. The flow does not read it: fix the document with the `documentType` option |
| `expiresAt` | `Date?` | When the client token stops working |
| `training` | `Bool` | The organisation lets VerifNer keep a pseudonymised copy of the document; the consent line says so |
| `branding` | [`Branding`](#branding)`?` | The console's branding, for an Entreprise application |

### `SessionMode`

`enum SessionMode: String`: `live` (billed, images kept as the organisation
set), `test` (free, images never stored).

### `SessionStatus`

`enum SessionStatus: String`: `pending` (waiting for the photos),
`completed`, `expired` (past its 15 minutes), `unknown` (a status this
version does not know).

### `UploadFiles`

What one upload sends. `init(front:back:selfie:chip:liveness:)`, all but
`front` defaulting to `nil`.

| Field | Type | Description |
|---|---|---|
| `front` | [`ImageFile`](#imagefile) | The side with the portrait, or a passport's data page |
| `back` | `ImageFile?` | A card's other side |
| `selfie` | `ImageFile?` | The person's face |
| `chip` | [`ChipData`](#chipdata)`?` | The chip, sent as the `chip` field |
| `liveness` | [`LivenessBurst`](#livenessburst)`?` | Sent as the `liveness` field when there is a selfie and at least three frames |

### `UploadOptions`

How an upload behaves. Every field is optional; `nil` means the default.
Callbacks may come on any thread.

| Field | Type | Default | Description |
|---|---|---|---|
| `onProgress` | `(@Sendable (Double) -> Void)?` | | The share sent, 0 to 1 |
| `onRetry` | `(@Sendable (Int, RetryReason) -> Void)?` | | Before each new try: the try that failed and why |
| `attempts` | `Int?` | 3 | Tries on a dropped connection or a 5xx other than 503 |
| `busyAttempts` | `Int?` | 6 | Tries while the API answers 503 |
| `stallTimeout` | `TimeInterval?` | 30 s | How long a try may send nothing before it is given up |
| `responseTimeout` | `TimeInterval?` | none | Once everything is sent, how long to wait for the answer. By default only `maxUploadTime` applies, since "sent" means handed to the phone's network stack |
| `maxUploadTime` | `TimeInterval?` | 5 min | The most one try may take, sending and answer together |
| `retryDelay` | `TimeInterval?` | 1 s | First wait after a network failure, doubled each time |
| `busyWait` | `TimeInterval?` | 5 s | Wait after a 503, give or take 20 % |

To stop an upload, cancel the task that awaits `verify`.

### `VerifyOutcome`

How an upload ended.

| Case | Description |
|---|---|
| `sent(VerificationResult?)` | The photos went through. `nil`: they went through but the answer was lost; your server has the verdict |
| `failed(status: Int, error: APIError)` | The API refused the upload, or could not take it. `status` is 0 when nothing was sent (`insecure_api_url`, or `file_unreadable` when a photo file is missing) |

### `APIError`

An error the API answered with: `code` (e.g. `session_expired`, or
`http_<status>` when the API gave none) and `message` (English, for logs;
never shown to the person). `init(code:message:)`. Its `description` shows
the code only.

### `VerifNerError`

What `session()` and `verify` throw.

| Case | Description |
|---|---|
| `network(timedOut: Bool)` | The API could not be reached, after every retry. `timedOut`: the last try sent nothing for too long or ran past its cap |
| `api(code: String, status: Int, message: String)` | The API answered with an error. `status` is 0 when nothing was sent |
| `aborted` | The task was cancelled |

`code` is `network`, the API's code, or `aborted`.

### `RetryReason`

`enum RetryReason`: `network` (the connection dropped, or a 5xx other than
503), `busy` (503: the session is still open).

### `PrecheckAnswer`

What the photo check saw: `ok`, `notADocument`, `wrongSide`, `cutOff`,
`obstructed`, `glare`, `illegible`. `wire` is the API's `issue` (`nil` for
`ok`).

### `ImageFile`

A local image: `url` (a file URL), `width` and `height` in pixels when known,
`mirrored` (flipped left to right compared with the camera's photos).
`init(url:width:height:mirrored:)`.

## NFC chip

Setup and the flow's chip step: [docs/nfc.md](nfc.md).

### `NfcPolicy`

`enum NfcPolicy: String`, the `nfc` option.

| Case | Description |
|---|---|
| `off` | No chip step. The default |
| `optional` | The chip is read when the phone can; the person may go on without it. A phone without a reader skips the step |
| `required` | No way round it; a phone that cannot read a chip cannot finish: « Ce téléphone ne peut pas lire la puce » |

The paper CNI has no chip: never a chip step for it.

### `NfcState`

`enum NfcState: String`: `ready`, `disabled` (Android only), `unavailable`
(no reader).

### `ChipReading`

The protocol of a chip reader: `NFCChipReader`, or a fake in your tests.

| Member | Description |
|---|---|
| `availability: NfcState` | Whether this phone can read a chip now |
| `read(_ key: MrzKey, readPortrait: Bool, onProgress:) async throws -> ChipData` | Waits for the document, opens its chip with `key` (PACE when the chip offers it, else BAC) and reads EF.SOD, EF.DG1 and, with `readPortrait`, EF.DG2. Throws `ChipReadError`; cancelling the task ends the reading with `.cancelled`. `onProgress` is called from any thread, never after `read` returns |
| `read(_ key: MrzKey, onProgress:) async throws -> ChipData` | The same, with the portrait |

### `NFCChipReader`

In the `VerifNerNFC` library. The reader on CoreNFC and NFCPassportReader;
iOS shows its own sheet while it reads.

| Member | Description |
|---|---|
| `init(lang: Lang? = nil)` | `lang`: the language of the iOS sheet; `nil` follows the device |
| `static var isAvailable: Bool` | Whether this device reads NFC tags at all (an iPhone 7 or later; never an iPad or the simulator) |
| `availability` | `.ready` or `.unavailable`: iOS has no NFC switch |
| `read(_:readPortrait:onProgress:)` | As in [`ChipReading`](#chipreading). One reading at a time in an app |

### `ChipReadProgress`

How far a reading has got: `step` ([`ChipReadStep`](#chipreadstep)) and
`fraction` (0 to 1 within the step). `init(_:_:)`.

### `ChipReadStep`

`enum ChipReadStep: String`: `waiting` (for the document), `access` (opening
the chip with the key), `sod`, `dg1`, `dg2` (the portrait, most of the time),
`done`.

### `ChipReadError`

A reading that stopped: `code` ([`ChipReadError.Code`](#chipreaderrorcode))
and `message` (English, for logs; never what the chip holds).
`init(_:_:)`.

### `ChipReadError.Code`

| Case | What happened | What the flow's chip step shows |
|---|---|---|
| `tagLost` | The phone moved | « Le téléphone a bougé. Réessayez sans bouger. » |
| `accessDenied` | The chip refused the MRZ key: a misread or mistyped number or date | « La puce a refusé ces informations. Corrigez-les puis réessayez. », and the key form again |
| `notADocumentChip` | A bank or transit card, not a travel document | « Ce n'est pas la puce d'un passeport ou d'une carte d'identité. » |
| `cancelled` | The person closed the sheet, the task was cancelled, or the sheet timed out | Nothing; the person can start again |
| `unavailable` | No NFC reader | `.optional`: the step is skipped. `.required`: « Ce téléphone ne peut pas lire la puce » |
| `busy` | Another reading is in progress in the app | « La puce n'a pas pu être lue. Réessayez. » |
| `failed` | Anything else | « La puce n'a pas pu être lue. Réessayez. » |

After three failed readings (closing the sheet does not count), the step says
« La puce ne se lit pas » and, with `.optional`, makes going on without the
chip the main button; with `.required`, it suggests sliding the phone or
taking off its case.

### `ChipData`

What a reading returns, the files untouched in base64: `sod`, `dg1`, `dg2`
(`nil` without the portrait), and `accessProtocol` ([`AccessProtocol`](#accessprotocol)`?`,
not reported on iOS). `init(sod:dg1:dg2:accessProtocol:)`. Its `description`
and its mirror never show the values.

### `AccessProtocol`

`enum AccessProtocol: String`: `pace`, `bac`.

### `MrzKey`

The chip access key printed in the MRZ: `documentNumber` (as printed, without
fillers), `dateOfBirth` and `dateOfExpiry` (`YYMMDD`).

| Member | Description |
|---|---|
| `init(documentNumber:dateOfBirth:dateOfExpiry:) throws` | Throws `MrzKeyError.invalidField` naming the field that is not in MRZ form |
| `static func fromMrz(_ lines: [String]) throws -> MrzKey` | From MRZ lines: TD3 (passport, 2×44) or TD1 (ID card, 3×30), long TD1 document numbers included |

Its `description` and its mirror never show the values.

### `MrzKeyError`

`invalidField(String)` (names the field, never its value), `unknownShape`
(neither 2×44 nor 3×30), `incompleteDocumentNumber` (a long TD1 number
without its continuation).

## `VerifNerSDK`

`VerifNerSDK.version`: this package's version, as tagged in the repository
(`"0.1.0-alpha.1"`).
