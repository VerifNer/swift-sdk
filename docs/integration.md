# Integration guide

[← README](../README.md) · **English** · [Français](integration.fr.md)

From a test key to live verifications: your server opens a session, your app
shows the flow, your server reads the decision. Every type and member is in
the [reference](reference.md).

1. [Your server: open a session](#step-1-your-server-opens-a-session)
2. [Your app: install the SDK](#step-2-install-the-sdk)
3. [Your app: the camera permission](#step-3-the-camera-permission)
4. [Your app: show the flow](#step-4-show-the-flow)
5. [Your server: read the decision](#step-5-your-server-reads-the-decision)
6. [Test on a real iPhone](#step-6-test-on-a-real-iphone)
7. [Go live](#step-7-go-live)

Then: [callbacks](#callbacks), [options](#options),
[colours and fonts](#colours-and-fonts), [languages](#languages),
[the document's chip](#the-documents-chip-nfc),
[without the screens](#without-the-screens),
[privacy](#privacy), [troubleshooting](#troubleshooting).

## What the SDK does

`VerifNerFlow` is the whole capture, in your app: a welcome screen, the
choice of document and country, the camera with live quality hints, a check
of each photo, the back of an identity card, the document's chip when you
turn it on, the selfie with a head-turn challenge, then the upload, with
retries on a bad network. Every error screen says what to do next. The photos
are cropped and compressed on the phone before they leave it.

The SDK decides nothing. VerifNer's API checks the document and the face, and
the verdict reaches **your server**. Three parties, and one rule: **the secret
key stays on your server**.

1. Your **server** opens a session with your secret key and gets a session
   `id` and a `client_token`.
2. Your **app** gives those two values to `VerifNerFlow`, which guides the
   person and uploads the photos with the client token.
3. Your **server** reads the verdict from the webhook or from
   `GET /v1/sessions/:id`, and decides what happens to the customer.

> **Never decide from the app.** What the app receives is for display only: a
> modified app can show anything. The decision is the one your server reads.

The same flow exists for [React Native](https://github.com/VerifNer/react-native-sdk)
and [Flutter](https://github.com/VerifNer/flutter-sdk), with the same screens,
copy and error codes.

## Before you start

| You need | Notes |
|---|---|
| A VerifNer account and a **test key** (`vn_test_…`) | Console → Clés API. Test keys never store images and are never billed |
| A server you control | Any language. It holds the secret key and talks to the VerifNer API |
| An iOS app, iOS 15 or newer, built with Xcode 16 or newer | SwiftUI or UIKit |
| A real iPhone for testing | The simulator has no camera, and no NFC |

## Step 1: your server opens a session

Add one route to your server. Your app calls it when a customer starts a
verification.

```js
// POST /kyc/session  → { sessionId, clientToken }
app.post('/kyc/session', async (req, res) => {
  const r = await fetch('https://api.verifner.com/v1/sessions', {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${process.env.VERIFNER_API_KEY}`, // vn_test_… or vn_live_…
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({
      reference: req.user.id, // your own id for this customer, returned to you as is
    }),
  });
  if (!r.ok) return res.status(502).json({ error: 'could not open a session' });
  const s = await r.json();
  // Keep s.id with the customer: it is how you find the verdict later.
  await db.kyc.insert({ userId: req.user.id, sessionId: s.id, status: 'pending' });
  res.json({ sessionId: s.id, clientToken: s.client_token });
});
```

- Protect this route like any other in your app (the customer is signed in).
- A session lasts **15 minutes** and accepts **one** successful upload. Open a
  new one for each attempt; never store or reuse a `client_token`.
- Send **only** `id` and `client_token` to the app. The key itself never
  leaves the server, and no parameter of the SDK accepts it.
- To fix the document in the app (passport only, for example), use the
  flow's [`documentType` option](#options).

The example's server ([`example/server`](../example/server/)) does the same
in Swift: `VERIFNER_API_KEY=vn_test_… swift run` in that folder.

**Without the SDK.** The answer to `POST /v1/sessions` also carries `url`,
the session's link to the hosted capture page. An app that would rather not
embed the SDK can open it in the browser. It is a web page: no NFC chip
reading, and none of the options below. Treat the link like the client token:
it opens the session.

## Step 2: install the SDK

With Swift Package Manager. In Xcode: File → Add Package Dependencies, enter

```
https://github.com/VerifNer/swift-sdk
```

and add the `VerifNer` library to your app target. In a `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/VerifNer/swift-sdk", from: "0.1.0-alpha.1"),
],
targets: [
    .target(name: "MyApp", dependencies: [
        .product(name: "VerifNer", package: "swift-sdk"),
    ]),
]
```

**Until the first release is tagged**, there is no version to depend on: use
the `main` branch (Xcode: Dependency Rule → Branch → `main`;
`Package.swift`: `branch: "main"`). During the alpha any release may break:
read the [changelog](../CHANGELOG.md) before upgrading, or pin one version
with `exact:`.

`VerifNer` depends on Apple's frameworks only. The chip reader is a second
library, `VerifNerNFC`, which you add only if you read chips
([below](#the-documents-chip-nfc)).

## Step 3: the camera permission

In your app's `Info.plist`, the sentence iOS shows the first time the flow
opens the camera:

```xml
<key>NSCameraUsageDescription</key>
<string>Nous utilisons la caméra pour photographier votre pièce d'identité et prendre un selfie.</string>
```

Without it iOS closes the app when the camera opens.

The SDK asks the person for the permission itself, the first time the camera
opens. A refusal shows « Caméra inaccessible » with a button to the app's
page in Settings. Nothing else is needed: the microphone, the location and
the photo library are never asked for (the [gallery](#options) uses the
system's photo picker, which needs no permission).

## Step 4: show the flow

Give the flow the whole screen. With SwiftUI, `fullScreenCover`: ask your
server for a session, then show `VerifNerFlow` with it.

```swift
import SwiftUI
import VerifNer

/// What your server's route returns (step 1).
struct KycSession: Decodable, Identifiable {
    let sessionId: String
    let clientToken: String
    var id: String { sessionId }
}

struct KycView: View {
    @State private var session: KycSession?
    @State private var sent = false
    @State private var failed = false

    var body: some View {
        VStack(spacing: 16) {
            if sent {
                Text("Vérification envoyée. Nous vous prévenons dès qu'elle est traitée.")
            } else {
                Button("Vérifier mon identité") { Task { await open() } }
            }
            if failed { Text("Impossible de démarrer la vérification.") }
        }
        .fullScreenCover(item: $session) { s in
            VerifNerFlow(
                sessionId: s.sessionId,
                clientToken: s.clientToken,
                options: VerifNerFlowOptions(lang: .fr),
                // The photos are in. Your server has the verdict.
                onComplete: { _ in sent = true },
                // An error screen was shown: for your logs.
                onError: { e in print("kyc", e.code) },
                // The person leaves: « Fermer », or back on the first screen.
                onExit: { session = nil }
            )
        }
    }

    // Ask YOUR server for a session (step 1).
    private func open() async {
        failed = false
        do {
            var request = URLRequest(url: URL(string: "https://your.server/kyc/session")!)
            request.httpMethod = "POST"
            request.setValue("Bearer \(yourOwnUserToken)", forHTTPHeaderField: "Authorization")
            let (data, _) = try await URLSession.shared.data(for: request)
            session = try JSONDecoder().decode(KycSession.self, from: data)
        } catch {
            failed = true
        }
    }
}
```

With UIKit, `VerifNerViewController` is the same flow in a view controller
that presents itself full screen and cannot be swiped down:

```swift
import UIKit
import VerifNer

final class KycViewController: UIViewController {
    func startVerification(sessionId: String, clientToken: String) {
        let flow = VerifNerViewController(
            sessionId: sessionId,
            clientToken: clientToken,
            options: VerifNerFlowOptions(lang: .fr),
            onComplete: { [weak self] _ in self?.showPending() },
            onError: { e in print("kyc", e.code) },
            onExit: { [weak self] in self?.dismiss(animated: true) }
        )
        present(flow, animated: true)
    }

    private func showPending() {
        // Your own "we are checking" state; the flow shows « Vérification
        // envoyée » until the person taps « Fermer ».
    }
}
```

Four things to get right:

- **Give the flow the whole screen.** `fullScreenCover` or
  `VerifNerViewController`, not a navigation stack (its back swipe would fight
  the flow's), not a sheet that can be swiped away, not a scroll view. The
  flow paints its own background and keeps clear of the status bar and the
  home indicator itself.
- **Back is the flow's.** Its back buttons and a swipe from the left edge
  walk back through the screens; on the first screen a close button
  (top left, where later screens have back) and the swipe call `onExit`.
- **Taking the flow off the screen ends it.** An upload in progress stops and
  the photos are deleted. If the upload had already reached VerifNer, the
  session may still complete: your server finds out as usual (step 5).
- **`onComplete` means "photos received", not "verified".** By default the
  person sees « Vérification envoyée » and, when you give `onExit`, a
  « Fermer » button. Move them to a waiting state and let your server tell
  the app the outcome.

The flow reads the session once. For a new attempt, open a new session and
show a new flow: with `fullScreenCover(item:)` each new session builds one;
elsewhere, `.id(sessionId)` does.

[`example/`](../example/README.md) is a whole app built this way, with its
server.

## Step 5: your server reads the decision

The verdict arrives on your server, in one of two ways. Use the webhook in
production; reading the session is fine while you build.

**A. Webhook (recommended).** Add an endpoint in the console (Webhooks). At
each verdict VerifNer sends a signed `POST`:

```js
app.post('/webhooks/verifner', express.raw({ type: 'application/json' }), async (req, res) => {
  // Verify the VerifNer-Signature header first: see the webhook guide below.
  const event = JSON.parse(req.body);
  if (event.type === 'verification.completed') {
    const v = event.data; // { id, verdict, final_verdict, score, document_type, ... }
    await onVerdict(v.final_verdict ?? v.verdict, v);
  }
  res.sendStatus(200);
});
```

Check the signature before trusting the body:
[webhook guide](https://docs.verifner.com/en/guides/webhooks).

**B. Read the session.** With the session `id` you kept in step 1:

```js
const r = await fetch(`https://api.verifner.com/v1/sessions/${sessionId}`, {
  headers: { Authorization: `Bearer ${process.env.VERIFNER_API_KEY}` },
});
const s = await r.json();
// s.status: 'pending' | 'completed' | 'expired'
// s.result: null until completed, then { verdict, final_verdict, score, document_type }
```

**What to do with the verdict:**

| `verdict` | Meaning | What you do |
|---|---|---|
| `verified` | Every check passed (score 0.90 or more) | Accept the customer |
| `review` | A doubt (score 0.60 to 0.89) | A person on your team looks at it in the console (Sessions). Their decision arrives as `final_verdict`, in a second webhook |
| `rejected` | A check failed (score under 0.60) | Refuse, or let the customer try again with a new session |

When `final_verdict` is set, it replaces `verdict`. More in
[the verdict](https://docs.verifner.com/en/concepts/verdict).

## Step 6: test on a real iPhone

Use your **test key**. Nothing is stored or billed.

1. Start your server with `VERIFNER_API_KEY=vn_test_…`.
2. Run the app on a physical iPhone (Xcode: pick the device, then Run) and
   open your verification screen. The welcome screen shows a « MODE TEST »
   badge.
3. Go through the flow: document, selfie, head turn, sending.
4. Check that your server received the verdict (step 5), and that the session
   appears in the console under Sessions, in test mode.

Check these before you call it done:

- [ ] Nothing sits under the status bar or the home indicator, and
      « Sécurisé par VerifNer » shows under the button.
- [ ] After each document photo, the review picture shows the document
      filling the frame.
- [ ] The selfie and the head turn are accepted and the flow reaches
      « Vérification envoyée ».
- [ ] Refusing the camera shows « Caméra inaccessible » with « Ouvrir les
      réglages ».
- [ ] Turning the network off during sending shows « Pas de connexion » with
      « Réessayer », and the retry works.
- [ ] A session left open for 15 minutes ends on « Session expirée », and a
      new session works.
- [ ] A swipe from the left edge goes back, and on the first screen leaves
      the flow, as its close button does.
- [ ] With the chip on: the chip of a real passport or ID card is read.
- [ ] Your server decides from the webhook or the session, never from
      `onComplete`.

## Step 7: go live

1. In the console, accept the terms to open live mode (owner or admin), and
   make sure the prepaid wallet has a balance if your plan needs one.
2. Create a **live key** (`vn_live_…`) and put it on your server in place of
   the test key. Nothing changes in the app.
3. Point your production webhook endpoint at your production server.
4. Run one real verification end to end before opening it to customers.

In live mode a verification with an empty wallet is refused before any work
(`insufficient_balance`); the person sees « Service momentanément
indisponible ».

## Callbacks

All four are optional and called on the main actor.

| Callback | When | What to do |
|---|---|---|
| `onComplete(VerificationResult?)` | The photos were received, as the last screen shows. Once per flow | Move the person to a waiting state. The result (`id`, `verdict`, `score`, `documentType`, `latency`, `createdAt`) is for display |
| `onError(VerifNerFlowError)` | Each time an error screen shows: `code` says why, `message` is what the person read | Log `code`. The flow stays up and offers what can be done next |
| `onStep(FlowStep)` | Each change of step, starting with the first | Analytics |
| `onExit()` | The person leaves: the close button of the first screen, « Fermer » on the last screen or an error screen, the close button of a required chip this phone cannot read, or a swipe from the left edge on the first screen, the last screen or an error screen | Take the flow off the screen |

- **`onComplete(nil)`**: a try failed on the network, and the next one found
  the session already completed. The photos went through, but their answer
  was lost. The person still sees « Vérification envoyée »; your server has
  the verdict as usual. Never read a missing result as a failure.
- **`onError`** is called for every error screen, including the session check
  when the flow opens (an expired session shows « Session expirée » at once).
  It is not called for the photo check's advice, for a chip that did not read
  (the chip step says so itself), or after the flow left the screen. The
  codes are in the [reference](reference.md#errors-shown-in-the-app); new
  ones may be added, so keep a default branch.
- **`onStep`** reports `intro`, `document` (also the country picker),
  `prepare` (also « turn the card over » and the selfie tips), `front`,
  `back`, `chip`, `selfie` (with the head turn), `review` (checking a photo),
  `uploading`, `result` and `error`, each time the step changes. Going back
  reports the step again.
- **`onExit`**: without it there is no close button on the first screen, no
  « Fermer » button, and a swipe on the first screen does nothing, so your
  app must close the flow itself (from `onComplete`, for example).

## Options

`VerifNerFlowOptions` holds everything else; every field has a default.

```swift
VerifNerFlow(
    sessionId: s.sessionId,
    clientToken: s.clientToken,
    options: VerifNerFlowOptions(lang: .en, documentType: .passport, showVerdict: true)
)
```

| Option | Default | What it does |
|---|---|---|
| `lang` | `.fr` | The language shown first: `.fr` or `.en`. See [languages](#languages) |
| `documentType` | `nil` | `.passport` skips the document page. `.cni` offers identity cards only (the person still picks the country). `nil`: the person chooses |
| `selfie` | `true` | Ask for a selfie, compared with the document's portrait |
| `theme` | `.auto` | `.light`, `.dark`, or `.auto`, which follows the phone |
| `appearance` | `nil` | Your colours and fonts: see [colours and fonts](#colours-and-fonts) |
| `showVerdict` | `false` | Show the verdict at the end (verified, in review, not confirmed), never its reasons. By default the person sees « Vérification envoyée » |
| `autoCapture` | `false` | Document photos take themselves once sharp and steady. By default the person taps a shutter that lights up when the view is right; it works anyway after 8 s |
| `precheck` | `true` | On « Vérifiez la photo », VerifNer says what to fix (wrong side, cut off, glare…). Advice only, never blocking. Once a check has gone unanswered for 7 s, the next ones are skipped |
| `liveness` | `true` | After the selfie, the person turns their head left and right in a random order while the camera takes small frames, sent with the selfie for the API's liveness check. Needs `selfie` |
| `faceModel` | `.builtin` | The selfie's face checks (one face, near enough, centred in the oval): `.builtin` is the cascade in the package, `.url(…)` downloads one (given up after 10 s), `.off` keeps the sharpness and light checks only. A cascade that cannot load just drops the face checks |
| `country` | `nil` | The issuing country picked at first, alpha-3 (`"SEN"`) or alpha-2. `nil`: Niger when offered, else the first of `countries` |
| `countries` | `nil` | The countries the person may choose from, alpha-3 or alpha-2. `nil`: every country. A passport is offered for each, an identity card only where VerifNer reads one. With one country the picker is not shown |
| `flagsUrl` | `https://cdn.verifner.com/flags` | Base URL of the round flags (`<url>/sn.svg`), or `nil` for the country code in a disc |
| `nfc` | `.off` | Read the document's chip after its photos: `.optional` or `.required`. Needs `chipReader`. See [the document's chip](#the-documents-chip-nfc) |
| `chipReader` | `nil` | The chip reader, `NFCChipReader()` from `VerifNerNFC`. Without one the phone counts as having no reader |
| `gallery` | `false` | Offer a photo from the phone's library for the document (never the selfie), through the system's photo picker: no permission asked. The flow works on a copy and deletes it |

Every member, with its type, is in the [reference](reference.md#verifnerflowoptions).

## Colours and fonts

`appearance` puts the flow in your app's colours and fonts, on every plan.
Any colour left out keeps VerifNer's; `darkColors` replaces `colors` in the
dark theme.

```swift
VerifNerFlowOptions(
    theme: .dark,
    appearance: Appearance(
        colors: AppearanceColors(
            accent: RGBA(rgb: 0xF5A524),        // buttons, progress, selection, camera guides
            onAccent: RGBA(rgb: 0x15120A),      // text on the accent; left out, white or near-black
            background: RGBA(rgb: 0x0C0D10),
            surface: RGBA(rgb: 0x16181D),       // cards, tips
            border: RGBA(rgb: 0x23262E),
            text: RGBA(rgb: 0xECEEF1),
            textSecondary: RGBA(rgb: 0x9AA1AB),
            textMuted: RGBA(rgb: 0x6F7682)
        ),
        fontFamily: "Inter",                   // a family your app registers
        headingFontFamily: "Space Grotesk"     // screen titles; fontFamily when left out
    )
)
```

- **Fonts**: without `fontFamily` the flow uses Figtree, which the SDK
  ships with its licence (SIL Open Font License 1.1); there is nothing to
  add to your app. Your own family must be in your app and listed under
  `UIAppFonts` (« Fonts provided by application ») in `Info.plist`. Give the
  family name as iOS knows it (`UIFont.familyNames`). The flow uses two
  weights, regular (400) for text and medium (500) for titles and buttons,
  and picks your family's face of the closest weight. A family it cannot
  find falls back to the system font.
- **`theme`**: `.auto` follows the phone's light or dark appearance.
- **The console's branding** (Entreprise plan, set in the console under
  Personnalisation) comes with the session: logo, public name, privacy link,
  texts of the welcome screen, button shape, accent colour and theme. The
  logo tops the welcome screen (the public name's initial when there is no
  logo; without branding, an illustration of a card and a face). Your
  `appearance` colours apply over its colour; a theme set there wins over
  `theme`.

## Languages

The flow speaks French and English, with the same words as the other
VerifNer SDKs; French is the master copy. `lang` is the language shown first.
The person can switch on the welcome screen. With SwiftUI, a new `lang` from
your app switches a flow already showing.

The iOS sheet shown while a chip is read follows the phone's language;
`NFCChipReader(lang: .fr)` fixes it.

## The document's chip (NFC)

Passports and ID cards with a chip carry a copy of their data signed by the
issuing state. With the `VerifNerNFC` library, the NFC capability and two
`Info.plist` entries, add a reader and a policy:

```swift
import VerifNer
import VerifNerNFC

VerifNerFlowOptions(nfc: .optional, chipReader: NFCChipReader())  // or .required
```

After the document photos the flow then reads the chip and sends it with the
photos; the API checks the state's signature. `.optional` skips the step on a
phone without a reader and always lets the person go on without the chip;
`.required` has no way round it. Never for the paper CNI, which has no chip.

Setup, the person's experience and headless use: [docs/nfc.md](nfc.md).

## Without the screens

For an app that builds its own screens, `VerifNerClient` makes the same
calls with the same retries:

```swift
let vn = VerifNerClient(apiUrl: URL(string: "https://api.verifner.com")!,
                        sessionId: id, clientToken: token)
let session = try await vn.session()                       // mode, status, branding
let outcome = try await vn.verify(UploadFiles(front: front, back: back, selfie: selfie))
```

The calls, the upload options and the errors are in the
[reference](reference.md#verifnerclient).

## Privacy

- **What leaves the phone**, only to the API, with the session's client
  token: the document photos (cropped, at most 1600 px, about 300 KB), the
  selfie and, with `liveness`, up to twelve small frames (320 px) of the head
  turning; with the chip, the files read from it, as they are; with
  `precheck`, a smaller copy of each document photo, which VerifNer checks
  and does not store. The photos are drawn again from their pixels, so the
  original file's metadata (a gallery photo's location, for example) is not
  sent.
- **What stays on the phone**: the photos the flow writes to the SDK's folder
  in your app's temporary directory. It deletes each one as soon as it is
  done with it, and all of them when it leaves the screen; what an app killed
  mid-flow left is deleted when the next flow opens. Liveness frames and the
  camera preview never touch the disk. The SDK stores nothing else: no
  preferences, keychain items or database.
- **Nothing else**: no analytics, no crash reports, no device identifiers, no
  logging. Besides the API, the flow fetches the round flags (from
  cdn.verifner.com unless `flagsUrl` says otherwise), a face cascade only if
  `faceModel` names a URL, and the logo of the console's branding when it is
  a link.
- **Consent**: the welcome screen says what the photos are for and links your
  privacy notice when the console's branding sets one. If your organisation
  lets VerifNer keep a pseudonymised copy of documents to improve its models,
  the line says so. What VerifNer keeps, and for how long:
  [data retention](https://docs.verifner.com/en/reference/data-retention).

How the SDK stands against OWASP MASVS, and what your app must do:
[security/masvs.md](security/masvs.md).

## Troubleshooting

| What you see | Cause | Fix |
|---|---|---|
| The app closes when the camera opens | `NSCameraUsageDescription` missing from `Info.plist` | Step 3, then rebuild |
| « Caméra inaccessible » with « Ouvrir les réglages » | The permission was refused | The button opens the app's settings |
| « Caméra inaccessible » without a settings button | No camera: the simulator | Test on a real iPhone |
| « Session expirée » on the first screen | The session is older than 15 minutes, or was already used | Open a new session for each attempt (step 1); never reuse one |
| `session_invalid` in `onError` | Wrong `sessionId` / `clientToken`, or `apiUrl` points at another environment than the key | Send the app exactly what `POST /v1/sessions` returned, and use the same API in both places |
| `insecure_api_url` in `onError` | A release build was given an `http://` `apiUrl`; nothing was sent | Use `https://api.verifner.com`. `http://` works in debug builds only, for a local API |
| « Pas de connexion » with a local `http://` API | The iPhone cannot reach that address (`localhost` is the phone itself), or App Transport Security refused cleartext | Use the computer's address on the network; in the debug app's `Info.plist`, `NSAppTransportSecurity` → `NSAllowsLocalNetworking` |
| The flow cannot be left | No `onExit` | Give `onExit` and take the flow off the screen there |
| The back swipe goes back in your navigation instead of the flow | The flow was pushed on a navigation stack | Present it full screen (step 4) |
| « Ce téléphone ne peut pas lire la puce » | `nfc: .required` without a `chipReader`, or a device without NFC (an iPad, the simulator) | Pass `NFCChipReader()`, or use `.optional` |
| `No such module 'VerifNerNFC'` | The library is not added to the app target | Add `VerifNerNFC` with `VerifNer` ([docs/nfc.md](nfc.md)) |
| Your font does not show | Not listed in `UIAppFonts`, or not the family name iOS knows | Check `UIFont.familyNames` |
| The verdict never reaches your server | No webhook endpoint for that mode, or it answers an error | Console → Webhooks: check the endpoint and its delivery log. Test and live endpoints are separate |
| « Service momentanément indisponible » | Live key and empty wallet (`insufficient_balance`) | Top up in the console (Portefeuille) |

Still stuck: the console's Journaux page lists every call your key and
sessions made, with its error code.
