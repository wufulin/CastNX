import CastNXCore
import Combine
import Foundation

/// Tracks pinned `droidplay-core` engine sync status, `prod.keys` validation,
/// persistent Android signing key backup confirmation (D-004), and export directory preferences.
@MainActor
public final class EngineStatusStore: ObservableObject {
    @Published public private(set) var syncState: EngineSyncState = .missingEngine(pin: "")
    @Published public private(set) var hasProdKeys: Bool = false
    @Published public private(set) var prodKeysValidation: ProdKeysValidationResult?
    @Published public private(set) var keystoreStatus: KeystoreBackupStatus = KeystoreBackupStatus(keystoreExists: false)
    @Published public private(set) var buildSeedCount: Int = 0
    @Published public private(set) var exportRootDirectory: URL
    @Published public private(set) var lastToolchainReport: ToolchainReport?

    public let paths: CastNXPaths
    public let repoRoot: URL?
    private let fileManager: FileManager
    private let keystoreManager: KeystoreManager
    private let runner: any CommandRunning

    public init(
        paths: CastNXPaths,
        repoRoot: URL? = nil,
        fileManager: FileManager = .default,
        runner: any CommandRunning = SystemCommandRunner()
    ) {
        self.paths = paths
        self.repoRoot = repoRoot ?? Self.discoverRepoRoot(fileManager: fileManager)
        self.fileManager = fileManager
        self.runner = runner
        self.keystoreManager = KeystoreManager(paths: paths, runner: runner)
        let prefs = keystoreManager.loadPreferences(fileManager: fileManager)
        if let custom = prefs.customExportDirectory, !custom.isEmpty {
            self.exportRootDirectory = URL(fileURLWithPath: custom, isDirectory: true)
        } else {
            self.exportRootDirectory = paths.exportsDirectory
        }
    }

    public var engineDirectory: URL? {
        repoRoot?.appendingPathComponent(BrandConfig.engineDirectoryName, isDirectory: true)
    }

    public func refresh() {
        if let root = repoRoot {
            syncState = EngineLayout.inspect(repoRoot: root)
        } else {
            syncState = .invalidRepository(reason: "未配置 CastNX 引擎仓库路径")
        }

        if fileManager.fileExists(atPath: paths.prodKeysFile.path) {
            let validation = ProdKeysValidator.validate(fileURL: paths.prodKeysFile)
            prodKeysValidation = validation
            hasProdKeys = validation.isValid
        } else {
            prodKeysValidation = nil
            hasProdKeys = false
        }

        keystoreStatus = keystoreManager.currentStatus(fileManager: fileManager)

        if let seedDirs = try? fileManager.contentsOfDirectory(
            at: paths.buildSeedsDirectory,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) {
            buildSeedCount = seedDirs.filter {
                fileManager.fileExists(atPath: $0.appendingPathComponent("seed.json").path)
            }.count
        } else {
            buildSeedCount = 0
        }
    }

