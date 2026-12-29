# NFC chip reading

Reads the chip of a passport, or of an ID card with a chip, and hands back
the raw files for the VerifNer API to authenticate. The paper Nigerien CNI
has no chip. The same reader as the React Native and Flutter SDKs: the same
library (NFCPassportReader 2.x), steps, error codes and texts on the iOS
sheet.

The reader is **off by default**. It is a separate product of the package,
`VerifNerNFC`: an app that only adds `VerifNer` gets no NFC code, no
NFCPassportReader or OpenSSL, and needs no NFC entitlement.

Status: builds for the simulator and for devices, and its logic is tested
against a fake reader (the simulator has no NFC). **Not yet run on an
iPhone with this SDK.** The Flutter SDK's example app has read an ID card's
chip on an Android phone; this SDK has read none. Treat the reading as
untested until it has.

## Turning it on

iOS 15, iPhone 7 or later; no iPad.

1. Add the `VerifNerNFC` library next to `VerifNer`. In Xcode: File → Add
   Package Dependencies, `https://github.com/VerifNer/swift-sdk`, and tick
   both libraries for the app target. In a `Package.swift`:

   ```swift
   .target(
       name: "MyApp",
       dependencies: [
           .product(name: "VerifNer", package: "swift-sdk"),
           .product(name: "VerifNerNFC", package: "swift-sdk"),
       ]
   )
   ```

   It brings NFCPassportReader and, through it, a prebuilt OpenSSL.
2. Capability "Near Field Communication Tag Reading" (entitlement
   `com.apple.developer.nfc.readersession.formats` = `TAG`). It needs a paid
   Apple Developer team.
3. `Info.plist`:

   ```xml
   <key>NFCReaderUsageDescription</key>
   <string>Lire la puce de votre document pour vérifier votre identité.</string>
   <key>com.apple.developer.nfc.readersession.iso7816.select-identifiers</key>
   <array><string>A0000002471001</string></array>
   ```

   `A0000002471001` is the eMRTD application of ICAO 9303. Without it iOS
   never hands the chip to the reader.

The package adds none of this to the app: entitlements and `Info.plist` are
the app's.

## In the flow

Give the flow the reader and a policy:

```swift
import VerifNer
import VerifNerNFC

VerifNerFlow(
    sessionId: id, clientToken: token,
    options: VerifNerFlowOptions(nfc: .optional, chipReader: NFCChipReader())
)
```

After the document photos, the chip step asks the API for the key in the
photo that shows the MRZ (the passport's page, a card's back), else lets the
person type it, then reads the chip. `.optional` skips the step on a phone
without a reader and always lets the person go on without the chip;
`.required` has no way round it, and a phone without a reader stops there.
Without `chipReader` the phone counts as having no reader.

## Headless use

To build your own screens:

```swift
import VerifNer
import VerifNerNFC

let reader = NFCChipReader()
if reader.availability == .ready {
    do {
        let key = try await vn.mrzKey(backOrPassportPhoto) ?? MrzKey.fromMrz(mrzLines)
        let chip = try await reader.read(key) { p in
            // p.step (.waiting, .access, .sod, .dg1, .dg2, .done), p.fraction
        }
        let outcome = try await vn.verify(
            UploadFiles(front: front, back: back, selfie: selfie, chip: chip))
    } catch let e as ChipReadError {
        e.code // .tagLost, .accessDenied, .cancelled…
    } catch {
        // MrzKeyError, VerifNerError
    }
}
```

- `availability` is `.ready` or `.unavailable` (no reader: an iPad, an
  iPhone older than the 7, the simulator). iOS has no NFC switch, so never
  `.disabled`. With `.unavailable`, verify by photos only.
- iOS shows its own sheet while it reads, with its own Cancel button. Its
  texts are in French or English from the device's language;
  `NFCChipReader(lang: .fr)` fixes the language.
- Cancelling the task that called `read` ends the reading and closes the
  sheet; `read` then throws `cancelled`.
- `onProgress` is called from any thread, and never after `read` returns.
- `ChipReading` is the protocol `NFCChipReader` implements: take it where
  your code reads a chip, and pass a fake in your tests.
- `readPortrait: false` skips the portrait (15 to 30 KB, a few seconds).
  Keep it on: the API then compares the selfie with the portrait the state
  signed.

| `ChipReadError.Code` | What happened | What to do |
|---|---|---|
| `tagLost` | The phone moved. | Try again, keeping still. |
| `accessDenied` | The chip refused the key: a misread or mistyped number or date. | Let the person correct the key. |
| `notADocumentChip` | A bank or transit card. | Hold the phone on the document. |
| `cancelled` | The person closed the sheet, the task was cancelled, or the sheet timed out. | Nothing to report. |
| `unavailable` | No NFC reader. | Photos only. |
| `busy` | Another reading is in progress in the app. | Wait for it. |
| `failed` | Anything else. | Try again, or go on without the chip. |

The error's `message` is English, for logs, and never shows what the chip
holds.

## The MRZ key

The chip only opens with the document number, date of birth and date of
expiry printed in the MRZ (`MrzKey`, dates as `YYMMDD`). Three ways to get it:

- `vn.mrzKey(photo)`: the API reads it from the photo, and answers only when
  every MRZ check digit holds (nil otherwise);
- `MrzKey.fromMrz(lines)`, from MRZ lines the app read itself (TD3 2×44, TD1
  3×30, long card numbers handled);
- `MrzKey(documentNumber:dateOfBirth:dateOfExpiry:)`, the three values typed
  by the person.

## What is sent

The phone decides nothing: `UploadFiles(chip:)` adds one text field, `chip`,
to the upload, holding the files in base64 exactly as read
(`{ sod, dg1, dg2 }`). The API checks the hashes, the signature and who
signed. The SDK logs nothing and keeps nothing read from the chip;
`ChipData` and `MrzKey` never print their values.

NFCPassportReader writes to the unified log through Apple's `Logger`: its
steps at info level, failures at error level, and values (the MRZ key, the
session keys) at debug level only, which the system does not keep by
default. `Logger` redacts them as private either way.

## How it is built

| Where | What |
|---|---|
| `Sources/VerifNer/Core/ChipReading.swift` | `ChipReading`, `ChipReadProgress`, `ChipReadError`, and the chip step's helpers (progress, what to say after a failure). No NFC code. |
| `Sources/VerifNerNFC/` | `NFCChipReader` (the public reader, one reading at a time, cancellation, progress), `Sheet.swift` (the access string, the steps, the sheet's texts, the error codes), `PassportDriver.swift` (the NFCPassportReader call: EF.COM, EF.SOD, DG1 and DG2 asked for by name, PACE then BAC, Chip Authentication skipped). |
| `Tests/VerifNerNFCTests/` | The reader against a fake driver, the texts and codes, and a check that NFCPassportReader still keeps its session where cancellation finds it. |

NFCPassportReader 2.x has no call to stop a reading: a cancelled task finds
the reader's CoreNFC session by reflection and ends it. A version of the
library that moves it fails `testTheReaderStillKeepsItsSession`; cancelling
would then wait for the person to close the sheet.

Licences of what the reader pulls in: NFCPassportReader MIT, OpenSSL
Apache-2.0.

## Not done

- Active / Chip Authentication (a cloned chip is not detected).
- `accessProtocol` (PACE or BAC) is not reported on iOS, as in the other
  SDKs.
