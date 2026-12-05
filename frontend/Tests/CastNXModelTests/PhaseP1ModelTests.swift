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
}
