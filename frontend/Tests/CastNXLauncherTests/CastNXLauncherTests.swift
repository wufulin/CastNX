import AppKit
import CastNXCore
import CastNXLauncher
import CastNXModel
import SwiftUI
import XCTest

final class CastNXLauncherTests: XCTestCase {
    func testBundledManropeFontLoadsFromModuleBundle() {
        XCTAssertTrue(
            CastNXTypography.isBundledManropeLoaded,
            "Bundled Manrope-Variable.ttf (SIL OFL 1.1) must load cleanly from CastNXLauncher Bundle.module"
        )
        XCTAssertNotNil(CastNXTypography.ctFont(size: 16, weight: .bold))
        XCTAssertNotNil(CastNXTypography.ctFont(size: 34, weight: .heavy))
    }

    func testBundledBrandLogoAndDockIconLoad() {
        XCTAssertNotNil(CastNXBrandAssets.topBarLogoImage, "CastNXLogo.png must load from Bundle.module")
        XCTAssertNotNil(CastNXBrandAssets.dockIconImage, "CastNXDockIcon.png must load from Bundle.module")
    }

    func testThemeMetricsMatchDesignTokens() {
        XCTAssertEqual(CastNXTheme.Metrics.defaultWindowWidth, CGFloat(DesignTokens.Window.defaultWidth))
        XCTAssertEqual(CastNXTheme.Metrics.defaultWindowHeight, CGFloat(DesignTokens.Window.defaultHeight))
        XCTAssertEqual(CastNXTheme.Metrics.minWindowWidth, CGFloat(DesignTokens.Window.minWidth))
        XCTAssertEqual(CastNXTheme.Metrics.minWindowHeight, CGFloat(DesignTokens.Window.minHeight))
        XCTAssertEqual(CastNXTheme.Metrics.modalWidth, 560)
        XCTAssertEqual(CastNXTheme.Radii.window, 26)
    }

    func testS2ArmPortedFilesPreserveApacheLicenseHeader() throws {
        let launcherDir = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/CastNXLauncher", isDirectory: true)

        let portedFiles = [
            "CastNXTheme.swift",
            "LauncherTypography.swift",
            "CastNXBrandAssets.swift",
            "UnifiedTitlebarChrome.swift",
            "HomeBackdropView.swift",
            "HomeView.swift",
            "ExportView.swift",
            "ExportSessionView.swift",
            "SessionPlatformCardView.swift",
        ]
        for name in portedFiles {
            let text = try String(contentsOf: launcherDir.appendingPathComponent(name), encoding: .utf8)
            XCTAssertTrue(text.contains("SPDX-License-Identifier: Apache-2.0"), "\(name) must keep Apache-2.0 header")
            XCTAssertTrue(text.contains("Modified for CastNX"), "\(name) must document CastNX modifications")
        }
    }

