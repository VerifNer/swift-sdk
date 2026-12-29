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
            path: "Sources/VerifNer"
        ),
        .testTarget(
            name: "VerifNerTests",
            dependencies: ["VerifNer"],
            path: "Tests/VerifNerTests"
        ),
    ],
    swiftLanguageModes: [.v6]
)
