// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "Trace",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Trace", targets: ["Trace"]),
    ],
    targets: [
        // Pure logic: no camera, no UI. Everything here is unit-tested.
        .target(name: "TraceCore"),

        // The macOS app: menu bar, camera, Apple Vision, debug window.
        // Swift 5 language mode: AVFoundation/Vision callbacks are not yet Sendable-clean.
        .executableTarget(
            name: "Trace",
            dependencies: ["TraceCore"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),

        .testTarget(name: "TraceCoreTests", dependencies: ["TraceCore"],
            exclude: ["Fixtures"]),
    ]
)