    @discardableResult
    public func importProdKeys(from sourceURL: URL) throws -> ProdKeysValidationResult {
        let result = ProdKeysValidator.validate(fileURL: sourceURL)
        prodKeysValidation = result
        guard result.isValid else {
            throw ProdKeysImportError.invalidKeys(result.failureReason ?? "prod.keys 校验未通过")
        }
        try fileManager.createDirectory(at: paths.keysDirectory, withIntermediateDirectories: true)
        let data = try Data(contentsOf: sourceURL)
        try data.write(to: paths.prodKeysFile, options: [.atomic])
        try? fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: paths.prodKeysFile.path)
        hasProdKeys = true
        return result
    }

    public func recordKeystoreBackupConfirmed(fingerprintSHA256: String, backupLocationHint: String, date: Date = Date()) {
        let ksExists = fileManager.fileExists(atPath: paths.defaultKeystoreFile.path)
        if ksExists {
            var prefs = keystoreManager.loadPreferences(fileManager: fileManager)
            prefs.keystoreBackupConfirmedAt = date
            prefs.keystoreBackupLocation = backupLocationHint
            prefs.keystoreFingerprintSHA256 = fingerprintSHA256
            try? keystoreManager.savePreferences(prefs, fileManager: fileManager)
        }
        keystoreStatus = KeystoreBackupStatus(
            keystoreExists: ksExists,
            fingerprintSHA256: fingerprintSHA256,
            backupConfirmedAt: ksExists ? date : nil,
            backupLocationHint: backupLocationHint
        )
    }

    @discardableResult
    public func generateAndBackupKeystore(
        to backupDirectory: URL,
        locationLabel: String? = nil,
        keytoolPath: String? = nil
    ) async throws -> KeystoreBackupStatus {
        let updated = try await keystoreManager.generateAndBackup(
            to: backupDirectory,
            locationLabel: locationLabel,
            keytoolPath: keytoolPath
        )
        keystoreStatus = updated
        return updated
    }

    @discardableResult
    public func importExistingKeystore(from sourceURL: URL, backupAcknowledged: Bool) throws -> KeystoreBackupStatus {
        let updated = try keystoreManager.importExisting(
            from: sourceURL,
            backupAcknowledged: backupAcknowledged,
            fileManager: fileManager
        )
        keystoreStatus = updated
        return updated
    }

    public func setExportRootDirectory(_ url: URL) {
        exportRootDirectory = url.standardizedFileURL
        var prefs = keystoreManager.loadPreferences(fileManager: fileManager)
        prefs.customExportDirectory = exportRootDirectory.path
        try? keystoreManager.savePreferences(prefs, fileManager: fileManager)
    }

    public func probeToolchain(forMac: Bool, forAndroid: Bool, forIOS: Bool = false, needsNsz: Bool) async -> ToolchainReport {
        let probe = ToolchainProbe(paths: paths, repoRoot: repoRoot, runner: runner)
        let report = await probe.probe(forMac: forMac, forAndroid: forAndroid, forIOS: forIOS, needsNszDecompressor: needsNsz)
        lastToolchainReport = report
        return report
    }

    public func repairToolchain(_ kind: ToolchainFixKind) async -> CommandResult {
        let probe = ToolchainProbe(paths: paths, repoRoot: repoRoot, runner: runner)
        let result = await probe.runFix(kind)
        refresh()
        return result
    }

    public static func discoverRepoRoot(fileManager: FileManager = .default) -> URL? {
        if let envRoot = ProcessInfo.processInfo.environment["CASTNX_REPO_ROOT"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !envRoot.isEmpty {
            let candidate = URL(fileURLWithPath: envRoot, isDirectory: true)
            if isRepoRoot(candidate, fileManager: fileManager) {
                return candidate
            }
        }
        let searchStarts: [URL] = [
            URL(fileURLWithPath: fileManager.currentDirectoryPath, isDirectory: true),
            Bundle.main.bundleURL,
            URL(fileURLWithPath: #filePath).deletingLastPathComponent(),
        ]
        for start in searchStarts {
            var cur = start.standardizedFileURL
            for _ in 0..<8 {
                if isRepoRoot(cur, fileManager: fileManager) {
                    return cur
                }
                let parent = cur.deletingLastPathComponent()
                if parent.path == cur.path { break }
                cur = parent
            }
        }
        return nil
    }

    private static func isRepoRoot(_ dir: URL, fileManager: FileManager) -> Bool {
        fileManager.fileExists(atPath: dir.appendingPathComponent(BrandConfig.upstreamPinFilename).path)
            && fileManager.fileExists(atPath: dir.appendingPathComponent("patches/series").path)
    }
}

public enum ProdKeysImportError: Error, LocalizedError, Equatable, Sendable {
    case invalidKeys(String)

    public var errorDescription: String? {
        switch self {
        case .invalidKeys(let reason): return reason
        }
    }
}
