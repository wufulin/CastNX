import CastNXCore
import Combine
import Foundation

/// Tracks pinned `droidplay-core` engine sync status, `prod.keys` availability, and Android signing key backup readiness.
@MainActor
public final class EngineStatusStore: ObservableObject {
    @Published public private(set) var syncState: EngineSyncState = .missingEngine(pin: "")
    @Published public private(set) var hasProdKeys: Bool = false
    @Published public private(set) var keystoreStatus: KeystoreBackupStatus = KeystoreBackupStatus(keystoreExists: false)
    @Published public private(set) var buildSeedCount: Int = 0

    public let paths: CastNXPaths
    public let repoRoot: URL?
    private let fileManager: FileManager

    public init(paths: CastNXPaths, repoRoot: URL? = nil, fileManager: FileManager = .default) {
        self.paths = paths
        self.repoRoot = repoRoot
        self.fileManager = fileManager
    }

    public func refresh() {
        if let root = repoRoot {
            syncState = EngineLayout.inspect(repoRoot: root)
        } else {
            syncState = .invalidRepository(reason: "未配置 CastNX 引擎仓库路径")
        }

        hasProdKeys = fileManager.fileExists(atPath: paths.prodKeysFile.path)

        let ksExists = fileManager.fileExists(atPath: paths.defaultKeystoreFile.path)
        keystoreStatus = KeystoreBackupStatus(
            keystoreExists: ksExists,
            fingerprintSHA256: keystoreStatus.fingerprintSHA256,
            backupConfirmedAt: ksExists ? keystoreStatus.backupConfirmedAt : nil,
            backupLocationHint: ksExists ? keystoreStatus.backupLocationHint : nil
        )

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

    public func recordKeystoreBackupConfirmed(fingerprintSHA256: String, backupLocationHint: String, date: Date = Date()) {
        let ksExists = fileManager.fileExists(atPath: paths.defaultKeystoreFile.path)
        keystoreStatus = KeystoreBackupStatus(
            keystoreExists: ksExists,
            fingerprintSHA256: fingerprintSHA256,
            backupConfirmedAt: ksExists ? date : nil,
            backupLocationHint: backupLocationHint
        )
    }
}
