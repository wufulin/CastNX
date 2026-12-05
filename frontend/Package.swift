// swift-tools-version: 6.0
import PackageDescription

// Four-layer architecture enforced by CastNXCoreTests and tools/ci_check.py:
//   1. CastNXCore     — Foundation (+ CryptoKit) only; never imports SwiftUI or AppKit
//   2. CastNXModel    — @MainActor stores (CastNXCore only); never imports SwiftUI or AppKit
//   3. CastNXLauncher — Reusable SwiftUI components (CastNXModel, CastNXCore)
//   4. CastNXApp      — macOS executable target (CastNXLauncher, CastNXModel, CastNXCore)
let package = Package(
    name: "CastNX",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "CastNXCore", targets: ["CastNXCore"]),
        .library(name: "CastNXModel", targets: ["CastNXModel"]),
        .library(name: "CastNXLauncher", targets: ["CastNXLauncher"]),
        .executable(name: "CastNXApp", targets: ["CastNXApp"]),
    ],
    targets: [
        .target(
            name: "CastNXCore",
            path: "Sources/CastNXCore"
        ),
        .target(
            name: "CastNXModel",
            dependencies: ["CastNXCore"],
            path: "Sources/CastNXModel"
        ),
        .target(
            name: "CastNXLauncher",
            dependencies: ["CastNXModel", "CastNXCore"],
            path: "Sources/CastNXLauncher",
            resources: [
                .process("Resources"),
            ]
        ),
        .executableTarget(
            name: "CastNXApp",
            dependencies: ["CastNXLauncher", "CastNXModel", "CastNXCore"],
            path: "Sources/CastNXApp"
        ),
        .testTarget(
            name: "CastNXCoreTests",
            dependencies: ["CastNXCore"],
            path: "Tests/CastNXCoreTests"
        ),
        .testTarget(
            name: "CastNXModelTests",
            dependencies: ["CastNXModel", "CastNXCore"],
            path: "Tests/CastNXModelTests"
        ),
        .testTarget(
            name: "CastNXLauncherTests",
            dependencies: ["CastNXLauncher", "CastNXModel", "CastNXCore"],
            path: "Tests/CastNXLauncherTests"
        ),
    ]
)
