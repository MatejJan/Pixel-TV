// swift-tools-version:5.9
import PackageDescription

// Self-contained module for drawing the capture picture inside an 80s TV background
// and for the fullscreen mode. The main app links the `TVFrame` library; `TVFrameDemo`
// is a small app that shows a test pattern so the frame can be tried on its own.
let package = Package(
    name: "TVFrame",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "TVFrame", targets: ["TVFrame"]),
        .executable(name: "TVFrameDemo", targets: ["TVFrameDemo"]),
    ],
    targets: [
        .target(
            name: "TVFrame",
            resources: [.copy("Resources/Backgrounds")]
        ),
        .executableTarget(name: "TVFrameDemo", dependencies: ["TVFrame"]),
        .testTarget(name: "TVFrameTests", dependencies: ["TVFrame"]),
    ]
)
