// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "NotchNook",
    platforms: [.macOS(.v14)],
    targets: [
        // Pure logic (geometry, playback maths, gestures). No AppKit, so it is easy to test.
        .target(name: "NotchNookCore", path: "Sources/NotchNookCore"),
        // The app itself: panel, SwiftUI views, Spotify bridge.
        .executableTarget(
            name: "NotchNook",
            dependencies: ["NotchNookCore"],
            path: "Sources/NotchNook"
        ),
        .testTarget(
            name: "NotchNookCoreTests",
            dependencies: ["NotchNookCore"],
            path: "Tests/NotchNookCoreTests"
        ),
    ]
)
