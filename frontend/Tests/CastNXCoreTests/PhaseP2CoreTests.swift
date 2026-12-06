import CastNXCore
import Foundation
import XCTest

final class PhaseP2CoreTests: XCTestCase {
    private struct MockRunner: CommandRunning {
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

    func testToolchainProbeReportsJdkFreeReadyWhenDexTemplateExists() async throws {
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent("castnx-p2-probe-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmp) }

        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()

        let probe = ToolchainProbe(paths: CastNXPaths(root: tmp), repoRoot: repoRoot)
        XCTAssertNotNil(probe.findDexTemplate(), "Repo must include tools/dex_template/classes.dex")
        if fm.fileExists(atPath: repoRoot.appendingPathComponent("engine/dm/android/tools/mkapk.py").path) {
            XCTAssertTrue(probe.hasJdkFreePacker(), "Synced engine must include mkapk.py and apksign.py")
            let report = await probe.probe(forMac: false, forAndroid: true)
            let jdkFreeRow = report.components.first { $0.name == "免 JDK 精简打包" }
            XCTAssertNotNil(jdkFreeRow)
            XCTAssertEqual(jdkFreeRow?.isReady, true)
            XCTAssertNil(report.components.first { $0.name == "OpenJDK 21" }, "OpenJDK 21 must not be required when DEX template is active")
            XCTAssertNotNil(report.resolved.dexTemplatePath)
        }
    }

    func testKeystoreManagerGeneratesPkcs12WithoutKeytoolUsingOpenSSL() async throws {
        guard KeystoreManager.findOpenSSL() != nil else {
            throw XCTSkip("System openssl not available")
        }
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent("castnx-p2-openssl-ks-\(UUID().uuidString)", isDirectory: true)
        let backupDir = tmp.appendingPathComponent("backup", isDirectory: true)
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmp) }

        let mgr = KeystoreManager(paths: CastNXPaths(root: tmp))
        // Do NOT pass keytoolPath: uses JDK-free OpenSSL path directly.
        let status = try await mgr.generateAndBackup(to: backupDir, locationLabel: "测试备份目录", keytoolPath: nil)
        XCTAssertNotNil(status.backupConfirmedAt)
        XCTAssertTrue(status.keystoreExists)
        XCTAssertTrue(fm.fileExists(atPath: mgr.paths.defaultKeystoreFile.path))
        XCTAssertTrue(fm.fileExists(atPath: backupDir.appendingPathComponent(BrandConfig.keystoreFilename).path))
        XCTAssertEqual(status.fingerprintSHA256?.count, 64)
    }

