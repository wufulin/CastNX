import CastNXCore
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import XCTest

private struct MockCommandRunner: CommandRunning {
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

final class PhaseP1CoreTests: XCTestCase {
    // MARK: - P1.1 Design Tokens
    func testDesignTokensGeneratedValues() {
        XCTAssertEqual(DesignTokens.version, 1)
        XCTAssertEqual(DesignTokens.Colors.canvas.hex, "#0B0D12")
        XCTAssertEqual(DesignTokens.Colors.primary.hex, "#F3EFE6")
        XCTAssertEqual(DesignTokens.Colors.platformAndroid.hex, "#3DDC84")
        XCTAssertEqual(DesignTokens.Typography.fontFamily, "Manrope")
        XCTAssertEqual(DesignTokens.Window.defaultWidth, 1200.0)
        XCTAssertEqual(DesignTokens.Window.defaultHeight, 750.0)
        XCTAssertEqual(DesignTokens.Window.minWidth, 980.0)
        XCTAssertEqual(DesignTokens.Window.minHeight, 640.0)
        XCTAssertEqual(DesignTokens.Radii.window, 26.0)
    }

    func testArtworkCacheExtractsStoreBannerAndSynthesizesSquareCover() async throws {
        // Verify Nintendo store HTML extraction prefers unpadded assets.nintendo.com artwork
        let sampleHTML = """
        <img src="https://assets.nintendo.com/image/upload/ar_16:9,c_lpad,w_1240/b_white/f_auto/q_auto/store/software/switch2/70010000130792/b7e880a0e35b13823754e660a362e6b56b5a9a16dcb74f54abc0a2a3142de940">
        <meta property="og:image" content="https://assets.nintendo.com/image/upload/c_fill,w_1200/q_auto/f_auto/store/software/switch2/70010000130792/b7e880a0e35b13823754e660a362e6b56b5a9a16dcb74f54abc0a2a3142de940">
        """
        let extracted = try XCTUnwrap(ArtworkCache.extractNintendoStoreBannerURL(from: sampleHTML))
        XCTAssertTrue(extracted.absoluteString.contains("c_fill,w_1200"))
        XCTAssertTrue(ArtworkCache.isAllowedImageURL(extracted))
        XCTAssertFalse(ArtworkCache.isAllowedImageURL(URL(string: "http://evil.example/banner.jpg")!))

        // Create a valid 320x180 synthetic JPEG and verify center-square cover synthesis
        let ctx = try XCTUnwrap(CGContext(
            data: nil, width: 320, height: 180,
            bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        ctx.setFillColor(CGColor(srgbRed: 0.2, green: 0.5, blue: 0.8, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: 320, height: 180))
        let cg = try XCTUnwrap(ctx.makeImage())
        let jpegData = NSMutableData()
        let dest = try XCTUnwrap(CGImageDestinationCreateWithData(jpegData, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(dest, cg, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))

        let square = try XCTUnwrap(ArtworkCache.centerSquareCropJPEG(from: jpegData as Data))
        let sqSize = try XCTUnwrap(ArtworkCache.imagePixelSize(square))
        XCTAssertEqual(sqSize.width, 180)
        XCTAssertEqual(sqSize.height, 180)
    }

    // MARK: - P1.2 Pinyin Search, ProdKeysValidator, Nested Drop & Warnings
    func testPinyinSearchSupportsChineseEnglishFullPinyinPolyphonesAndTitleID() {
        let title = "塞尔达传说：王国之泪"
        let en = "The Legend of Zelda: Tears of the Kingdom"
        let tid = "0100F2C0115B6000"

        XCTAssertTrue(PinyinSearch.matches(query: "王国之泪", title: title, englishTitle: en, titleID: tid))
        XCTAssertTrue(PinyinSearch.matches(query: "Tears of the Kingdom", title: title, englishTitle: en, titleID: tid))
        XCTAssertTrue(PinyinSearch.matches(query: "0100f2c0115b6000", title: title, englishTitle: en, titleID: tid))
        // Full pinyin with common polyphones (saierda AND seerda)
        XCTAssertTrue(PinyinSearch.matches(query: "saierda", title: title, englishTitle: en, titleID: tid))
        XCTAssertTrue(PinyinSearch.matches(query: "seerda", title: title, englishTitle: en, titleID: tid))
        XCTAssertTrue(PinyinSearch.matches(query: "wangguozhilei", title: title, englishTitle: en, titleID: tid))
        // Initials-only search is intentionally out of MVP scope (D-005)
        XCTAssertFalse(PinyinSearch.matches(query: "srd", title: title, englishTitle: en, titleID: tid))
    }

    func testProdKeysValidatorAcceptsValidKeysAndRejectsIncompleteKeys() {
        let valid = """
        # Switch prod.keys
        header_key = 00112233445566778899AABBCCDDEEFF00112233445566778899AABBCCDDEEFF
        master_key_00 = 00112233445566778899AABBCCDDEEFF
        master_key_12 = 00112233445566778899AABBCCDDEEFF
        key_area_key_application_00 = 00112233445566778899AABBCCDDEEFF
        """
        let ok = ProdKeysValidator.validate(contents: valid)
        XCTAssertTrue(ok.isValid)
        XCTAssertEqual(ok.keyCount, 4)
        XCTAssertEqual(ok.highestMasterKeyRevision, 0x12)

        let incomplete = "master_key_00 = 00112233445566778899AABBCCDDEEFF\n"
        let bad = ProdKeysValidator.validate(contents: incomplete)
        XCTAssertFalse(bad.isValid)
        XCTAssertNotNil(bad.failureReason)
    }

    func testNestedFolderDropMergesDLCAndFlagsMissingBaseWarning() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("castnx-nested-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        // Nested DLC folder like real Octopath II layout
        let ot2Dir = tmp.appendingPathComponent("OctopathII", isDirectory: true)
        let dlcDir = ot2Dir.appendingPathComponent("DLC", isDirectory: true)
        try FileManager.default.createDirectory(at: dlcDir, withIntermediateDirectories: true)
        try Data("base".utf8).write(to: ot2Dir.appendingPathComponent("OCTOPATH TRAVELER II [0100A3501946E000][v0].nsz"))
        try Data("upd".utf8).write(to: ot2Dir.appendingPathComponent("OCTOPATH TRAVELER II [0100A3501946E800][v131072].nsz"))
        try Data("dlc".utf8).write(to: dlcDir.appendingPathComponent("Bonus [0100A3501946F001][v0].nsp"))

        // Update-only game without base
        let updateOnly = tmp.appendingPathComponent("OrphanUpdate [010093801237C800][v2.1.0].nsp")
        try Data("upd".utf8).write(to: updateOnly)

        let groups = GameInputClassifier.groupDroppedURLs([ot2Dir, updateOnly])
        XCTAssertEqual(groups.count, 2)

        let ot2 = try XCTUnwrap(groups.first { $0.baseTitleID == "0100A3501946E000" })
        XCTAssertTrue(ot2.hasBase)
        XCTAssertTrue(ot2.hasUpdate)
        XCTAssertEqual(ot2.dlcCount, 1)
        XCTAssertTrue(ot2.containsCompressedNSZOrXCZ)
        XCTAssertEqual(ot2.latestUpdateVersion, "v131072")
        XCTAssertTrue(ot2.warnings.isEmpty)

        let orphan = try XCTUnwrap(groups.first { $0.baseTitleID == "010093801237C000" })
        XCTAssertFalse(orphan.hasBase)
        XCTAssertTrue(orphan.hasUpdate)
        XCTAssertEqual(orphan.warnings.first?.kind, .updateOnlyWithoutBase)

        // Base filename with only bracket tags falls back to update filename (real P剑 layout)
        let swordDir = tmp.appendingPathComponent("P剑", isDirectory: true)
        try FileManager.default.createDirectory(at: swordDir, withIntermediateDirectories: true)
        try Data("base".utf8).write(to: swordDir.appendingPathComponent("[0100ABF008968000][v0].xci"))
        try Data("upd".utf8).write(to: swordDir.appendingPathComponent("Pokemon Sword [0100ABF008968800][v458752].nsp"))
        let swordGroups = GameInputClassifier.groupDroppedURLs([swordDir])
        XCTAssertEqual(swordGroups.count, 1)
        XCTAssertEqual(swordGroups[0].displayName, "Pokemon Sword")
    }

    // MARK: - P1.3 Engine Catalog & Accurate Save Interoperability
    func testEngineCatalogVisibilityDefaultsAndSaveInteroperability() {
        // 1. Kid with Sword ONLY appears for OoT Switch 2 (0400486024DEC000)
        XCTAssertEqual(
            EngineCatalog.availableMacEngines(for: "0400486024DEC000"),
            [.generic, .kidWithSword, .macNativeGames, .nxkit]
        )
        // 2. No Lag Kart ONLY appears for Mario Kart World (0400C3F00006E000)
        XCTAssertEqual(
            EngineCatalog.availableMacEngines(for: "0400C3F00006E000"),
            [.generic, .noLagKart, .nxkit]
        )
        // 3. TOTK (unified MNG build) & Metroid Dread (standalone MNG port)
        XCTAssertEqual(EngineCatalog.availableMacEngines(for: "0100F2C0115B6000"), [.generic, .macNativeGames, .nxkit])
        XCTAssertEqual(EngineCatalog.availableMacEngines(for: "010093801237C000"), [.generic, .macNativeGames, .nxkit])
        // 4. Generic-only title (Octopath II) shows NO tuned engine
        XCTAssertEqual(EngineCatalog.availableMacEngines(for: "0100A3501946E000"), [.generic, .nxkit])

        // Multi-platform ALWAYS defaults to generic
        XCTAssertEqual(
            EngineCatalog.defaultMacEngine(for: "0100F2C0115B6000", macSelected: true, androidSelected: true),
            .generic
        )
        XCTAssertEqual(
            EngineCatalog.defaultMacEngine(for: "0400486024DEC000", macSelected: true, androidSelected: true),
            .generic
        )
        // Mac-only defaults to matching tuned engine
        XCTAssertEqual(
            EngineCatalog.defaultMacEngine(for: "0400486024DEC000", macSelected: true, androidSelected: false),
            .kidWithSword
        )
        XCTAssertEqual(
            EngineCatalog.defaultMacEngine(for: "0100F2C0115B6000", macSelected: true, androidSelected: false),
            .macNativeGames
        )

        // Save interoperability boundaries aligned with NX2Apple MngSharedSave
        XCTAssertTrue(EngineCatalog.sharesSaveWithAndroid(macEngine: .macNativeGames, titleID: "0100F2C0115B6000")) // TOTK unified
        XCTAssertFalse(EngineCatalog.sharesSaveWithAndroid(macEngine: .macNativeGames, titleID: "010093801237C000")) // Dread standalone
        XCTAssertTrue(EngineCatalog.sharesSaveWithAndroid(macEngine: .kidWithSword, titleID: "0400486024DEC000"))
        XCTAssertTrue(EngineCatalog.sharesSaveWithAndroid(macEngine: .noLagKart, titleID: "0400C3F00006E000"))
        XCTAssertFalse(EngineCatalog.sharesSaveWithAndroid(macEngine: .nxkit, titleID: "0100A3501946E000"))

        // Warning ONLY shown when engine doesn't share saves AND (Android selected OR existing APK)
        XCTAssertFalse(EngineCatalog.shouldShowSaveIncompatibilityWarning(
            macEngine: .macNativeGames, titleID: "0100F2C0115B6000",
            macSelected: true, androidSelected: true, gameHasAndroidBuild: false
        ))
        XCTAssertTrue(EngineCatalog.shouldShowSaveIncompatibilityWarning(
            macEngine: .macNativeGames, titleID: "010093801237C000",
            macSelected: true, androidSelected: true, gameHasAndroidBuild: false
        ))
        XCTAssertFalse(EngineCatalog.shouldShowSaveIncompatibilityWarning(
            macEngine: .macNativeGames, titleID: "010093801237C000",
            macSelected: true, androidSelected: false, gameHasAndroidBuild: false
        ))
        XCTAssertTrue(EngineCatalog.shouldShowSaveIncompatibilityWarning(
            macEngine: .macNativeGames, titleID: "010093801237C000",
            macSelected: true, androidSelected: false, gameHasAndroidBuild: true
        ))
    }

    // MARK: - P1.4 ADB Parsing, 7 Connection States, df /data Space Check & Save Backup
    func testAdbParsersAndAllConnectionStates() async throws {
        let dfSample = """
        Filesystem      1K-blocks     Used Available Use% Mounted on
        /dev/block/dm-8 225548288 39264128 186284160  18% /data
        """
        let dfParsed = try XCTUnwrap(AdbClient.parseDfDataFreeBytes(dfSample))
        XCTAssertEqual(dfParsed.available, 186_284_160 * 1024)
        XCTAssertEqual(dfParsed.total, 225_548_288 * 1024)

        let gpuMali = AdbClient.classifyGPU(rawGPUString: "Mali-G1-Ultra MC12")
        XCTAssertEqual(gpuMali.vendor, .mali)
        XCTAssertFalse(gpuMali.vendor.supportsTurnip)

        let gpuAdreno = AdbClient.classifyGPU(rawGPUString: "Adreno (TM) 830")
        XCTAssertEqual(gpuAdreno.vendor, .adreno)
        XCTAssertTrue(gpuAdreno.vendor.supportsTurnip)

        // Unauthorized state
        let unauthRunner = MockCommandRunner { _, args in
            if args == ["devices", "-l"] {
                return CommandResult(exitCode: 0, stdout: "List of devices attached\n3B169C0062X00000 unauthorized usb:1\n", stderr: "")
            }
            return CommandResult(exitCode: 0, stdout: "", stderr: "")
        }
        let unauthState = await AdbClient(runner: unauthRunner).probeState(adbPath: "/mock/adb")
        XCTAssertEqual(unauthState, .unauthorized(serial: "3B169C0062X00000"))

        // Offline state
        let offlineRunner = MockCommandRunner { _, _ in
            CommandResult(exitCode: 0, stdout: "List of devices attached\n3B169C0062X00000 offline\n", stderr: "")
        }
        let offlineState = await AdbClient(runner: offlineRunner).probeState(adbPath: "/mock/adb")
        XCTAssertEqual(offlineState, .offline(serial: "3B169C0062X00000"))

        // Ready state with real Find X10-like properties
        let readyRunner = MockCommandRunner { _, args in
            if args == ["devices", "-l"] {
                return CommandResult(exitCode: 0, stdout: "List of devices attached\n3B169C0062X00000 device model:PMW110\n", stderr: "")
            }
            if args.contains("shell") && args.last?.contains("df -k /data") == true {
                let out = """
                MARKET=OPPO Find X10
                MODEL=PMW110
                BRAND=OPPO
                SOC=MT6993
                PLAT=mt6993
                REL=17
                SDK=37
                PAGE=4096
                GPU=GLES: ARM, Mali-G1-Ultra MC12, OpenGL ES 3.2 v1.r54p1
                DF_BEGIN
                Filesystem      1K-blocks     Used Available Use% Mounted on
                /dev/block/dm-8 225548288 39264128 186284160  18% /data
                DF_END
                """
                return CommandResult(exitCode: 0, stdout: out, stderr: "")
            }
            if args == ["-s", "3B169C0062X00000", "shell", "df", "-k", "/data"] {
                return CommandResult(exitCode: 0, stdout: "Filesystem 1K-blocks Used Available Use% Mounted on\n/dev/dm 10000000 9000000 1000000 90% /data\n", stderr: "")
            }
            return CommandResult(exitCode: 0, stdout: "", stderr: "")
        }
        let client = AdbClient(runner: readyRunner)
        let readyState = await client.probeState(adbPath: "/mock/adb")
        guard case .ready(let info) = readyState else {
            return XCTFail("Expected ready state, got \(readyState)")
        }
        XCTAssertEqual(info.displayName, "OPPO Find X10")
        XCTAssertEqual(info.gpuVendor, .mali)
        XCTAssertEqual(info.pageSizeBytes, 4096)

        // Phone insufficient space preflight
        let spaceCheck = await client.checkPhoneFreeSpace(
            adbPath: "/mock/adb",
            serial: "3B169C0062X00000",
            requiredBytes: 10 * 1024 * 1024 * 1024
        )
        XCTAssertFalse(spaceCheck.sufficient)
        XCTAssertGreaterThan(spaceCheck.deficitBytes, 8 * 1024 * 1024 * 1024)
    }

    // MARK: - P1.5 Keystore Manager Mandatory Backup Enforcement
    func testKeystoreManagerEnforcesBackupConfirmationAndPersistsPreferences() async throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("castnx-ks-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let paths = CastNXPaths(root: tmp.appendingPathComponent("data", isDirectory: true))
        let backupDir = tmp.appendingPathComponent("icloud-backup", isDirectory: true)

        // Mock keytool writing a deterministic dummy .p12 file
        let mockKeytool = MockCommandRunner { _, args in
            if let idx = args.firstIndex(of: "-keystore"), idx + 1 < args.count {
                let target = URL(fileURLWithPath: args[idx + 1])
                try? Data("MOCK-PKCS12-KEYSTORE".utf8).write(to: target)
                return CommandResult(exitCode: 0, stdout: "ok", stderr: "")
            }
            return CommandResult(exitCode: 1, stdout: "", stderr: "missing -keystore")
        }

        let manager = KeystoreManager(paths: paths, runner: mockKeytool)
        XCTAssertFalse(manager.currentStatus().canProceedWithAndroidExport)

        // Generate & backup -> creates verified copy and persists confirmation
        let status = try await manager.generateAndBackup(
            to: backupDir,
            locationLabel: "iCloud 云盘",
            keytoolPath: "/mock/keytool"
        )
        XCTAssertTrue(status.canProceedWithAndroidExport)
        XCTAssertTrue(FileManager.default.fileExists(atPath: backupDir.appendingPathComponent("castnx-user.p12").path))
        XCTAssertEqual(manager.currentStatus().backupLocationHint, "iCloud 云盘")

        // Import existing MUST reject when backupAcknowledged == false
        let existing = tmp.appendingPathComponent("existing.p12")
        try Data("IMPORTED-P12".utf8).write(to: existing)
        XCTAssertThrowsError(try manager.importExisting(from: existing, backupAcknowledged: false)) { err in
            XCTAssertEqual(err as? KeystoreManagerError, .backupAcknowledgementRequired)
        }
        let imported = try manager.importExisting(from: existing, backupAcknowledged: true)
        XCTAssertTrue(imported.canProceedWithAndroidExport)
    }

    // MARK: - P1.6 Log Parsing, 5 Failure Modes & Diagnostic Sanitization
    func testBuildLogParserMilestonesFailuresAndSanitization() throws {
        // NDJSON step + ColorOS prompt + speed
        let confirmLine = #"{"ev":"step","k":8,"name":"game app","step":"installing APK (confirm on phone if ColorOS/OEM prompt appears)"}"#
        let parsedConfirm = try XCTUnwrap(BuildLogParser.parseLine(confirmLine, platform: .android))
        XCTAssertEqual(parsedConfirm.milestone, .installAndPushData)
        XCTAssertTrue(parsedConfirm.waitingForPhoneConfirm)

        let speedLine = "Pushed 64.0 MiB at 37.7 MiB/s (chunk 4/90)"
        let parsedSpeed = try XCTUnwrap(BuildLogParser.parseLine(speedLine, platform: .android))
        XCTAssertEqual(parsedSpeed.transferSpeedMiBPerSec ?? 0, 37.7, accuracy: 0.01)

        // All 5 failure recovery classifications
        XCTAssertEqual(
            BuildLogParser.classifyFailure(logs: ["Failure [-99] confirmation timed out"], platform: .android, lastMilestone: .installAndPushData).kind,
            .installDeniedByUser
        )
        XCTAssertEqual(
            BuildLogParser.classifyFailure(
                logs: ["adb -s SERIAL shell pm install -r '/data/local/tmp/pkg.apk': adb lost the phone: no answer from the phone in 600 s"],
                platform: .android,
                lastMilestone: .installAndPushData
            ).kind,
            .installDeniedByUser
        )
        XCTAssertEqual(
            BuildLogParser.mapStageNameToMilestone("verified push failed for game.apk at offset 67,108,864", platform: .android),
            .installAndPushData
        )
        XCTAssertEqual(
            BuildLogParser.classifyFailure(logs: ["adb: error: No space left on device"], platform: .android, lastMilestone: .installAndPushData).kind,
            .phoneOutOfSpace
        )
        XCTAssertEqual(
            BuildLogParser.classifyFailure(logs: ["Error: no profile found for 0100FFFF00000000"], platform: .macOS, lastMilestone: .checkProfileAndExtract).kind,
            .noProfile
        )
        XCTAssertEqual(
            BuildLogParser.classifyFailure(logs: ["URLError: failed to download dotnet sdk"], platform: .android, lastMilestone: .checkProfileAndExtract).kind,
            .toolDownloadFailed
        )
        XCTAssertEqual(
            BuildLogParser.classifyFailure(logs: ["ld: symbol(s) not found for architecture arm64"], platform: .macOS, lastMilestone: .linkAndPackage).kind,
            .buildOrLinkFailed
        )

        // Diagnostic sanitizer strips user directory, ADB serial, and key hex
        let raw = """
        Running /Users/wufulin/Documents/code/CastNX/engine/scripts/build.py
        adb -s 3B169C0062X00000 shell pm install
        master_key_00 = 0123456789abcdef0123456789abcdef
        """
        let clean = BuildLogParser.sanitizeDiagnosticLog(raw, knownSerials: ["3B169C0062X00000"])
        XCTAssertFalse(clean.contains("wufulin"))
        XCTAssertFalse(clean.contains("3B169C0062X00000"))
        XCTAssertFalse(clean.contains("0123456789abcdef0123456789abcdef"))
        XCTAssertTrue(clean.contains("~/Documents/code/CastNX"))
        XCTAssertTrue(clean.contains("<REDACTED_SERIAL>"))
        XCTAssertTrue(clean.contains("<REDACTED_KEY>"))
    }

    // Opt-in live verification against a connected Android device (e.g., OPPO Find X10) and local Mac toolchains.
    func testLiveHardwareProbeOnFindX10AndMac() async throws {
        guard ProcessInfo.processInfo.environment["CASTNX_LIVE_HARDWARE_TEST"] == "1" else {
            throw XCTSkip("Set CASTNX_LIVE_HARDWARE_TEST=1 to run live ADB/toolchain/keytool hardware probe.")
        }
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("castnx-live-hw-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let paths = CastNXPaths(root: tmp)
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()

        let adb = AdbClient(paths: paths)
        let adbState = await adb.probeState()
        print("[LIVE ADB] state=\(adbState.statusLabel) pill=\(adbState.pillText) msg=\(adbState.message)")
        let device = try XCTUnwrap(adbState.activeDevice, "Expected a connected Android device for live hardware test")
        XCTAssertFalse(device.displayName.isEmpty)
        XCTAssertNotNil(device.freeDataBytes)

        let okSpace = await adb.checkPhoneFreeSpace(serial: device.serial, requiredBytes: 5 * 1024 * 1024 * 1024)
        XCTAssertTrue(okSpace.sufficient)
        let badSpace = await adb.checkPhoneFreeSpace(serial: device.serial, requiredBytes: 1024 * 1024 * 1024 * 1024)
        XCTAssertFalse(badSpace.sufficient)
        XCTAssertGreaterThan(badSpace.deficitBytes, 0)
        print("[LIVE ADB] device=\(device.displayName) soc=\(device.soc) gpu=\(device.gpuModel) vendor=\(device.gpuVendor.rawValue) free=\(device.freeSpaceText)")

        let probe = ToolchainProbe(paths: paths, repoRoot: repoRoot)
        let report = await probe.probe(forMac: true, forAndroid: true, needsNszDecompressor: true)
        for c in report.components {
            print("[LIVE TOOLCHAIN] [\(c.isReady ? "OK" : "MISSING")] \(c.name): \(c.detail) (\(c.resolvedPath ?? "-"))")
        }

        let ksMgr = KeystoreManager(paths: paths)
        let backupDir = tmp.appendingPathComponent("backup", isDirectory: true)
        let ksStatus = try await ksMgr.generateAndBackup(to: backupDir, locationLabel: "LiveSmokeBackup")
        XCTAssertTrue(ksStatus.canProceedWithAndroidExport)
        XCTAssertTrue(FileManager.default.fileExists(atPath: backupDir.appendingPathComponent("castnx-user.p12").path))
        print("[LIVE KEYSTORE] generated + verified backup fp=\(ksStatus.fingerprintSHA256?.prefix(16) ?? "-")")
    }
}
