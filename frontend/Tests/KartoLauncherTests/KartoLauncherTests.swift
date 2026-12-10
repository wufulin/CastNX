import AppKit
import KartoCore
import KartoLauncher
import KartoModel
import SwiftUI
import XCTest

final class KartoLauncherTests: XCTestCase {
    func testBundledManropeFontLoadsFromModuleBundle() {
        XCTAssertTrue(
            KartoTypography.isBundledManropeLoaded,
            "Bundled Manrope-Variable.ttf (SIL OFL 1.1) must load cleanly from KartoLauncher Bundle.module"
        )
        XCTAssertNotNil(KartoTypography.ctFont(size: 16, weight: .bold))
        XCTAssertNotNil(KartoTypography.ctFont(size: 34, weight: .heavy))
    }

    func testBundledBrandLogoAndDockIconLoad() {
        XCTAssertNotNil(KartoBrandAssets.topBarLogoImage, "KartoLogo.png must load from KartoLauncherResources.bundle")
        XCTAssertNotNil(KartoBrandAssets.dockIconImage, "KartoDockIcon.png must load from KartoLauncherResources.bundle")
    }

    func testResourceBundleResolvesFromMacOSAppContentsResources() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("karto-bundle-lookup-\(UUID().uuidString)", isDirectory: true)
        let resourcesDir = tmp.appendingPathComponent("Karto.app/Contents/Resources", isDirectory: true)
        let fakeBundle = resourcesDir.appendingPathComponent(KartoLauncherResources.bundleName, isDirectory: true)
        try FileManager.default.createDirectory(at: fakeBundle, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        try Data("ok".utf8).write(to: fakeBundle.appendingPathComponent("marker.txt"))

        let resolved = KartoLauncherResources.resolveResourceBundle(searchRoots: [
            tmp.appendingPathComponent("Karto.app", isDirectory: true),
            resourcesDir,
        ])
        XCTAssertEqual(resolved?.bundleURL.standardizedFileURL, fakeBundle.standardizedFileURL)
    }

    func testThemeMetricsMatchDesignTokens() {
        XCTAssertEqual(KartoTheme.Metrics.defaultWindowWidth, CGFloat(DesignTokens.Window.defaultWidth))
        XCTAssertEqual(KartoTheme.Metrics.defaultWindowHeight, CGFloat(DesignTokens.Window.defaultHeight))
        XCTAssertEqual(KartoTheme.Metrics.minWindowWidth, CGFloat(DesignTokens.Window.minWidth))
        XCTAssertEqual(KartoTheme.Metrics.minWindowHeight, CGFloat(DesignTokens.Window.minHeight))
        XCTAssertEqual(KartoTheme.Metrics.modalWidth, 560)
        XCTAssertEqual(KartoTheme.Radii.window, 26)
    }

    func testLauncherSourcesArePureMITWithoutS2ArmOrApacheHeaders() throws {
        let sourcesDir = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources", isDirectory: true)

        let enumerator = try XCTUnwrap(
            FileManager.default.enumerator(at: sourcesDir, includingPropertiesForKeys: nil)
        )
        var inspectedCount = 0
        for case let fileURL as URL in enumerator where fileURL.pathExtension == "swift" {
            inspectedCount += 1
            let text = try String(contentsOf: fileURL, encoding: .utf8)
            XCTAssertFalse(
                text.localizedCaseInsensitiveContains("Apache-2.0"),
                "\(fileURL.lastPathComponent) must not contain Apache-2.0 headers after clean-room MIT rewrite"
            )
            XCTAssertFalse(
                text.localizedCaseInsensitiveContains("S2Arm"),
                "\(fileURL.lastPathComponent) must not carry S2Arm copyright or ported-code attributions"
            )
        }
        XCTAssertGreaterThan(inspectedCount, 20, "Expected to audit all Swift source files under frontend/Sources")
    }

