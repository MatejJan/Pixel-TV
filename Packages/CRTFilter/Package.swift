// swift-tools-version:5.9
import PackageDescription

// Self-contained CRT filter for Pixel TV.
// - CRTFilter: the library the app links against (Metal shader + parameters + presets).
// - crt-render: command line tool that renders the test image (or any image) through every preset to PNG.
// - CRTPreview: small SwiftUI app to tune the filter live against a static test image.
let package = Package(
    name: "CRTFilter",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "CRTFilter", targets: ["CRTFilter"]),
        .executable(name: "crt-render", targets: ["crt-render"]),
        .executable(name: "CRTPreview", targets: ["CRTPreview"]),
    ],
    targets: [
        .target(name: "CRTFilter"),
        .executableTarget(name: "crt-render", dependencies: ["CRTFilter"]),
        .executableTarget(name: "CRTPreview", dependencies: ["CRTFilter"]),
    ]
)
