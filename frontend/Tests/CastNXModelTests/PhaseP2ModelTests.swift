import CastNXCore
import CastNXModel
import Foundation
import XCTest

@MainActor
final class PhaseP2ModelTests: XCTestCase {
    func testStorageStoreUpdatesLibraryBadgesAndProtectsSavesAfterFreeSpace() throws {
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent("castnx-p2-model-\(UUID().uuidString)", isDirectory: true)
        let paths = CastNXPaths(root: tmp)
        try paths.ensureBaseDirectories()
        defer { try? fm.removeItem(at: tmp) }

        let store = AppStore(paths: paths)
        store.bootstrap(startDevicePolling: false, fetchArtwork: false)

        let tid = "0100A3501946E000"
        let nsp = tmp.appendingPathComponent("OCTOPATH TRAVELER II [\(tid)][v0].nsp")
        try Data(repeating: 0xAA, count: 4096).write(to: nsp)
        store.handleDroppedURLs([nsp])

        let macApp = paths.macExportsDirectory.appendingPathComponent("OCTOPATH TRAVELER II.app", isDirectory: true)
        let androidDir = try paths.androidExportDirectory(for: tid)
        let androidApk = androidDir.appendingPathComponent("OCTOPATH TRAVELER II.apk")
        let saveDir = try paths.saveDirectory(for: tid)
        try fm.createDirectory(at: macApp, withIntermediateDirectories: true)
        try fm.createDirectory(at: androidDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: saveDir, withIntermediateDirectories: true)
        try Data(repeating: 0x10, count: 32768).write(to: macApp.appendingPathComponent("bin"))
        try Data(repeating: 0x20, count: 32768).write(to: androidApk)
        try Data("SAFE_SAVE".utf8).write(to: saveDir.appendingPathComponent("MJSaveData1"))

        store.library.recordExportedArtifacts(
            titleID: tid,
            artifacts: ExportPlatformArtifacts(platform: .macOS, macAppURL: macApp)
        )
        store.library.recordExportedArtifacts(
            titleID: tid,
            artifacts: ExportPlatformArtifacts(platform: .android, androidAPKURL: androidApk)
        )
        XCTAssertTrue(store.library.entries.first?.hasMacBuild == true)
        XCTAssertTrue(store.library.entries.first?.hasAndroidBuild == true)

        // Open FreeSpace for game, select Android export only, free space
        store.openFreeSpace(for: store.library.entries.first, overview: false)
        XCTAssertEqual(store.freeSpaceSheetGameID, tid)
        XCTAssertNotNil(store.storageStore.gameSurvey)
        store.storageStore.toggleSelection(.androidExport)
        XCTAssertGreaterThan(store.storageStore.selectedTotalBytes, 0)

        let result = store.storageStore.freeSelectedParts(isExportBusy: false)
        XCTAssertNotNil(result)
        XCTAssertGreaterThan(result?.freedBytes ?? 0, 0)

        // Android badge must clear while Mac badge and Save data stay intact!
        let updated = store.library.entries.first { $0.titleID == tid }
        XCTAssertEqual(updated?.hasAndroidBuild, false)
        XCTAssertEqual(updated?.hasMacBuild, true)
        XCTAssertTrue(fm.fileExists(atPath: saveDir.appendingPathComponent("MJSaveData1").path))

        // Global Storage Overview must report real bytes and locked saves
        store.storageStore.loadOverview()
        XCTAssertNotNil(store.storageStore.overview)
        XCTAssertEqual(store.storageStore.overview?.gameRows.count, 1)
        XCTAssertTrue(store.storageStore.overview?.sharedParts.contains { $0.id == "saves" && $0.isLocked } == true)
    }

    func testSaveCenterStoreSnapshotsPreviewAndRestoreRoundtrip() async throws {
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent("castnx-p2-savecenter-\(UUID().uuidString)", isDirectory: true)
        let paths = CastNXPaths(root: tmp)
        try paths.ensureBaseDirectories()
        defer { try? fm.removeItem(at: tmp) }

        let store = AppStore(paths: paths)
        store.bootstrap(startDevicePolling: false, fetchArtwork: false)

        let tid = "0100A3501946E000"
        let nsp = tmp.appendingPathComponent("OCTOPATH TRAVELER II [\(tid)][v0].nsp")
        try Data("nsp".utf8).write(to: nsp)
        store.handleDroppedURLs([nsp])

        let accountDir = try paths.macAccountSaveDirectory(for: tid)
        try fm.createDirectory(at: accountDir, withIntermediateDirectories: true)
        try Data("CHAPTER_1".utf8).write(to: accountDir.appendingPathComponent("MJSaveData1"))

        guard let game = store.library.entries.first else {
            XCTFail("Expected game in catalog")
            return
        }
        store.openSaveCenter(for: game)
        await store.saveCenter.refresh()
        XCTAssertEqual(store.saveCenter.overview?.hasMacSave, true)
        XCTAssertEqual(store.saveCenter.overview?.macFileCount, 1)

        // Create Mac snapshot, mutate save, preview snapshot, and confirm restore
        let snapMsg = await store.saveCenter.createLocalMacSnapshot()
        XCTAssertNotNil(snapMsg)
        XCTAssertEqual(store.saveCenter.overview?.snapshots.count, 1)

        try Data("CHAPTER_2".utf8).write(to: accountDir.appendingPathComponent("MJSaveData1"))
        let snap = try XCTUnwrap(store.saveCenter.overview?.snapshots.first)
        await store.saveCenter.inspectArchiveForRestore(snap.fileURL)
        XCTAssertEqual(store.saveCenter.pendingPreview?.titleIDMatchesTarget, true)
        XCTAssertEqual(store.saveCenter.pendingPreview?.saveFileCount, 1)

        let restoreMsg = await store.saveCenter.confirmRestorePendingPreviewToMac()
        XCTAssertNotNil(restoreMsg)
        XCTAssertNil(store.saveCenter.pendingPreview)
        XCTAssertEqual(try String(contentsOf: accountDir.appendingPathComponent("MJSaveData1"), encoding: .utf8), "CHAPTER_1")
        // Snapshot list now includes both original snapshot AND pre-restore automatic backup!
        XCTAssertEqual(store.saveCenter.overview?.snapshots.count, 2)
        XCTAssertTrue(store.saveCenter.overview?.snapshots.contains { $0.origin == .preRestore } == true)
    }
}