    @MainActor
    func testVisualWalkthroughScreenshotCapture() async throws {
        guard let outDirPath = ProcessInfo.processInfo.environment["KARTO_CAPTURE_SCREENS_DIR"],
              !outDirPath.isEmpty else {
            throw XCTSkip("Set KARTO_CAPTURE_SCREENS_DIR to render Karto UI walkthrough snapshots.")
        }
        let outDir = URL(fileURLWithPath: outDirPath, isDirectory: true)
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("karto-visual-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let paths = KartoPaths(root: tmp)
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
        window.isReleasedWhenClosed = false
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = NSColor(srgbRed: 0.043, green: 0.051, blue: 0.071, alpha: 1.0)
        let hosting = NSHostingView(rootView: KartoRootView(store: store).frame(width: size.width, height: size.height))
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
                        androidPackageID: "app.karto.game.t0100a3501946e000",
                        installedDeviceName: "OPPO Find X10"
                    ),
                ],
                reusedSeedForAndroid: true,
                elapsedSeconds: 412,
                logs: ["[done] 全部目标平台已完成"]
            )
            try await pumpAndSnapshot("10-session-completed.png")

            // 7. Phase P2.2 Save Center & Free Space (per-game locked saves + global overview)
            func captureSheet<V: View>(_ view: V, size sheetSize: NSSize, filename: String) async throws {
                let sw = NSWindow(
                    contentRect: NSRect(origin: NSPoint(x: 160, y: 120), size: sheetSize),
                    styleMask: [.titled, .closable, .fullSizeContentView],
                    backing: .buffered,
                    defer: false
                )
                sw.isReleasedWhenClosed = false
                sw.titleVisibility = .hidden
                sw.titlebarAppearsTransparent = true
                sw.appearance = NSAppearance(named: .darkAqua)
                sw.backgroundColor = NSColor(srgbRed: 0.06, green: 0.07, blue: 0.10, alpha: 1.0)
                let sh = NSHostingView(rootView: view)
                sh.frame = NSRect(origin: .zero, size: sheetSize)
                sw.contentView = sh
                sw.orderFront(nil)
                defer { sw.close() }
                try await Task.sleep(nanoseconds: 450_000_000)
                sh.layoutSubtreeIfNeeded()
                let dest = outDir.appendingPathComponent(filename)
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
                proc.arguments = ["-x", "-o", "-l", String(sw.windowNumber), dest.path]
                if (try? proc.run()) != nil {
                    proc.waitUntilExit()
                    if proc.terminationStatus == 0,
                       let attrs = try? FileManager.default.attributesOfItem(atPath: dest.path),
                       let sz = attrs[.size] as? NSNumber, sz.intValue > 1024 {
                        return
                    }
                }
                if let rep = sh.bitmapImageRepForCachingDisplay(in: sh.bounds) {
                    sh.cacheDisplay(in: sh.bounds, to: rep)
                    if let png = rep.representation(using: .png, properties: [:]) {
                        try png.write(to: dest)
                    }
                }
            }

            let saveDir = try paths.macAccountSaveDirectory(for: ot2.titleID)
            try FileManager.default.createDirectory(at: saveDir, withIntermediateDirectories: true)
            try Data(repeating: 0x41, count: 65536).write(to: saveDir.appendingPathComponent("MJSaveData1"))
            let workDir = tmp.appendingPathComponent("build-work/\(ot2.titleID)", isDirectory: true)
            try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)
            try Data(repeating: 0x42, count: 262_144).write(to: workDir.appendingPathComponent("shaders.bin"))
            let androidDir = try paths.androidExportDirectory(for: ot2.titleID)
            try FileManager.default.createDirectory(at: androidDir, withIntermediateDirectories: true)
            try Data(repeating: 0x43, count: 524_288).write(to: androidDir.appendingPathComponent("OCTOPATH TRAVELER II.apk"))

            store.openSaveCenter(for: ot2)
            await store.saveCenter.refresh()
            _ = await store.saveCenter.createLocalMacSnapshot()
            try await captureSheet(
                SaveCenterView(game: ot2, appStore: store),
                size: NSSize(width: 720, height: 610),
                filename: "11-save-center.png"
            )
            store.closeSaveCenter()

            store.openFreeSpace(for: ot2, overview: false)
            store.storageStore.toggleSelection(.buildWork)
            try await captureSheet(
                FreeSpaceView(appStore: store, gameID: ot2.titleID, startsInOverview: false),
                size: NSSize(width: 700, height: 680),
                filename: "12-free-space-game.png"
            )

            store.storageStore.loadOverview()
            try await captureSheet(
                FreeSpaceView(appStore: store, gameID: ot2.titleID, startsInOverview: true),
                size: NSSize(width: 700, height: 680),
                filename: "13-free-space-overview.png"
            )
            store.closeFreeSpace()

            // 8. Phase I1 iOS 26+ Shared Shell Export Page & Completion Delivery Card
            let samplePhone = AppleDeviceInfo(
                id: "11111111-2222-3333-4444-555555555555",
                udid: "00008120-0011223344556677",
                name: "Test iPhone",
                modelName: "iPhone 15",
                productType: "iPhone15,4",
                osVersion: "27.2.1",
                transport: .wifi,
                developerModeEnabled: true,
                isPaired: true
            )
            let sampleTeam = AppleSigningTeam(
                id: "TEAM123456",
                displayName: "Karto Team",
                identityName: "Apple Development: user@example.com (CERT000001)",
                supportsIncreasedMemory: true
            )
            store.appleDeviceStore.applySimulatedState(state: .ready([samplePhone]), signingTeams: [sampleTeam])
            store.openExport(for: ot2)
            store.exportSession.macSelected = false
            store.exportSession.androidSelected = false
            store.exportSession.iosSelected = true
            store.exportSession.drawerExpanded = true
            try await pumpAndSnapshot("14-export-ios-shell.png")

            store.activeScreen = .session
            store.exportSession.applySimulatedSession(
                game: ot2,
                phase: .completed,
                platforms: [.macOS, .iOS],
                currentPlatform: nil,
                milestones: [:],
                artifacts: [
                    .macOS: ExportPlatformArtifacts(platform: .macOS, macAppURL: tmp.appendingPathComponent("exports/mac/OCTOPATH TRAVELER II.app")),
                    .iOS: ExportPlatformArtifacts(
                        platform: .iOS,
                        iosFrameworkURL: paths.iosShellFrameworksDirectory.appendingPathComponent("DmGame0100A3501946E000.framework"),
                        iosRomfsImageURL: paths.iosShellImagesDirectory.appendingPathComponent("0100A3501946E000/romfs.img"),
                        iosShellBundleID: BrandConfig.iosShellBundleID,
                        installedDeviceName: "iPhone 15（Test iPhone）"
                    ),
                ],
                elapsedSeconds: 318,
                logs: ["[iOS] ✓ Karto 共享壳安装成功", "[iOS] ✓ romfs.img + DMMSLTR1 推送完成"]
            )
            try await pumpAndSnapshot("15-session-ios-completed.png")
        }
    }
}
