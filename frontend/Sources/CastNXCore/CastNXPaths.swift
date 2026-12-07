import Foundation

/// Isolated CastNX macOS directory hierarchy (`~/Library/Application Support/CastNX/`).
///
/// Matches `docs/00-master-architecture.md` §5 and never touches upstream or sibling app directories.
public struct CastNXPaths: Sendable, Equatable {
    public let root: URL

    public init(root: URL) {
        self.root = root.standardizedFileURL
    }

    public static func resolved(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> CastNXPaths {
        if let override = environment["CASTNX_DATA_DIR"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !override.isEmpty {
            let expanded = (override as NSString).expandingTildeInPath
            return CastNXPaths(root: URL(fileURLWithPath: expanded, isDirectory: true))
        }
        let appSupport = homeDirectory
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Application Support", isDirectory: true)
            .appendingPathComponent(BrandConfig.dataDirectoryName, isDirectory: true)
        return CastNXPaths(root: appSupport)
    }

    public var configDirectory: URL { root.appendingPathComponent("config", isDirectory: true) }
    public var preferencesFile: URL { configDirectory.appendingPathComponent("preferences.json", isDirectory: false) }
    public var keystoreDirectory: URL { configDirectory.appendingPathComponent("keystore", isDirectory: true) }
    public var defaultKeystoreFile: URL { keystoreDirectory.appendingPathComponent(BrandConfig.keystoreFilename, isDirectory: false) }

    public var keysDirectory: URL { root.appendingPathComponent("keys", isDirectory: true) }
    public var prodKeysFile: URL { keysDirectory.appendingPathComponent("prod.keys", isDirectory: false) }

    public var libraryDirectory: URL { root.appendingPathComponent("library", isDirectory: true) }
    public var catalogFile: URL { libraryDirectory.appendingPathComponent("catalog.json", isDirectory: false) }
    public var coversDirectory: URL { libraryDirectory.appendingPathComponent("covers", isDirectory: true) }

    public var enginesDirectory: URL { root.appendingPathComponent("engines", isDirectory: true) }
    public var arm64EngineDirectory: URL { enginesDirectory.appendingPathComponent("arm64", isDirectory: true) }
    public var tunedEnginesDirectory: URL { enginesDirectory.appendingPathComponent("tuned", isDirectory: true) }

    public var toolchainsDirectory: URL { root.appendingPathComponent("toolchains", isDirectory: true) }
    public var buildSeedsDirectory: URL { root.appendingPathComponent("build-seeds", isDirectory: true) }

    public var exportsDirectory: URL { root.appendingPathComponent("exports", isDirectory: true) }
    public var macExportsDirectory: URL { exportsDirectory.appendingPathComponent("mac", isDirectory: true) }
    public var androidExportsDirectory: URL { exportsDirectory.appendingPathComponent("android", isDirectory: true) }
    public var iosExportsDirectory: URL { exportsDirectory.appendingPathComponent("ios", isDirectory: true) }

    public var iosShellDirectory: URL { root.appendingPathComponent("ios-shell", isDirectory: true) }
    public var iosShellStateFile: URL { iosShellDirectory.appendingPathComponent("shell.json", isDirectory: false) }
    public var iosShellFrameworksDirectory: URL { iosShellDirectory.appendingPathComponent("frameworks", isDirectory: true) }
    public var iosShellImagesDirectory: URL { iosShellDirectory.appendingPathComponent("images", isDirectory: true) }
    public var iosShellProjectDirectory: URL { iosShellDirectory.appendingPathComponent("project", isDirectory: true) }
    public var iosShellDerivedDataDirectory: URL { iosShellDirectory.appendingPathComponent("derived-data", isDirectory: true) }

    public var savesDirectory: URL { root.appendingPathComponent("saves", isDirectory: true) }

    public func buildSeedDirectory(for titleID: String) throws -> URL {
        let tid = try BrandConfig.normalizeTitleID(titleID)
        return buildSeedsDirectory.appendingPathComponent(tid, isDirectory: true)
    }

    public func saveDirectory(for titleID: String) throws -> URL {
        let tid = try BrandConfig.normalizeTitleID(titleID)
        return savesDirectory.appendingPathComponent(tid, isDirectory: true)
    }

    /// Actual macOS host `DM_SAVE` directory (`saves/<TID>/save/`) created by `dm/mac/launcher.c`.
    /// Distinct from sibling `pso_archive/`, `pso_user.tsv`, `temp/`, and `phone-backups/` inside `DM_ROOT`.
    public func macAccountSaveDirectory(for titleID: String) throws -> URL {
        try saveDirectory(for: titleID).appendingPathComponent("save", isDirectory: true)
    }

    /// Optional macOS device save directory (`saves/<TID>/save_device/`, `<DM_SAVE>_device` in `hle_fs.c`).
    public func macDeviceSaveDirectory(for titleID: String) throws -> URL {
        try saveDirectory(for: titleID).appendingPathComponent("save_device", isDirectory: true)
    }

    public func androidExportDirectory(for titleID: String) throws -> URL {
        let tid = try BrandConfig.normalizeTitleID(titleID)
        return androidExportsDirectory.appendingPathComponent(tid, isDirectory: true)
    }

    public func ensureBaseDirectories(fileManager: FileManager = .default) throws {
        let dirs = [
            configDirectory,
            keystoreDirectory,
            keysDirectory,
            libraryDirectory,
            coversDirectory,
            arm64EngineDirectory,
            tunedEnginesDirectory,
            toolchainsDirectory,
            buildSeedsDirectory,
            macExportsDirectory,
            androidExportsDirectory,
            iosExportsDirectory,
            iosShellDirectory,
            iosShellFrameworksDirectory,
            iosShellImagesDirectory,
            savesDirectory,
        ]
        for dir in dirs {
            try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        }
    }
}
