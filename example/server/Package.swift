// swift-tools-version: 6.0
// The example app's server: what your own backend does around VerifNer,
// with Apple's frameworks only (Foundation, Network, CryptoKit).
import PackageDescription

let package = Package(
    name: "VerifNerExampleServer",
    platforms: [
        .macOS(.v13),
    ],
    targets: [
        // The routes, the account, the webhook check: tested without a
        // network.
        .target(
            name: "ExampleServer",
            path: "Sources/ExampleServer"
        ),
        // Reads the environment and listens.
        .executableTarget(
            name: "example-server",
            dependencies: ["ExampleServer"],
            path: "Sources/example-server"
        ),
        .testTarget(
            name: "ExampleServerTests",
            dependencies: ["ExampleServer"],
            path: "Tests/ExampleServerTests"
        ),
    ],
    swiftLanguageModes: [.v6]
)
