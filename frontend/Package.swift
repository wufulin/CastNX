// swift-tools-version: 6.0
import PackageDescription

// Four-layer architecture enforced by KartoCoreTests and tools/ci_check.py:
//   1. KartoCore     — Foundation (+ CryptoKit) only; never imports SwiftUI or AppKit
//   2. KartoModel    — @MainActor stores (KartoCore only); never imports SwiftUI or AppKit
//   3. KartoLauncher — Reusable SwiftUI components (KartoModel, KartoCore)
//   4. KartoApp      — macOS executable target (KartoLauncher, KartoModel, KartoCore)
let package = Package(
    name: "Karto",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "KartoCore", targets: ["KartoCore"]),
        .library(name: "KartoModel", targets: ["KartoModel"]),
        .library(name: "KartoLauncher", targets: ["KartoLauncher"]),
        .executable(name: "KartoApp", targets: ["KartoApp"]),
    ],
    targets: [
        .target(
            name: "KartoCore",
            path: "Sources/KartoCore"
        ),
        .target(
            name: "KartoModel",
            dependencies: ["KartoCore"],
            path: "Sources/KartoModel"
        ),
        .target(
            name: "KartoLauncher",
            dependencies: ["KartoModel", "KartoCore"],
            path: "Sources/KartoLauncher",
            resources: [
                .process("Resources"),
            ]
        ),
        .executableTarget(
            name: "KartoApp",
            dependencies: ["KartoLauncher", "KartoModel", "KartoCore"],
            path: "Sources/KartoApp"
        ),
        .testTarget(
            name: "KartoCoreTests",
            dependencies: ["KartoCore"],
            path: "Tests/KartoCoreTests"
        ),
        .testTarget(
            name: "KartoModelTests",
            dependencies: ["KartoModel", "KartoCore"],
            path: "Tests/KartoModelTests"
        ),
        .testTarget(
            name: "KartoLauncherTests",
            dependencies: ["KartoLauncher", "KartoModel", "KartoCore"],
            path: "Tests/KartoLauncherTests"
        ),
    ]
)
