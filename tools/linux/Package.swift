// swift-tools-version:6.0
// Runs the app's own rules on Linux, without a Mac: `python3 tools/break_lines.py`.
// The files in Sources/OhThree are links to the real ones. Only what Apple keeps on its own devices is replaced here.
import PackageDescription

let package = Package(
    name: "OhThreeRules",
    targets: [
        .target(name: "SwiftUI"),
        .target(name: "CoreImage"),
        .target(name: "AVFoundation"),
        .target(name: "StoreKit"),
        .target(name: "OhThree", dependencies: ["SwiftUI", "CoreImage", "AVFoundation", "StoreKit"]),
        .testTarget(name: "OhThreeTests", dependencies: ["OhThree"]),
    ],
    swiftLanguageModes: [.v5]
)