    func testSaveVaultBidirectionalExportInspectPushAndSafeRestore() async throws {
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent("castnx-p2-saves-\(UUID().uuidString)", isDirectory: true)
        let dataRoot = tmp.appendingPathComponent("CastNX", isDirectory: true)
        let paths = CastNXPaths(root: dataRoot)
        try paths.ensureBaseDirectories()
        defer { try? fm.removeItem(at: tmp) }

        let tid = "0100A3501946E000"
        let saveDir = try paths.saveDirectory(for: tid)
        try fm.createDirectory(at: saveDir, withIntermediateDirectories: true)
        try Data("SLOT1_V1".utf8).write(to: saveDir.appendingPathComponent("MJSaveData1"))
        try Data("SYS_V1".utf8).write(to: saveDir.appendingPathComponent("MJSystemData"))

        // 1. Export real Mac save into a CastNX/DroidPlay-compatible ZIP archive (`saves/<TID>/...`)
        let realVault = SaveVaultManager(paths: paths)
        let exportedZip = tmp.appendingPathComponent("ot2-mac-backup.zip")
        _ = try await realVault.exportMacSaveArchive(titleID: tid, gameTitle: "OCTOPATH TRAVELER II", to: exportedZip)
        XCTAssertTrue(fm.fileExists(atPath: exportedZip.path))

        // 2. Inspect archive preview
        let preview = try await realVault.inspectArchive(at: exportedZip, expectedTitleID: tid)
        XCTAssertEqual(preview.detectedTitleID, tid)
        XCTAssertTrue(preview.titleIDMatchesTarget)
        XCTAssertEqual(preview.saveFileCount, 2)
        XCTAssertTrue(preview.sampleEntries.contains { $0.contains("MJSaveData1") })

        // 3. Mutate Mac save to SLOT2, then restore exportedZip -> must auto-create pre-restore-*.zip AND restore SLOT1_V1!
        try Data("SLOT2_MODIFIED".utf8).write(to: saveDir.appendingPathComponent("MJSaveData1"))
        let phoneBackupDir = saveDir.appendingPathComponent("phone-backups", isDirectory: true)
        try fm.createDirectory(at: phoneBackupDir, withIntermediateDirectories: true)
        let phoneSnap = phoneBackupDir.appendingPathComponent("keep-phone-snap.zip")
        try Data("phone".utf8).write(to: phoneSnap)

        let restoreReport = try await realVault.restoreArchiveToMac(
            archiveURL: exportedZip,
            titleID: tid,
            gameTitle: "OCTOPATH TRAVELER II"
        )
        XCTAssertEqual(restoreReport.restoredFileCount, 2)
        XCTAssertNotNil(restoreReport.preRestoreBackupURL, "Must auto-backup existing Mac save before overwrite")
        XCTAssertTrue(fm.fileExists(atPath: restoreReport.preRestoreBackupURL!.path))
        XCTAssertTrue(fm.fileExists(atPath: phoneSnap.path), "phone-backups/ must NEVER be wiped during restore")
        let restoredContent = try String(contentsOf: saveDir.appendingPathComponent("MJSaveData1"), encoding: .utf8)
        XCTAssertEqual(restoredContent, "SLOT1_V1")

        // 4. Verified push to phone via mocked ADB (ensures stale import/*.zip cleared & SHA-256 verified)
        final class PushCapture: @unchecked Sendable {
            var commands: [[String]] = []
            var pushedLocalPath: String?
        }
        let capture = PushCapture()
        let mockAdbRunner = MockRunner { exe, args in
            if exe.hasSuffix("zip") || exe.hasSuffix("unzip") {
                return CommandResult(exitCode: 0, stdout: "", stderr: "")
            }
            capture.commands.append(args)
            if args.contains("push"), args.count >= 4 {
                capture.pushedLocalPath = args[3]
            }
            if args.last?.contains("sha256sum") == true {
                return CommandResult(exitCode: 0, stdout: "", stderr: "")
            }
            return CommandResult(exitCode: 0, stdout: "", stderr: "")
        }
        let pushVault = SaveVaultManager(paths: paths, runner: mockAdbRunner)
        let transfer = try await pushVault.pushArchiveToPhone(
            archiveURL: exportedZip,
            titleID: tid,
            serial: "FINDX10",
            adbPath: "/usr/bin/true"
        )
        XCTAssertTrue(transfer.remotePath.hasPrefix("/sdcard/Android/media/io.github.wufulin.castnx.game.t0100a3501946e000/import/"))
        XCTAssertTrue(capture.commands.contains { $0.last?.contains("rm -f") == true }, "Must clear stale zips before pushing new import archive")
        XCTAssertEqual(capture.pushedLocalPath, exportedZip.path)
    }

