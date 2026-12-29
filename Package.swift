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
            ]
        ),
        .testTarget(
            name: "VerifNerTests",
            dependencies: ["VerifNer"],
            path: "Tests/VerifNerTests"
        ),
    ],
    swiftLanguageModes: [.v6]
)