    @MainActor
    func testVisualWalkthroughScreenshotCapture() async throws {
        guard let outDirPath = ProcessInfo.processInfo.environment["CASTNX_CAPTURE_SCREENS_DIR"],
              !outDirPath.isEmpty else {
            throw XCTSkip("Set CASTNX_CAPTURE_SCREENS_DIR to render CastNX UI walkthrough snapshots.")
        }
        let outDir = URL(fileURLWithPath: outDirPath, isDirectory: true)
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("castnx-visual-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let paths = CastNXPaths(root: tmp)
        let store = AppStore(paths: paths, repoRoot: repoRoot)
        store.bootstrap(startDevicePolling: false)
        await store.deviceStore.refresh()

        let size = NSSize(width: 1200, height: 750)
        let window = NSWindow(
            contentRect: NSRect(origin: NSPoint(x: 80, y: 80), size: size),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = NSColor(srgbRed: 0.043, green: 0.051, blue: 0.071, alpha: 1.0)
        let hosting = NSHostingView(rootView: CastNXRootView(store: store).frame(width: size.width, height: size.height))
        hosting.frame = NSRect(origin: .zero, size: size)
        window.contentView = hosting
        window.orderFront(nil)
        defer { window.close() }

        func pumpAndSnapshot(_ name: String) async throws {
            try await Task.sleep(nanoseconds: 380_000_000)
            hosting.layoutSubtreeIfNeeded()
            let dest = outDir.appendingPathComponent(name)

            // Prefer real WindowServer compositing so macOS 26 Tahoe corners, unified titlebar
            // chrome, and Metal-backed frosted ScrollViews render identically to live usage.
            let wid = window.windowNumber
            if wid > 0 {
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
                proc.arguments = ["-x", "-o", "-l", String(wid), dest.path]
                if (try? proc.run()) != nil {
                    proc.waitUntilExit()
                    if proc.terminationStatus == 0,
                       let attrs = try? FileManager.default.attributesOfItem(atPath: dest.path),
                       let size = attrs[.size] as? NSNumber, size.intValue > 1024 {
                        return
                    }
                }
            }

            guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else {
                XCTFail("Failed to allocate bitmap rep for \(name)")
                return
            }
            hosting.cacheDisplay(in: hosting.bounds, to: rep)
            guard let png = rep.representation(using: .png, properties: [:]) else {
                XCTFail("Failed to encode PNG for \(name)")
                return
            }
            try png.write(to: dest)
        }

        // 1. Home Empty State (with live Find X10 status in top bar)
        try await pumpAndSnapshot("01-home-empty.png")

        // 2. Import real local games + prod.keys if present (plus Switch 2 & TOTK & Dread demos)
        let downloads = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")
        var dropList: [URL] = []
        for name in ["prod.keys", "[歧路旅人2].OCTOPATH TRAVELER II", "P剑"] {
            let candidate = downloads.appendingPathComponent(name)
            if FileManager.default.fileExists(atPath: candidate.path) {
                dropList.append(candidate)
            }
        }
        let s2Demo = tmp.appendingPathComponent("塞尔达传说：时之笛 [0400486024DEC000].nup")
        try Data("demo".utf8).write(to: s2Demo)
        dropList.append(s2Demo)
        let totkDemo = tmp.appendingPathComponent("塞尔达传说：王国之泪 [0100F2C0115B6000][v1.2.1].nsp")
        try Data("demo".utf8).write(to: totkDemo)
        dropList.append(totkDemo)
        let dreadDemo = tmp.appendingPathComponent("密特罗德 生存恐惧 [010093801237C000][v2.1.0].nsp")
        try Data("demo".utf8).write(to: dreadDemo)
        dropList.append(dreadDemo)

        store.handleDroppedURLs(dropList)
        store.toastMessage = nil
        await store.artworkStore.waitForAllFetches()
        if let ot2 = store.library.entries.first(where: { $0.titleID == "0100A3501946E000" }) {
            store.selectedGameID = ot2.titleID
        }
        try await pumpAndSnapshot("02-home-populated.png")

        // 3. Export Page with expanded Engine Drawer on Metroid Dread + standalone MNG selected (shows save-interop warning!)
        if let dread = store.library.entries.first(where: { $0.titleID == "010093801237C000" }) {
            store.openExport(for: dread)
            store.exportSession.drawerExpanded = true
            store.exportSession.macEngineOverride = .macNativeGames
        }
        try await pumpAndSnapshot("03-export-drawer-warn.png")

        // 4. Export Page + Signing Key Modal (choose step -> generateBackup step -> import step)
        store.exportSession.openSigningKeyModal()
        try await pumpAndSnapshot("04-signing-modal-choose.png")
        store.exportSession.signingModalStep = .generateBackup
        try await pumpAndSnapshot("05-signing-modal-backup.png")
        store.exportSession.signingModalStep = .importExisting
        try await pumpAndSnapshot("06-signing-modal-import.png")
        store.exportSession.closeSigningKeyModal()

        // 5. Export Page + Live Preflight Overlay on OCTOPATH TRAVELER II
        if let ot2 = store.library.entries.first(where: { $0.titleID == "0100A3501946E000" }) {
            store.openExport(for: ot2)
            store.exportSession.drawerExpanded = false
            store.exportSession.startPreflight(for: ot2)
            try await Task.sleep(nanoseconds: 1_800_000_000)
            try await pumpAndSnapshot("07-preflight.png")
        }

        // 6. Export Session View snapshots (running, failed recovery, completed delivery)
        if let ot2 = store.library.entries.first(where: { $0.titleID == "0100A3501946E000" }) {
            store.activeScreen = .session
            store.exportSession.applySimulatedSession(
                game: ot2,
                phase: .running,
                platforms: [.macOS, .android],
                currentPlatform: .android,
                milestones: [
                    .macOS: [
                        .checkProfileAndExtract: .completed(detail: "完成"),
                        .rewriteGameCode: .completed(detail: "完成"),
                        .translateShaders: .completed(detail: "完成"),
                        .linkAndPackage: .completed(detail: "完成"),
                    ],
                    .android: [
                        .checkProfileAndExtract: .completed(detail: "已复用"),
                        .rewriteGameCode: .completed(detail: "完成"),
                        .translateShaders: .completed(detail: "13,980 / 13,980"),
                        .linkAndPackage: .completed(detail: "完成"),
                        .installAndPushData: .running(detail: "推送 .romfs 37.7 MiB/s", fraction: 0.62),
                    ],
                ],
                artifacts: [
                    .macOS: ExportPlatformArtifacts(platform: .macOS, macAppURL: tmp.appendingPathComponent("exports/mac/OCTOPATH TRAVELER II.app")),
                ],
                reusedSeedForAndroid: true,
                elapsedSeconds: 214,
                transferSpeedMiBPerSec: 37.7,
                logs: ["[preflight] 全部通过", "[macOS] ✓ 出包完成", "[android] ① 检查 Profile 与解包：已复用 build-seeds/0100A3501946E000", "[android] ⑤ 推送 .romfs 37.7 MiB/s"]
            )
            try await pumpAndSnapshot("08-session-running.png")

            let failure = ExportFailureInfo(
                kind: .installDeniedByUser,
                platform: .android,
                milestone: .installAndPushData,
                headline: "安装未在手机端确认（或已超时取消）",
                detail: "请解锁手机，点击「重新安装」后在 ColorOS 安装页点击「继续安装」"
            )
            store.exportSession.applySimulatedSession(
                game: ot2,
                phase: .failed(failure),
                platforms: [.macOS, .android],
                currentPlatform: .android,
                milestones: [
                    .macOS: [
                        .checkProfileAndExtract: .completed(detail: "完成"),
                        .rewriteGameCode: .completed(detail: "完成"),
                        .translateShaders: .completed(detail: "完成"),
                        .linkAndPackage: .completed(detail: "完成"),
                    ],
                    .android: [
                        .checkProfileAndExtract: .completed(detail: "已复用"),
                        .rewriteGameCode: .completed(detail: "完成"),
                        .translateShaders: .completed(detail: "完成"),
                        .linkAndPackage: .completed(detail: "完成"),
                        .installAndPushData: .failed(reason: failure.headline),
                    ],
                ],
                artifacts: [
                    .macOS: ExportPlatformArtifacts(platform: .macOS, macAppURL: tmp.appendingPathComponent("exports/mac/OCTOPATH TRAVELER II.app")),
                ],
                reusedSeedForAndroid: true,
                elapsedSeconds: 264,
                logs: ["[android] ✕ Failure [-99] confirmation timed out"]
            )
            try await pumpAndSnapshot("09-session-failed.png")

            store.exportSession.applySimulatedSession(
                game: ot2,
                phase: .completed,
                platforms: [.macOS, .android],
                currentPlatform: nil,
                milestones: [:],
                artifacts: [
                    .macOS: ExportPlatformArtifacts(platform: .macOS, macAppURL: tmp.appendingPathComponent("exports/mac/OCTOPATH TRAVELER II.app")),
                    .android: ExportPlatformArtifacts(
                        platform: .android,
                        androidAPKURL: tmp.appendingPathComponent("exports/android/0100A3501946E000/OCTOPATH TRAVELER II.apk"),
                        androidRomfsURL: tmp.appendingPathComponent("exports/android/0100A3501946E000/OCTOPATH TRAVELER II.romfs"),
                        androidPackageID: "io.github.wufulin.castnx.game.t0100a3501946e000",
                        installedDeviceName: "OPPO Find X10"
                    ),
                ],
                reusedSeedForAndroid: true,
                elapsedSeconds: 412,
                logs: ["[done] 全部目标平台已完成"]
            )
            try await pumpAndSnapshot("10-session-completed.png")
        }
    }
}
