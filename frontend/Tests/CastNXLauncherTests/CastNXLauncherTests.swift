import CastNXCore
import CastNXLauncher
import CastNXModel
import XCTest

final class CastNXLauncherTests: XCTestCase {
    func testBundledManropeFontLoadsFromModuleBundle() {
        XCTAssertTrue(
            CastNXTypography.isBundledManropeLoaded,
            "Bundled Manrope-Variable.ttf (SIL OFL 1.1) must load cleanly from CastNXLauncher Bundle.module"
        )
        XCTAssertNotNil(CastNXTypography.ctFont(size: 16, weight: .bold))
        XCTAssertNotNil(CastNXTypography.ctFont(size: 34, weight: .heavy))
    }

    func testThemeMetricsMatchDesignTokens() {
        XCTAssertEqual(CastNXTheme.Metrics.defaultWindowWidth, CGFloat(DesignTokens.Window.defaultWidth))
        XCTAssertEqual(CastNXTheme.Metrics.defaultWindowHeight, CGFloat(DesignTokens.Window.defaultHeight))
        XCTAssertEqual(CastNXTheme.Metrics.minWindowWidth, CGFloat(DesignTokens.Window.minWidth))
        XCTAssertEqual(CastNXTheme.Metrics.minWindowHeight, CGFloat(DesignTokens.Window.minHeight))
        XCTAssertEqual(CastNXTheme.Metrics.modalWidth, 560)
    }

    func testS2ArmPortedFilesPreserveApacheLicenseHeader() throws {
        let launcherDir = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/CastNXLauncher", isDirectory: true)

        let portedFiles = [
            "CastNXTheme.swift",
            "LauncherTypography.swift",
            "HomeBackdropView.swift",
            "HomeView.swift",
            "ExportView.swift",
            "ExportSessionView.swift",
            "SessionPlatformCardView.swift",
        ]
        for name in portedFiles {
            let text = try String(contentsOf: launcherDir.appendingPathComponent(name), encoding: .utf8)
            XCTAssertTrue(text.contains("SPDX-License-Identifier: Apache-2.0"), "\(name) must keep Apache-2.0 header")
            XCTAssertTrue(text.contains("Modified for CastNX"), "\(name) must document CastNX modifications")
        }
    }
}
