# VerifNer for iOS

Guided document and selfie capture for the [VerifNer](https://verifner.com)
identity verification API, in Swift: the iOS counterpart of
[`@verifner/react-native`](https://github.com/VerifNer/react-native-sdk) and
[`verifner_flutter`](https://github.com/VerifNer/flutter-sdk).

> **In development.** Nothing is released yet. Until then, use the hosted
> capture page: `POST /v1/sessions` returns its `url`, which a web view or
> the browser can open. See [docs.verifner.com](https://docs.verifner.com).

## Usage

Not released yet: there is no version tag to depend on. To try it, add
`https://github.com/VerifNer/swift-sdk` with Swift Package Manager (Xcode:
File → Add Package Dependencies) on the `main` branch, and the `VerifNer`
library to your app. iOS 15 or newer.

Your server opens a session with its secret key (`POST /v1/sessions`) and
gives the app only the session's `id` and `client_token`. Then show the flow
full screen:

```swift
import VerifNer

.fullScreenCover(item: $session) { s in
    VerifNerFlow(
        sessionId: s.id,
        clientToken: s.clientToken,
        options: VerifNerFlowOptions(lang: .fr),
        onComplete: { _ in session = nil },  // photos received; your server has the verdict
        onExit: { session = nil }
    )
}
```

With UIKit:

```swift
let flow = VerifNerViewController(
    sessionId: id, clientToken: token,
    onComplete: { [weak self] _ in self?.dismiss(animated: true) },
    onExit: { [weak self] in self?.dismiss(animated: true) }
)
present(flow, animated: true)
```

`onComplete` means the photos were received, not that the person is
verified: decide from the webhook or `GET /v1/sessions/:id` on your server.
Add `NSCameraUsageDescription` to your `Info.plist`, or iOS closes the app
when the camera opens.

## Documentation

- Integration guide: [English](./docs/integration.md),
  [français](./docs/integration.fr.md)
- Reference: [English](./docs/reference.md),
  [français](./docs/reference.fr.md)
- [Reading the document's chip (NFC)](./docs/nfc.md)
- [OWASP MASVS self-assessment](./docs/security/masvs.md)
- [`example/`](./example/README.md): an app and its server

## Licence

[MIT](./LICENSE).

Third-party files shipped in the package:

- [Figtree](https://github.com/erikdkennedy/figtree), the flow's font when
  the app gives none (regular and medium):
  [SIL Open Font License 1.1](./Sources/VerifNer/Resources/Fonts/OFL.txt).
- pico's face cascade (`facefinder`):
  [MIT](./Sources/VerifNer/Resources/facefinder.LICENSE).
