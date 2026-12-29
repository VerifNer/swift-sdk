# Example: Nafa, a whole integration

A small fintech app, Nafa (fictional), that verifies its users with VerifNer,
and the server behind it. It shows the complete loop an iOS team builds:

1. **Your server opens a session** with the secret key and gives the app the
   session id and its client token, never the key (`server/`,
   `POST /api/session`). The user's id rides in `metadata`.
2. **The app shows `VerifNerFlow`** with that session, in the app's own
   colours (`appearance`, `VerifNerExample/Theme.swift`).
3. **VerifNer calls your webhook** with `verification.completed`. The server
   checks the `VerifNer-Signature` HMAC (`server/Sources/ExampleServer/Signature.swift`),
   finds the user from `metadata`, and updates the account.
4. **The app follows the account live** and its badge turns to « Identité
   vérifiée », « En cours d'examen » or « Non confirmée ». The app never
   decides: it shows what the server holds.

A developer panel (« Mode test · Panneau développeur ») shows each step as it
happens (App → VerifNer → Webhook → Compte), the timeline, the last event
received, the server's address, and lets you pick a **test scenario** for the
next verification: with a test key any photo will do and the verdict is set
(`verified`, `review`, `rejected`, `expired`, `face_mismatch`). Real photos
are analysed for real: use a specimen, never a real person's document.

```
example/
  VerifNerExample/NafaApp.swift         the app: the account screen, the panel, the flow
  VerifNerExample/Theme.swift           Nafa's colours, and the flow's appearance
  VerifNerExample/Api.swift             calls to the demo server
  VerifNerExample/ServerFollower.swift  follows the account live (long polling)
  VerifNerExample/Home.swift            the account screen and its states
  VerifNerExample/DevPanel.swift        the developer panel
  VerifNerExample/UI.swift              text, buttons, badge, icons
  Config/                               Example.xcconfig (NFC, server address), Info.plist, entitlements
  server/                               the server: session, webhook, account (Swift, no dependency)
```

The server speaks the same routes as the Flutter example's, so either app
works with either server.

## Run it

You need Xcode 16 or newer, a **test** key (console → Clés API; test keys
never store images and never draw on the wallet), and an iPhone. The
simulator runs the app and the panel, but has no camera to photograph a
document.

**1. The server** (macOS 13 or newer)

```sh
cd example/server
VERIFNER_API_KEY=vn_test_… swift run
```

It refuses a live key, and never prints or returns the one it has.
`VERIFNER_API_URL` points it at another API (default
`https://api.verifner.com`), `PORT` at another port (default 3000). It listens
on every interface so a phone on the same network reaches it, and prints the
address to use; `HOST=127.0.0.1` keeps it to this Mac and its simulators.

**2. Webhooks to your machine.** In another terminal, the VerifNer CLI
forwards your test events to the server and signs them like real webhooks:

```sh
VERIFNER_API_KEY=vn_test_… npx @verifner/cli listen --forward localhost:3000/webhooks/verifner
```

It prints a signing secret: restart the server with it.

```sh
VERIFNER_API_KEY=vn_test_… VERIFNER_WEBHOOK_SECRET=whsec_… swift run
```

With a public https address instead (a tunnel, a deployed copy), set
`PUBLIC_URL=https://…` and the server registers its own endpoint with
`POST /v1/webhooks` at start, keeping the secret in `server/.webhook.json`
(ignored by git, readable by you only). That is what your production server
does once. If no webhook arrives within 20 s, the server reads
`GET /v1/sessions/:id` instead, and says so in the panel.

**3. The app**

Open `example/VerifNerExample.xcodeproj`, pick your iPhone and run. To run on
a device, choose your team under Signing & Capabilities and, if Xcode asks, a
bundle identifier of your own.

Open the developer panel and set **Adresse du serveur de démo** to the address
the server printed (`http://<your Mac's address>:3000`); the phone must be on
the same network, and iOS asks once for access to the local network. In the
simulator `http://localhost:3000` works as it is. The default comes from
`VERIFNER_SERVER_URL` in `Config/Example.xcconfig`.

Plain `http://` is allowed to the local network only
(`NSAllowsLocalNetworking`); your app talks to its server over https.

## The chip (NFC)

The panel's « Lecture de la puce (NFC) » sets the flow's `nfc` policy: off,
optional (the default here) or required. The reader is off in this build, so
the step is skipped until you turn it on: set `VERIFNER_NFC = YES` in
`Config/Example.xcconfig` (or pass `VERIFNER_NFC=YES` to `xcodebuild`). The app
then hands the flow `NFCChipReader()` from the `VerifNerNFC` product, signs
with `Config/NFC.entitlements` and uses `Config/Info-NFC.plist`, which adds
the two keys of [docs/nfc.md](../docs/nfc.md). The NFC capability needs a
paid Apple Developer team, and only an iPhone reads a chip.

With a test key the chip is read and checked for real. On a local API that
does not have the issuing state's signers on file, `chip_authenticity` warns
that the root authority is unknown.

## From here to your app

- Add the package and `NSCameraUsageDescription` to your app (see the main
  README).
- Keep the secret key and the decision on your server. The webhook is the
  source of truth; `GET /v1/sessions/:id` is the fallback.
- `appearance` takes your colours and fonts on every plan. The logo, texts
  and button shape are set in the console (Personnalisation, Entreprise
  plan) and arrive with the session.
- The panel shows the decision, never what was read on the document: keep
  personal data out of logs and screens that don't need it.
