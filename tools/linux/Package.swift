// swift-tools-version:6.0
// Runs the app's own rules on Linux, without a Mac: `python3 tools/break_lines.py`.
// The files in Sources/OhThree and Sources/OhThreeCamera are links to the real ones. Only what Apple keeps on its own devices is replaced here.
import PackageDescription

let package = Package(
    name: "OhThreeRules",
    targets: [
        .target(name: "SwiftUI"),
        .target(name: "UIKit"),
        .target(name: "CoreImage"),
        .target(name: "AVFoundation", dependencies: ["CoreImage"]),
        .target(name: "StoreKit"),
        .target(name: "OhThree", dependencies: ["SwiftUI", "CoreImage", "AVFoundation", "StoreKit"]),
        .testTarget(name: "OhThreeTests", dependencies: ["OhThree"]),
        // The camera as it runs on a real iPhone, which the pretend iPhone on a Mac never does.
        .target(name: "OhThreeCamera", dependencies: ["UIKit", "CoreImage", "AVFoundation"]),
        .testTarget(name: "CameraTests", dependencies: ["OhThreeCamera"]),
    ],
    swiftLanguageModes: [.v5]
)
