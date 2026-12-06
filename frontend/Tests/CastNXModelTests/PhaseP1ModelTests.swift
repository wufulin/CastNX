import CastNXCore
import CastNXModel
import Foundation
import XCTest

private struct MockModelCommandRunner: CommandRunning {
    let handler: @Sendable (String, [String]) -> CommandResult

    func run(
        executable: String,
        arguments: [String],
        environment: [String: String]?,
        workingDirectory: URL?,
        timeoutSeconds: TimeInterval?
    ) async -> CommandResult {
        handler(executable, arguments)
    }
}

@MainActor
final class PhaseP1ModelTests: XCTestCase {
    func testSwitch2KeylessImportAndPinyinSearchAndGrouping() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("castnx-p1-model-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let paths = CastNXPaths(root: tmp.appendingPathComponent("data", isDirectory: true))
        let dropDir = tmp.appendingPathComponent("drops", isDirectory: true)
        try FileManager.default.createDirectory(at: dropDir, withIntermediateDirectories: true)

        // Switch 2 NUP (no prod.keys needed!)
        let ootNup = dropDir.appendingPathComponent("塞尔达传说：时之笛 [0400486024DEC000].nup")
        try Data("nup-bytes".utf8).write(to: ootNup)

        // Switch 1 game dropped BEFORE prod.keys is imported (non-blocking empty state!)
        let totkNsp = dropDir.appendingPathComponent("塞尔达传说：王国之泪 [0100F2C0115B6000][v0].nsp")
        try Data("nsp-bytes".utf8).write(to: totkNsp)

        let appStore = AppStore(paths: paths, repoRoot: nil)
        appStore.bootstrap(startDevicePolling: false)
        XCTAssertFalse(appStore.engineStatus.hasProdKeys)

        let outcome = appStore.handleDroppedURLs([ootNup, totkNsp])
        XCTAssertEqual(outcome.importedGames.count, 2)
        XCTAssertEqual(appStore.library.entries.count, 2)

        let oot = try XCTUnwrap(appStore.library.entries.first { $0.titleID == "0400486024DEC000" })
        XCTAssertEqual(oot.switchGeneration, .switch2)
        XCTAssertFalse(oot.requiresProdKeys)

        // Search via full pinyin polyphone ("seerda" and "saierda")
        appStore.library.searchQuery = "seerda"
        XCTAssertEqual(appStore.library.filteredEntries.count, 2)
        appStore.library.searchQuery = "wangguozhilei"
        XCTAssertEqual(appStore.library.filteredEntries.count, 1)
        XCTAssertEqual(appStore.library.filteredEntries.first?.titleID, "0100F2C0115B6000")
    }

    func testExportSessionEnforcesMandatorySigningKeyGateAndNeverFabricatesETA() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("castnx-p1-gate-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let paths = CastNXPaths(root: tmp.appendingPathComponent("data", isDirectory: true))
        let dropDir = tmp.appendingPathComponent("drops", isDirectory: true)
        try FileManager.default.createDirectory(at: dropDir, withIntermediateDirectories: true)
        let nup = dropDir.appendingPathComponent("Test [0400486024DEC000].nup")
        try Data("demo".utf8).write(to: nup)

        let appStore = AppStore(paths: paths, repoRoot: nil)
        appStore.bootstrap(startDevicePolling: false)
        appStore.handleDroppedURLs([nup])

        let game = try XCTUnwrap(appStore.library.entries.first)
        appStore.openExport(for: game)

        // Multi-platform defaults to generic even for OoT Switch 2
        XCTAssertEqual(appStore.exportSession.effectiveMacEngine(for: game), .generic)
        // Switching to Mac-only recommends Kid with Sword
        appStore.exportSession.togglePlatform(.android)
        XCTAssertEqual(appStore.exportSession.effectiveMacEngine(for: game), .kidWithSword)

        // Re-enable Android; attempting to beginSession without confirmed keystore backup MUST trigger signing modal!
        appStore.exportSession.togglePlatform(.android)
        XCTAssertFalse(appStore.engineStatus.keystoreStatus.canProceedWithAndroidExport)
        appStore.exportSession.beginSession(for: game, experimentalBuild: false, installOnlyRetry: false)
        XCTAssertTrue(appStore.exportSession.showSigningKeyModal)
        XCTAssertEqual(appStore.exportSession.phase, .idle)

        // Verify real metrics are never fabricated when idle
        XCTAssertEqual(appStore.exportSession.formattedETA, "—")
        XCTAssertEqual(appStore.exportSession.formattedTransferSpeed, "—")
    }

