import CastNXCore
import Foundation
import XCTest

final class PhaseICoreTests: XCTestCase {
    func testIOSPlatformTargetUnlockedAndHasFiveMilestones() {
        XCTAssertTrue(PlatformTarget.iOS.isSupportedInMacMVP)
        XCTAssertEqual(ExportMilestoneKind.milestones(for: .iOS).count, 5)
        XCTAssertEqual(ExportMilestoneKind.linkAndPackage.title(for: .iOS), "编译游戏框架与签名共享壳")
        XCTAssertEqual(ExportMilestoneKind.installAndPushData.title(for: .iOS), "安装 CastNX 壳并同步数据")
    }

    func testDevicectlDevicesJSONParsingAndA16BCHeuristic() {
        let sampleJSON = """
        {
          "result": {
            "devices": [
              {
                "identifier": "11111111-2222-3333-4444-555555555555",
                "visibilityClass": "default",
                "connectionProperties": {
                  "pairingState": "paired",
                  "transportType": "localNetwork",
                  "tunnelState": "connected"
                },
                "deviceProperties": {
                  "developerModeStatus": "enabled",
                  "name": "Test iPhone",
                  "osVersionNumber": "27.2.1"
                },
                "hardwareProperties": {
                  "deviceType": "iPhone",
                  "marketingName": "iPhone 15",
                  "platform": "iOS",
                  "productType": "iPhone15,4",
                  "udid": "00008120-0011223344556677"
                }
              },
              {
                "identifier": "AAAABBBB-1111-2222-3333-444455556666",
                "visibilityClass": "default",
                "connectionProperties": {
                  "pairingState": "paired",
                  "transportType": "wired",
                  "tunnelState": "connected"
                },
                "deviceProperties": {
                  "developerModeStatus": "enabled",
                  "name": "ProPhone",
                  "osVersionNumber": "26.1"
                },
                "hardwareProperties": {
                  "deviceType": "iPhone",
                  "marketingName": "iPhone 16 Pro",
                  "platform": "iOS",
                  "productType": "iPhone17,1",
                  "udid": "00008140-0000000000000001"
                }
              },
              {
                "identifier": "OLD-IOS-DEVICE",
                "connectionProperties": {
                  "pairingState": "paired",
                  "transportType": "wired",
                  "tunnelState": "connected"
                },
                "deviceProperties": {
                  "developerModeStatus": "enabled",
                  "name": "OldPhone",
                  "osVersionNumber": "18.5"
                },
                "hardwareProperties": {
                  "deviceType": "iPhone",
                  "marketingName": "iPhone 14",
                  "platform": "iOS",
                  "productType": "iPhone14,7",
                  "udid": "00008110-0000000000000001"
                }
              }
            ]
          }
        }
        """
        let parsed = AppleDeviceDiscovery.parseDevicectlDevicesJSON(Data(sampleJSON.utf8))
        XCTAssertEqual(parsed.count, 3)

        let iphone15 = parsed[0]
        XCTAssertEqual(iphone15.name, "Test iPhone")
        XCTAssertEqual(iphone15.udid, "00008120-0011223344556677")
        XCTAssertEqual(iphone15.transport, .wifi)
        XCTAssertTrue(iphone15.isOS26OrNewer)
        XCTAssertTrue(iphone15.developerModeEnabled)
        XCTAssertTrue(iphone15.usesBCToASTCTranscode, "iPhone 15 (A16) must flag GPU BC->ASTC transcoding")

        let iphone16Pro = parsed[1]
        XCTAssertEqual(iphone16Pro.transport, .wired)
        XCTAssertTrue(iphone16Pro.isOS26OrNewer)
        XCTAssertFalse(iphone16Pro.usesBCToASTCTranscode, "iPhone 16 Pro has native hardware BC")

        let oldPhone = parsed[2]
        XCTAssertFalse(oldPhone.isOS26OrNewer)
    }

    func testSigningIdentityAndOpenSSLTeamIDExtraction() {
        let findIdentityOut = """
          1) AABBCCDD11223344 "Apple Development: dev@example.com (CERT000001)"
          2) EEFF001122334455 "Apple Development: 富林 吴 (7P2NGTQAUU)"
          3) 9988776655443322 "Developer ID Application: Example Corp (ZZZZZ99999)"
             3 valid identities found
        """
        let ids = AppleDeviceDiscovery.parseCodeSigningIdentities(findIdentityOut)
        XCTAssertEqual(ids, [
            "Apple Development: dev@example.com (CERT000001)",
            "Apple Development: 富林 吴 (7P2NGTQAUU)",
        ])
        XCTAssertEqual(
            AppleDeviceDiscovery.extractTeamID(fromOpenSSLSubject: "subject=UID=CERT000001, CN=Apple Development: dev@example.com (CERT000001), OU=TEAM123456, O=Example, C=US"),
            "TEAM123456"
        )
        XCTAssertEqual(
            AppleDeviceDiscovery.extractTeamID(fromOpenSSLSubject: "subject=/UID=7P2NGTQAUU/OU=8ZPAJ36578/C=US"),
            "8ZPAJ36578"
        )
    }

