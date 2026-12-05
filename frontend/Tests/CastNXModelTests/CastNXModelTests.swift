import CastNXCore
import CastNXModel
import Foundation
import XCTest

@MainActor
final class CastNXModelTests: XCTestCase {
    private func repoRootURL() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    func testLibraryStoreImportPersistReloadAndSearch() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("castnx-model-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let paths = CastNXPaths(root: tmp.appendingPathComponent("data", isDirectory: true))
        let dropDir = tmp.appendingPathComponent("drops", isDirectory: true)
        try FileManager.default.createDirectory(at: dropDir, withIntermediateDirectories: true)
        let nsp = dropDir.appendingPathComponent("Octopath II [0100A3501946E000][v0].nsp")
        let upd = dropDir.appendingPathComponent("Octopath II [0100A3501946E800][v131072].nsp")
        try Data().write(to: nsp)
        try Data().write(to: upd)

        let store = LibraryStore(paths: paths)
        let grouped = store.importDroppedURLs([dropDir])
        XCTAssertEqual(grouped.count, 1)
        XCTAssertEqual(store.entries.count, 1)
        XCTAssertTrue(store.entries[0].hasUpdate)

        // Reload in a fresh store instance to confirm atomic JSON persistence
        let reloaded = LibraryStore(paths: paths)
        reloaded.load()
        XCTAssertEqual(reloaded.entries.count, 1)
        XCTAssertEqual(reloaded.entries[0].titleID, "0100A3501946E000")

        reloaded.searchQuery = "Octopath"
        XCTAssertEqual(reloaded.filteredEntries.count, 1)
        reloaded.searchQuery = "NonExistentGame"
        XCTAssertEqual(reloaded.filteredEntries.count, 0)
    }

    func testEngineStatusStoreAndMandatoryKeystoreBackupGate() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("castnx-status-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let paths = CastNXPaths(root: tmp)
        try paths.ensureBaseDirectories()

        let store = EngineStatusStore(paths: paths, repoRoot: repoRootURL())
        store.refresh()
        XCTAssertFalse(store.hasProdKeys)
        XCTAssertFalse(store.keystoreStatus.canProceedWithAndroidExport)

        // Creating the keystore alone must NOT unlock Android export until backup is confirmed (D-004).
        try Data("mock-p12".utf8).write(to: paths.defaultKeystoreFile)
        store.refresh()
        XCTAssertTrue(store.keystoreStatus.keystoreExists)
        XCTAssertFalse(store.keystoreStatus.canProceedWithAndroidExport)

        // Confirming backup unlocks Android export.
        store.recordKeystoreBackupConfirmed(fingerprintSHA256: "278fea1e", backupLocationHint: "iCloud Backup")
        XCTAssertTrue(store.keystoreStatus.canProceedWithAndroidExport)
    }
}
