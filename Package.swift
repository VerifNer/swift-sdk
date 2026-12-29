// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "VerifNer",
    defaultLocalization: "fr",
    platforms: [
        .iOS(.v15),
    ],
    products: [
        // Guided capture and the client-token calls. Apple's frameworks only.
        .library(name: "VerifNer", targets: ["VerifNer"]),
        // The NFC chip reader, opt-in: an app that does not add this product
        // gets no NFC code, entitlement or dependency. See docs/nfc.md.
        .library(name: "VerifNerNFC", targets: ["VerifNerNFC"]),
    ],
    dependencies: [
        // The same reader as the React Native and Flutter SDKs (CocoaPods
        // `~> 2.1`, which resolves 2.3.1 today). 2.3.1 is the floor so the
        // three SDKs read with the same code; 3.x changed the API.
        .package(url: "https://github.com/AndyQ/NFCPassportReader.git", .upToNextMajor(from: "2.3.1")),
    ],
    targets: [
        .target(
            name: "VerifNer",
            path: "Sources/VerifNer",
            resources: [
                // pico's face cascade (MIT) and its licence, byte for byte as
                // in the React Native and Flutter SDKs.
                .copy("Resources/facefinder"),
                .copy("Resources/facefinder.LICENSE"),
                // Apple's privacy manifest: no tracking, and the one
                // required-reason API the package calls (system uptime,
                // which times uploads and the camera).
                .copy("Resources/PrivacyInfo.xcprivacy"),
                // Figtree (SIL Open Font License 1.1), the flow's font when
                // the app gives none: regular and medium, the only weights
                // the screens use, with the licence that must travel with
                // them. The same files as the React Native and Flutter SDKs.
                .copy("Resources/Fonts"),
            ]
        ),
        .target(
            name: "VerifNerNFC",
            dependencies: [
                "VerifNer",
                .product(name: "NFCPassportReader", package: "NFCPassportReader"),
            ],
            path: "Sources/VerifNerNFC"
        ),
        .testTarget(
            name: "VerifNerTests",
            dependencies: ["VerifNer"],
            path: "Tests/VerifNerTests"
        ),
        .testTarget(
            name: "VerifNerNFCTests",
            dependencies: ["VerifNerNFC", "VerifNer"],
            path: "Tests/VerifNerNFCTests"
        ),
    ],
    swiftLanguageModes: [.v6]
)