    func testIOSShellLibraryPersistenceAndStalePruning() throws {
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent("castnx-ios-lib-\(UUID().uuidString)", isDirectory: true)
        let paths = CastNXPaths(root: tmp)
        try paths.ensureBaseDirectories()
        defer { try? fm.removeItem(at: tmp) }

        let fw1 = paths.iosShellFrameworksDirectory.appendingPathComponent("DmGame0100A3501946E000.framework", isDirectory: true)
        try fm.createDirectory(at: fw1, withIntermediateDirectories: true)
        try Data("{\"schema\":1}".utf8).write(to: fw1.appendingPathComponent("game.manifest.json"))

        let lib = IOSShellLibrary(paths: paths)
        try lib.upsertGame(
            IOSShellGameRecord(
                titleID: "0100A3501946E000",
                displayName: "OCTOPATH TRAVELER II",
                frameworkPath: fw1.path,
                chain: "b-test"
            ),
            bundleID: BrandConfig.iosShellBundleID,
            teamID: "TEAM123456"
        )

        let loaded = lib.load()
        XCTAssertEqual(loaded.bundleID, BrandConfig.iosShellBundleID)
        XCTAssertEqual(loaded.lastTeamID, "TEAM123456")
        XCTAssertEqual(loaded.games.count, 1)
        XCTAssertEqual(lib.allEmbeddedFrameworkURLs().map(\.lastPathComponent), ["DmGame0100A3501946E000.framework"])

        // Removing framework on disk automatically prunes it from load()
        try fm.removeItem(at: fw1)
        XCTAssertTrue(lib.load().games.isEmpty)
    }

    func testIOSPipelineCommandAndLogParserClassification() throws {
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent("castnx-ios-cmd-\(UUID().uuidString)", isDirectory: true)
        let paths = CastNXPaths(root: tmp)
        try paths.ensureBaseDirectories()
        defer { try? fm.removeItem(at: tmp) }

        let runner = ExportPipelineRunner(paths: paths, repoRoot: tmp)
        let req = ExportBuildRequest(
            titleID: "0100A3501946E000",
            displayName: "OCTOPATH TRAVELER II",
            sourceDirectory: tmp,
            switchGeneration: .switch1,
            requiresProdKeys: true,
            platforms: [.iOS],
            macEngine: .generic,
            androidExportOnly: false,
            androidExternalRomfs: false,
            targetDeviceSerial: nil,
            targetDeviceName: nil,
            exportRootDirectory: paths.exportsDirectory,
            iosExportOnly: false,
            iosDeviceID: "00008120-0011223344556677",
            iosDeviceName: "iPhone 15",
            iosSigningTeamID: "TEAM123456"
        )
        let tc = ResolvedToolchainPaths(pythonPath: "/opt/homebrew/bin/python3.12")
        let cmd = try runner.commandForPlatform(.iOS, request: req, toolchain: tc)
        XCTAssertTrue(cmd.arguments.contains("--shell-framework"))
        XCTAssertTrue(cmd.arguments.contains("io.github.wufulin.castnx.iosgame.0100a3501946e000"))

        XCTAssertEqual(
            BuildLogParser.mapStageNameToMilestone("xcodebuild release game framework dmgame0100a3501946e000", platform: .iOS),
            .linkAndPackage
        )
        XCTAssertEqual(
            BuildLogParser.mapStageNameToMilestone("[ios] 正在推送 romfs.img 到设备", platform: .iOS),
            .installAndPushData
        )
        let devModeFail = BuildLogParser.classifyFailure(
            logs: ["ERROR: Enable Developer Mode on device before installing"],
            platform: .iOS,
            lastMilestone: .installAndPushData
        )
        XCTAssertEqual(devModeFail.kind, .iosDeveloperModeRequired)

        let signFail = BuildLogParser.classifyFailure(
            logs: ["error: Signing for CastNXShell requires a development team / provisioning profile"],
            platform: .iOS,
            lastMilestone: .linkAndPackage
        )
        XCTAssertEqual(signFail.kind, .iosSigningFailed)
    }
}
