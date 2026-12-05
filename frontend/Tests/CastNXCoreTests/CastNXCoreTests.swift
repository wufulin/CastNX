import CastNXCore
import Foundation
import XCTest

final class CastNXCoreTests: XCTestCase {
    private func repoRootURL() -> URL {
        // frontend/Tests/CastNXCoreTests/CastNXCoreTests.swift -> repo root (4 levels up)
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    func testBrandConfigIdentifiers() throws {
        XCTAssertEqual(BrandConfig.appName, "CastNX")
        XCTAssertEqual(BrandConfig.reverseDomain, "io.github.wufulin.castnx")
        XCTAssertEqual(BrandConfig.macLauncherBundleID, "io.github.wufulin.castnx.mac")
        XCTAssertEqual(
            try BrandConfig.androidGamePackage(for: "0100A3501946E000"),
            "io.github.wufulin.castnx.game.t0100a3501946e000"
        )
        XCTAssertEqual(
            try BrandConfig.macGameBundleID(for: "0100a3501946e000"),
            "io.github.wufulin.castnx.macgame.0100a3501946e000"
        )
        XCTAssertEqual(
            try BrandConfig.iosGameBundleID(for: "0100A3501946E000"),
            "io.github.wufulin.castnx.iosgame.0100a3501946e000"
        )
        XCTAssertThrowsError(try BrandConfig.normalizeTitleID("invalid"))
        XCTAssertThrowsError(try BrandConfig.normalizeTitleID("0100A3501946E00"))
    }

    func testCastNXPathsIsolation() throws {
        let fakeHome = URL(fileURLWithPath: "/tmp/castnx-fake-home", isDirectory: true)
        let paths = CastNXPaths.resolved(environment: [:], homeDirectory: fakeHome)
        XCTAssertEqual(paths.root.path, "/tmp/castnx-fake-home/Library/Application Support/CastNX")
        XCTAssertEqual(paths.defaultKeystoreFile.lastPathComponent, "castnx-user.p12")
        XCTAssertEqual(
            try paths.saveDirectory(for: "0100a3501946e000").path,
            "/tmp/castnx-fake-home/Library/Application Support/CastNX/saves/0100A3501946E000"
        )
        let overridden = CastNXPaths.resolved(
            environment: ["CASTNX_DATA_DIR": "/tmp/custom-castnx-root"],
            homeDirectory: fakeHome
        )
        XCTAssertEqual(overridden.root.path, "/tmp/custom-castnx-root")
    }

    func testEngineLayoutStampMatchesPythonEngineManager() throws {
        let root = repoRootURL()
        let pin = try EngineLayout.readPin(repoRoot: root)
        XCTAssertEqual(pin.count, 40)

        let series = try EngineLayout.readSeries(repoRoot: root)
        XCTAssertGreaterThanOrEqual(series.count, 7)

        let swiftKey = try EngineLayout.stampKey(repoRoot: root)
        XCTAssertEqual(swiftKey.count, 64)

        if let stamp = EngineLayout.readStamp(repoRoot: root) {
            XCTAssertEqual(stamp["pin"], pin)
            XCTAssertEqual(stamp["key"], swiftKey, "Swift EngineLayout.stampKey must match Python tools/engine.py stamp-key")
            let state = EngineLayout.inspect(repoRoot: root)
            XCTAssertTrue(state.isReady, "Expected synced engine/ to be upToDate, got: \(state)")
        }
    }

    func testGameInputClassifierGroupsBaseUpdateDLCAndSeeds() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("castnx-classify-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let swordDir = tmp.appendingPathComponent("Sword", isDirectory: true)
        try FileManager.default.createDirectory(at: swordDir, withIntermediateDirectories: true)
        let baseXci = swordDir.appendingPathComponent("Pokemon Sword [0100ABF008968000][v0].xci")
        let updNsp = swordDir.appendingPathComponent("Pokemon Sword [0100ABF008968800][v458752].nsp")
        let dlc1 = swordDir.appendingPathComponent("[DLC][0100ABF008969001][v0].nsp")
        let dlc2 = swordDir.appendingPathComponent("[DLC][0100ABF008969002][v0].nsp")
        for f in [baseXci, updNsp, dlc1, dlc2] {
            try Data().write(to: f)
        }

        // Switch 2 NUP (no prod.keys required)
        let s2Nup = tmp.appendingPathComponent("Switch2Demo [0400486024DEC000].nup")
        try Data().write(to: s2Nup)

        // CastNX build-seed directory (no prod.keys required)
        let seedDir = tmp.appendingPathComponent("0100A3501946E000", isDirectory: true)
        try FileManager.default.createDirectory(at: seedDir, withIntermediateDirectories: true)
        let seedJSON = #"{"schema": 1, "title_id": "0100A3501946E000", "app_name": "OCTOPATH TRAVELER II"}"#
        try seedJSON.write(to: seedDir.appendingPathComponent("seed.json"), atomically: true, encoding: .utf8)

        let groups = GameInputClassifier.groupDroppedURLs([swordDir, s2Nup, seedDir])
        XCTAssertEqual(groups.count, 3)

        let ot2 = try XCTUnwrap(groups.first { $0.baseTitleID == "0100A3501946E000" })
        XCTAssertEqual(ot2.displayName, "OCTOPATH TRAVELER II")
        XCTAssertFalse(ot2.requiresProdKeys)

        let sword = try XCTUnwrap(groups.first { $0.baseTitleID == "0100ABF008968000" })
        XCTAssertEqual(sword.items.count, 4)
        XCTAssertTrue(sword.requiresProdKeys)
        XCTAssertTrue(sword.hasUpdate)
        XCTAssertEqual(sword.dlcCount, 2)

        let s2 = try XCTUnwrap(groups.first { $0.baseTitleID == "0400486024DEC000" })
        XCTAssertFalse(s2.requiresProdKeys)
    }

    func testArchitectureLayerBoundariesAndFileLineLimits() throws {
        let sourcesRoot = repoRootURL()
            .appendingPathComponent("frontend/Sources", isDirectory: true)
        let forbiddenImportsByLayer: [String: [String]] = [
            "CastNXCore": ["SwiftUI", "AppKit", "CastNXModel", "CastNXLauncher", "CastNXApp"],
            "CastNXModel": ["SwiftUI", "AppKit", "CastNXLauncher", "CastNXApp"],
            "CastNXLauncher": ["CastNXApp"],
        ]

        let fm = FileManager.default
        let enumerator = try XCTUnwrap(fm.enumerator(at: sourcesRoot, includingPropertiesForKeys: nil))
        var checkedCount = 0
        for case let fileURL as URL in enumerator where fileURL.pathExtension == "swift" {
            checkedCount += 1
            let content = try String(contentsOf: fileURL, encoding: .utf8)
            let lines = content.components(separatedBy: .newlines)
            XCTAssertLessThanOrEqual(lines.count, 800, "\(fileURL.lastPathComponent) exceeds 800-line CI limit")

            let rel = fileURL.path.replacingOccurrences(of: sourcesRoot.path + "/", with: "")
            let layer = rel.split(separator: "/").first.map(String.init) ?? ""
            if let forbidden = forbiddenImportsByLayer[layer] {
                for line in lines {
                    let trimmed = line.trimmingCharacters(in: .whitespaces)
                    for mod in forbidden {
                        XCTAssertFalse(
                            trimmed == "import \(mod)" || trimmed.hasPrefix("import \(mod)."),
                            "Layer violation: \(rel) must not import \(mod)"
                        )
                    }
                }
            }
        }
        XCTAssertGreaterThanOrEqual(checkedCount, 10)
    }
}