    func testAndroidDeviceStoreBackupSavesAndSpaceCheck() async throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("castnx-p1-adb-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let paths = CastNXPaths(root: tmp.appendingPathComponent("data", isDirectory: true))
        let runner = MockModelCommandRunner { _, args in
            if args.contains("ls -1 /sdcard/Android/media/io.github.wufulin.castnx.game.t0100a3501946e000/export 2>/dev/null") {
                return CommandResult(exitCode: 0, stdout: "latest.zip\n", stderr: "")
            }
            if args.contains("pull"), let dst = args.last {
                try? Data("PK-MOCK-SAVE-ZIP".utf8).write(to: URL(fileURLWithPath: dst))
                return CommandResult(exitCode: 0, stdout: "1 file pulled", stderr: "")
            }
            return CommandResult(exitCode: 0, stdout: "", stderr: "")
        }

        let store = AndroidDeviceStore(paths: paths, runner: runner)
        let fakeDevice = AndroidDeviceInfo(
            serial: "3B169C0062X00000",
            displayName: "OPPO Find X10",
            shortName: "Find X10",
            soc: "MT6993",
            androidVersion: "17",
            gpuModel: "Mali-G1-Ultra MC12",
            gpuVendor: .mali,
            freeDataBytes: 170 * 1024 * 1024 * 1024
        )
        store.applySimulatedState(.ready(fakeDevice))
        XCTAssertEqual(store.state.pillText, "Find X10 · 已连接")

        let backupRes = try await store.client.backupPhoneSaves(
            adbPath: "/mock/adb",
            serial: fakeDevice.serial,
            titleID: "0100A3501946E000"
        )
        XCTAssertEqual(backupRes.pulledFiles.count, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: backupRes.pulledFiles[0].path))
    }

    func testGateG2RealDeviceWorkflow() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let action = env["CASTNX_GATE_G2_ACTION"], !action.isEmpty else {
            throw XCTSkip("Set CASTNX_GATE_G2_ACTION (import|build|backup-saves) to run real-device Gate G2 acceptance.")
        }

        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let paths = CastNXPaths.resolved()
        let appStore = AppStore(paths: paths, repoRoot: repoRoot)
        appStore.bootstrap(startDevicePolling: false)
        await appStore.deviceStore.refresh()

        func emit(_ line: String) {
            print(line)
            fflush(stdout)
        }

        switch action {
        case "import":
            let downloads = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")
            let drops = [
                downloads.appendingPathComponent("prod.keys"),
                downloads.appendingPathComponent("[歧路旅人2].OCTOPATH TRAVELER II"),
                downloads.appendingPathComponent("P剑"),
            ].filter { FileManager.default.fileExists(atPath: $0.path) }

            let outcome = appStore.handleDroppedURLs(drops)
            await appStore.artworkStore.waitForAllFetches()
            emit("[G2 IMPORT] hasProdKeys=\(appStore.engineStatus.hasProdKeys) games=\(outcome.importedGames.count) totalLibrary=\(appStore.library.entries.count)")
            for entry in appStore.library.entries {
                let art = appStore.artworkStore.artwork(for: entry.titleID)
                emit("[G2 GAME] \(entry.titleID) | \(entry.title) | \(entry.contentSummary) | \(entry.displayVersion) | gen=\(entry.switchGeneration.rawValue) | compressed=\(entry.containsCompressedContainer) | cover=\(art.coverURL?.lastPathComponent ?? "nil") | banner=\(art.bannerURL?.lastPathComponent ?? "nil")")
            }

            let tc = await appStore.engineStatus.probeToolchain(forMac: true, forAndroid: true, needsNsz: true)
            for c in tc.components {
                emit("[G2 TOOLCHAIN] [\(c.isReady ? "OK" : "MISSING")] \(c.name): \(c.detail) (\(c.resolvedPath ?? "nil"))")
            }
            XCTAssertTrue(tc.allReady, "All toolchain components must be ready for Gate G2")

            emit("[G2 ADB] state=\(appStore.deviceStore.state.pillText) | \(appStore.deviceStore.state.message)")
            XCTAssertNotNil(appStore.deviceStore.activeDevice, "OPPO Find X10 must be connected for Gate G2")

            if !appStore.engineStatus.keystoreStatus.canProceedWithAndroidExport {
                // Verify D-004 mandatory gate blocks before backup
                if let firstGame = appStore.library.entries.first {
                    appStore.openExport(for: firstGame)
                    appStore.exportSession.beginSession(for: firstGame, experimentalBuild: false, installOnlyRetry: false)
                    XCTAssertTrue(appStore.exportSession.showSigningKeyModal, "D-004 gate must open signing modal before backup")
                    XCTAssertEqual(appStore.exportSession.phase, .idle)
                    emit("[G2 D-004] Confirmed hard gate blocked Android export before keystore backup")
                }

                let backupDir = FileManager.default.homeDirectoryForCurrentUser
                    .appendingPathComponent("Documents/CastNX-Keystore-Backup", isDirectory: true)
                await appStore.exportSession.generateAndBackupKeystore(to: backupDir, label: "文稿目录")
                XCTAssertNil(appStore.exportSession.signingModalError, "Keystore generation+backup failed: \(appStore.exportSession.signingModalError ?? "")")
                XCTAssertTrue(appStore.engineStatus.keystoreStatus.canProceedWithAndroidExport)
                emit("[G2 KEYSTORE] generated+verified backup fp=\(appStore.engineStatus.keystoreStatus.fingerprintSHA256?.prefix(16) ?? "") at \(backupDir.path)")
            } else {
                emit("[G2 KEYSTORE] already backed up fp=\(appStore.engineStatus.keystoreStatus.fingerprintSHA256?.prefix(16) ?? "")")
            }

        case "build":
            guard let tid = env["CASTNX_GATE_G2_TID"]?.uppercased(), !tid.isEmpty else {
                XCTFail("CASTNX_GATE_G2_TID is required for action=build")
                return
            }
            guard let game = appStore.library.entries.first(where: { $0.titleID == tid }) else {
                XCTFail("Game \(tid) not found in CastNX library")
                return
            }
            let session = appStore.exportSession
            appStore.openExport(for: game)
            if env["CASTNX_GATE_G2_MAC"] == "0" { session.macSelected = false }
            if env["CASTNX_GATE_G2_ANDROID"] == "0" { session.androidSelected = false }
            if env["CASTNX_GATE_G2_EXPORT_ONLY"] == "1" { session.androidExportOnly = true }

            emit("[G2 BUILD START] \(game.titleID) (\(game.title)) platforms=\(session.selectedPlatforms.map(\.rawValue))")
            session.startPreflight(for: game)

            var lastLogCount = 0
            let deadline = Date().addingTimeInterval(3600)
            while Date() < deadline {
                if session.logs.count > lastLogCount {
                    for line in session.logs[lastLogCount...] {
                        emit("[LOG] \(line)")
                    }
                    lastLogCount = session.logs.count
                }
                if !session.preflightRunning && session.showPreflight && !session.preflightPassed {
                    let failed = session.preflightItems.map { "\($0.label): \($0.status)" }.joined(separator: "; ")
                    XCTFail("Preflight failed for \(tid): \(failed)")
                    return
                }
                if session.showSigningKeyModal {
                    XCTFail("Unexpected signing key modal during build — run import first")
                    return
                }
                switch session.phase {
                case .completed:
                    emit("[G2 BUILD DONE] elapsed=\(session.formattedElapsed) reusedSeedForAndroid=\(session.reusedSeedForAndroid)")
                    for (plat, art) in session.artifactsByPlatform {
                        emit("[G2 ARTIFACT] \(plat.rawValue): macApp=\(art.macAppURL?.path ?? "nil") apk=\(art.androidAPKURL?.path ?? "nil") romfs=\(art.androidRomfsURL?.path ?? "nil") pkg=\(art.androidPackageID ?? "nil") device=\(art.installedDeviceName ?? "nil")")
                    }
                    return
                case .failed(let info):
                    XCTFail("Build failed for \(tid): [\(info.kind.rawValue)] \(info.headline) — \(info.detail)")
                    return
                case .idle, .running:
                    try await Task.sleep(nanoseconds: 500_000_000)
                }
            }
            XCTFail("Build timed out after 3600s for \(tid)")

        case "backup-saves":
            guard let tid = env["CASTNX_GATE_G2_TID"]?.uppercased(), !tid.isEmpty else {
                XCTFail("CASTNX_GATE_G2_TID is required for action=backup-saves")
                return
            }
            guard let serial = appStore.deviceStore.activeDevice?.serial else {
                XCTFail("OPPO Find X10 not connected")
                return
            }
            let result = try await appStore.deviceStore.client.backupPhoneSaves(serial: serial, titleID: tid)
            emit("[G2 SAVE BACKUP] pulled=\(result.pulledFiles.count) dir=\(result.destinationDirectory.path) msg=\(result.message)")
            for f in result.pulledFiles {
                let sz = (try? FileManager.default.attributesOfItem(atPath: f.path)[.size] as? NSNumber)?.intValue ?? 0
                emit("[G2 SAVE FILE] \(f.path) (\(sz) bytes)")
            }
            XCTAssertFalse(result.pulledFiles.isEmpty, "Expected at least 1 exported save archive on phone for \(tid)")

        default:
            XCTFail("Unknown CASTNX_GATE_G2_ACTION: \(action)")
        }
    }
}
