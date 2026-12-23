// swift-tools-version:5.9
// Runs the platform-independent logic tests without Xcode: `swift test`
import PackageDescription

let package = Package(
    name: "BrushStreakCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    targets: [
        .target(name: "BrushStreakCore", path: "Core"),
        .testTarget(name: "CoreTests", dependencies: ["BrushStreakCore"], path: "BrushStreakTests", exclude: ["StoreTests.swift"]),
    ]
)