    func testStorageManagerLocksSavesAndSafelyFreesOnlySelectedDeletables() throws {
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent("castnx-p2-storage-\(UUID().uuidString)", isDirectory: true)
        let dataRoot = tmp.appendingPathComponent("CastNX", isDirectory: true)
        let paths = CastNXPaths(root: dataRoot)
        try paths.ensureBaseDirectories()
        defer { try? fm.removeItem(at: tmp) }

        let tid = "0100A3501946E000"
        let buildWork = dataRoot.appendingPathComponent("build-work/\(tid)", isDirectory: true)
        let seedDir = try paths.buildSeedDirectory(for: tid)
        let macApp = paths.macExportsDirectory.appendingPathComponent("OCTOPATH.app", isDirectory: true)
        let androidDir = try paths.androidExportDirectory(for: tid)
        let saveDir = try paths.saveDirectory(for: tid)
        let externalSource = tmp.appendingPathComponent("external-source/game.nsp")

        for dir in [buildWork, seedDir, macApp, androidDir, saveDir, externalSource.deletingLastPathComponent()] {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        try Data(repeating: 0x11, count: 65536).write(to: buildWork.appendingPathComponent("shader.cache"))
        try Data(repeating: 0x22, count: 65536).write(to: seedDir.appendingPathComponent("RomFS.img"))
        try Data(repeating: 0x33, count: 65536).write(to: macApp.appendingPathComponent("Contents.bin"))
        try Data(repeating: 0x44, count: 65536).write(to: androidDir.appendingPathComponent("game.apk"))
        try Data(repeating: 0x55, count: 32768).write(to: saveDir.appendingPathComponent("MJSaveData1"))
        try Data(repeating: 0x66, count: 32768).write(to: externalSource)
        try Data(repeating: 0x77, count: 16384).write(to: paths.coversDirectory.appendingPathComponent("\(tid)-cover.png"))

        let mgr = StorageManager(paths: paths)
        let desc = StorageGameDescriptor(
            titleID: tid,
            title: "OCTOPATH TRAVELER II",
            macAppPath: macApp.path,
            androidExportDir: androidDir,
            sourcePaths: [externalSource.path]
        )

        let survey = mgr.surveyGame(desc)
        XCTAssertEqual(survey.deletableParts.count, 5)
        XCTAssertTrue(survey.deletableParts.allSatisfy { $0.bytes > 0 })
        let lockedSaveRow = survey.protectedItems.first { $0.kind == .saves }
        XCTAssertNotNil(lockedSaveRow)
        XCTAssertEqual(lockedSaveRow?.isLocked, true)
        XCTAssertGreaterThan(lockedSaveRow?.bytes ?? 0, 0)

        // Runtime barrier MUST refuse saves, keystore, keys, and external source paths!
        XCTAssertThrowsError(try mgr.validateDeletableURL(saveDir))
        XCTAssertThrowsError(try mgr.validateDeletableURL(saveDir.appendingPathComponent("MJSaveData1")))
        XCTAssertThrowsError(try mgr.validateDeletableURL(paths.defaultKeystoreFile))
        XCTAssertThrowsError(try mgr.validateDeletableURL(paths.prodKeysFile))
        XCTAssertThrowsError(try mgr.validateDeletableURL(externalSource))

        // Busy guard MUST refuse cleanup while an export build is running
        XCTAssertThrowsError(try mgr.freeSpace(descriptor: desc, selectedPartIDs: [.buildWork], isBusy: true))

        // Free buildWork + androidExport only -> saves, seed, macApp, and external sources MUST survive untouched!
        let freed = try mgr.freeSpace(descriptor: desc, selectedPartIDs: [.buildWork, .androidExport], isBusy: false)
        XCTAssertGreaterThan(freed.freedBytes, 0)
        XCTAssertFalse(fm.fileExists(atPath: buildWork.path))
        XCTAssertFalse(fm.fileExists(atPath: androidDir.path))
        XCTAssertTrue(fm.fileExists(atPath: saveDir.appendingPathComponent("MJSaveData1").path), "Save file MUST remain untouched")
        XCTAssertTrue(fm.fileExists(atPath: macApp.path), "Unchecked Mac app must remain")
        XCTAssertTrue(fm.fileExists(atPath: externalSource.path), "External source file must NEVER be deleted")
    }
}
