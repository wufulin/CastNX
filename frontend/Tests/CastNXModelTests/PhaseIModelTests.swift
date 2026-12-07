import CastNXCore
import CastNXModel
import Foundation
import XCTest

@MainActor
final class PhaseIModelTests: XCTestCase {
    func testAppleDeviceStoreAndExportSessionIOSSelectionAndLibraryBadge() throws {
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent("castnx-phase-i-model-\(UUID().uuidString)", isDirectory: true)
        let paths = CastNXPaths(root: tmp)
        try paths.ensureBaseDirectories()
        defer { try? fm.removeItem(at: tmp) }

        let store = AppStore(paths: paths)
        store.bootstrap(startDevicePolling: false, fetchArtwork: false)

        let device = AppleDeviceInfo(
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
        let paidTeam = AppleSigningTeam(
            id: "TEAM123456",
            displayName: "CastNX Paid Team",
            identityName: "Apple Development: test@example.com (CERT000001)",
            supportsIncreasedMemory: true
        )
        store.appleDeviceStore.applySimulatedState(state: .ready([device]), signingTeams: [paidTeam])

        XCTAssertEqual(store.appleDeviceStore.activeDevice?.name, "Test iPhone")
        XCTAssertEqual(store.appleDeviceStore.activeSigningTeam?.id, "TEAM123456")
        XCTAssertEqual(store.appleDeviceStore.shellBundleID, BrandConfig.iosShellBundleID)

        let tid = "0100A3501946E000"
        let nsp = tmp.appendingPathComponent("OCTOPATH TRAVELER II [\(tid)][v0].nsp")
        try Data(repeating: 0x11, count: 4096).write(to: nsp)
        store.handleDroppedURLs([nsp])

        let game = try XCTUnwrap(store.library.entries.first)
        store.exportSession.prepareForExport(game: game)
        XCTAssertFalse(store.exportSession.iosSelected)
        store.exportSession.togglePlatform(.iOS)
        XCTAssertTrue(store.exportSession.iosSelected)
        XCTAssertTrue(store.exportSession.selectedPlatforms.contains(.iOS))
        XCTAssertTrue(store.exportSession.drawerSummary(for: game).contains("iOS 26+ 共享壳"))

        // Recording iOS framework artifact sets hasIOSBuild badge and survives reload
        let fwURL = paths.iosShellFrameworksDirectory.appendingPathComponent("DmGame\(tid).framework", isDirectory: true)
        try fm.createDirectory(at: fwURL, withIntermediateDirectories: true)
        try Data("{\"schema\":1}".utf8).write(to: fwURL.appendingPathComponent("game.manifest.json"))

        store.library.recordExportedArtifacts(
            titleID: tid,
            artifacts: ExportPlatformArtifacts(
                platform: .iOS,
                iosFrameworkURL: fwURL,
                iosShellBundleID: BrandConfig.iosShellBundleID,
                installedDeviceName: "iPhone 15"
            )
        )
        XCTAssertEqual(store.library.entries.first?.hasIOSBuild, true)

        store.library.refreshCompatibilityAndArtifacts(engineRoot: nil)
        XCTAssertEqual(store.library.entries.first?.hasIOSBuild, true)
    }
}
