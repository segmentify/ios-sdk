// swift-tools-version:5.9
import PackageDescription

// The demo app's own logic, kept apart from its screens so that it has tests:
// `swift test` runs them on a Mac, without a simulator and without the SDK.
let package = Package(
    name: "DemoKit",
    platforms: [.iOS(.v15), .macOS(.v12)],
    products: [.library(name: "DemoKit", targets: ["DemoKit"])],
    targets: [
        .target(name: "DemoKit"),
        .testTarget(name: "DemoKitTests", dependencies: ["DemoKit"]),
    ]
)
