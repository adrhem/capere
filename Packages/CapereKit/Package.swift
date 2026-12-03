// swift-tools-version: 6.4
// Tools version 6.x builds every target in the Swift 6 language mode,
// which turns on complete strict concurrency checking.

import PackageDescription

// One module, used by the app and the action extension (plan D8). No dependencies.
let package = Package(
    name: "CapereKit",
    // iOS is what ships; macOS lets `swift test` run without a simulator.
    platforms: [.iOS(.v27), .macOS(.v27)],
    products: [.library(name: "CapereKit", targets: ["CapereKit"])],
    targets: [
        .target(name: "CapereKit"),
        .testTarget(name: "CapereKitTests", dependencies: ["CapereKit"]),
    ]
)
