import CryptoKit
import Foundation

/// Persistent user preferences stored at `~/Library/Application Support/CastNX/config/preferences.json`.
public struct CastNXPreferences: Codable, Equatable, Sendable {
    public var keystoreBackupConfirmedAt: Date?
    public var keystoreBackupLocation: String?
    public var keystoreFingerprintSHA256: String?
    public var customExportDirectory: String?

    public init(
        keystoreBackupConfirmedAt: Date? = nil,
        keystoreBackupLocation: String? = nil,
        keystoreFingerprintSHA256: String? = nil,
        customExportDirectory: String? = nil
    ) {
        self.keystoreBackupConfirmedAt = keystoreBackupConfirmedAt
        self.keystoreBackupLocation = keystoreBackupLocation
        self.keystoreFingerprintSHA256 = keystoreFingerprintSHA256
        self.customExportDirectory = customExportDirectory
    }
}

public struct BackupLocationSuggestion: Identifiable, Equatable, Sendable {
    public var id: String { url.path }
    public let label: String
    public let url: URL
    public let requiresPickerApproval: Bool

    public init(label: String, url: URL, requiresPickerApproval: Bool = false) {
        self.label = label
        self.url = url
        self.requiresPickerApproval = requiresPickerApproval
    }
}

public enum KeystoreManagerError: Error, LocalizedError, Equatable, Sendable {
    case backupAcknowledgementRequired
    case sourceFileInvalid(String)
    case keytoolMissing
    case keytoolFailed(String)
    case backupVerificationFailed

    public var errorDescription: String? {
        switch self {
        case .backupAcknowledgementRequired:
            return "请先勾选确认你已在安全位置保留了该密钥的备份"
        case .sourceFileInvalid(let reason):
            return "密钥文件无效：\(reason)"
        case .keytoolMissing:
            return "未找到签名密钥生成工具（openssl 或 keytool）"
        case .keytoolFailed(let detail):
            return "生成签名密钥失败：\(detail)"
        case .backupVerificationFailed:
            return "备份副本校验未通过，请重试或更换备份目录"
        }
    }
}

/// Implements the D-004 mandatory Android signing key generation/import & backup gate (`P1.5`).
public struct KeystoreManager: Sendable {
    public let paths: CastNXPaths
    public let runner: any CommandRunning

    public init(paths: CastNXPaths = .resolved(), runner: any CommandRunning = SystemCommandRunner()) {
        self.paths = paths
        self.runner = runner
    }

    public func loadPreferences(fileManager: FileManager = .default) -> CastNXPreferences {
        guard fileManager.fileExists(atPath: paths.preferencesFile.path),
              let data = try? Data(contentsOf: paths.preferencesFile) else {
            return CastNXPreferences()
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode(CastNXPreferences.self, from: data)) ?? CastNXPreferences()
    }

    public func savePreferences(_ prefs: CastNXPreferences, fileManager: FileManager = .default) throws {
        try fileManager.createDirectory(at: paths.configDirectory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(prefs)
        try data.write(to: paths.preferencesFile, options: [.atomic])
    }

    public func currentStatus(fileManager: FileManager = .default) -> KeystoreBackupStatus {
        let prefs = loadPreferences(fileManager: fileManager)
        let exists = fileManager.fileExists(atPath: paths.defaultKeystoreFile.path)
        return KeystoreBackupStatus(
            keystoreExists: exists,
            fingerprintSHA256: exists ? prefs.keystoreFingerprintSHA256 : nil,
            backupConfirmedAt: exists ? prefs.keystoreBackupConfirmedAt : nil,
            backupLocationHint: exists ? prefs.keystoreBackupLocation : nil
        )
    }

    /// Generates `config/keystore/castnx-user.p12` (if absent), writes a byte-verified backup copy
    /// to `backupDirectory`, and persists confirmation in `config/preferences.json`.
    public func generateAndBackup(
        to backupDirectory: URL,
        locationLabel: String? = nil,
        keytoolPath: String? = nil
    ) async throws -> KeystoreBackupStatus {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: paths.keystoreDirectory, withIntermediateDirectories: true)
        let ksURL = paths.defaultKeystoreFile

        if !fileManager.fileExists(atPath: ksURL.path) {
            let password = ProcessInfo.processInfo.environment["CASTNX_KEYSTORE_PASS"] ?? "android"
            if let explicitKeytool = keytoolPath {
                try await generateKeystoreWithKeytool(
                    keytool: explicitKeytool,
                    destination: ksURL,
                    password: password,
                    fileManager: fileManager
                )
            } else if let openssl = Self.findOpenSSL(fileManager: fileManager) {
                try await generateKeystoreWithOpenSSL(
                    openssl: openssl,
                    destination: ksURL,
                    password: password,
                    fileManager: fileManager
                )
            } else if let resolvedKeytool = ToolchainProbe(paths: paths, runner: runner).findJDK(fm: fileManager).1 {
                try await generateKeystoreWithKeytool(
                    keytool: resolvedKeytool,
                    destination: ksURL,
                    password: password,
                    fileManager: fileManager
                )
            } else {
                throw KeystoreManagerError.keytoolMissing
            }
            try? fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: ksURL.path)
        }

        let sourceData = try Data(contentsOf: ksURL)
        let digest = sha256Hex(sourceData)

        try fileManager.createDirectory(at: backupDirectory, withIntermediateDirectories: true)
        let backupFile = backupDirectory.appendingPathComponent(BrandConfig.keystoreFilename, isDirectory: false)
        try sourceData.write(to: backupFile, options: [.atomic])
        try? fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: backupFile.path)

        let verifyData = try Data(contentsOf: backupFile)
        guard sha256Hex(verifyData) == digest else {
            throw KeystoreManagerError.backupVerificationFailed
        }

        var prefs = loadPreferences(fileManager: fileManager)
        let now = Date()
        let hint = locationLabel ?? backupDirectory.path
        prefs.keystoreBackupConfirmedAt = now
        prefs.keystoreBackupLocation = hint
        prefs.keystoreFingerprintSHA256 = digest
        try savePreferences(prefs, fileManager: fileManager)

        return KeystoreBackupStatus(
            keystoreExists: true,
            fingerprintSHA256: digest,
            backupConfirmedAt: now,
            backupLocationHint: hint
        )
    }

    /// Imports an existing `.p12` / `.jks` keystore into CastNX's isolated keystore path.
    /// Strictly rejects completion unless `backupAcknowledged == true` (D-004).
    public func importExisting(
        from sourceURL: URL,
        backupAcknowledged: Bool,
        fileManager: FileManager = .default
    ) throws -> KeystoreBackupStatus {
        guard backupAcknowledged else {
            throw KeystoreManagerError.backupAcknowledgementRequired
        }
        let ext = sourceURL.pathExtension.lowercased()
        guard ext == "p12" || ext == "jks" || ext == "keystore" || ext == "json" else {
            throw KeystoreManagerError.sourceFileInvalid("仅支持 .p12、.jks 或 .json 密钥文件")
        }
        guard fileManager.fileExists(atPath: sourceURL.path) else {
            throw KeystoreManagerError.sourceFileInvalid("文件不存在")
        }
        let data = try Data(contentsOf: sourceURL)
        guard !data.isEmpty else {
            throw KeystoreManagerError.sourceFileInvalid("文件内容为空")
        }

        try fileManager.createDirectory(at: paths.keystoreDirectory, withIntermediateDirectories: true)
        try data.write(to: paths.defaultKeystoreFile, options: [.atomic])
        try? fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: paths.defaultKeystoreFile.path)

        let digest = sha256Hex(data)
        var prefs = loadPreferences(fileManager: fileManager)
        let now = Date()
        let hint = "已从 \(sourceURL.lastPathComponent) 导入（用户已确认留有备份）"
        prefs.keystoreBackupConfirmedAt = now
        prefs.keystoreBackupLocation = hint
        prefs.keystoreFingerprintSHA256 = digest
        try savePreferences(prefs, fileManager: fileManager)

        return KeystoreBackupStatus(
            keystoreExists: true,
            fingerprintSHA256: digest,
            backupConfirmedAt: now,
            backupLocationHint: hint
        )
    }

    /// Discovers real local backup destinations (iCloud Drive + mounted external volumes).
    public static func suggestedBackupLocations(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        fileManager: FileManager = .default
    ) -> [BackupLocationSuggestion] {
        var out: [BackupLocationSuggestion] = []
        let icloudDocs = homeDirectory
            .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
        if fileManager.fileExists(atPath: icloudDocs.path) {
            let directlyAccessible = (try? fileManager.contentsOfDirectory(atPath: icloudDocs.path)) != nil
            out.append(BackupLocationSuggestion(
                label: "iCloud 云盘",
                url: icloudDocs.appendingPathComponent("CastNX-Keystore-Backup", isDirectory: true),
                requiresPickerApproval: !directlyAccessible
            ))
        }
        let documentsDir = homeDirectory.appendingPathComponent("Documents", isDirectory: true)
        if fileManager.isWritableFile(atPath: documentsDir.path) {
            out.append(BackupLocationSuggestion(
                label: "文稿目录",
                url: documentsDir.appendingPathComponent("CastNX-Keystore-Backup", isDirectory: true),
                requiresPickerApproval: false
            ))
        }
        let volumesDir = URL(fileURLWithPath: "/Volumes", isDirectory: true)
        if let mounted = try? fileManager.contentsOfDirectory(
            at: volumesDir,
            includingPropertiesForKeys: [.volumeIsInternalKey, .volumeIsReadOnlyKey],
            options: [.skipsHiddenFiles]
        ) {
            for vol in mounted.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                let vals = try? vol.resourceValues(forKeys: [.volumeIsInternalKey, .volumeIsReadOnlyKey])
                if vals?.volumeIsInternal == false, vals?.volumeIsReadOnly != true {
                    out.append(BackupLocationSuggestion(
                        label: "外置硬盘 · \(vol.lastPathComponent)",
                        url: vol.appendingPathComponent("CastNX-Keystore-Backup", isDirectory: true)
                    ))
                }
            }
        }
        return out
    }

    /// Locates system OpenSSL for JDK-free PKCS#12 keystore generation (Phase P2.1).
    public static func findOpenSSL(fileManager: FileManager = .default) -> String? {
        let candidates = ["/usr/bin/openssl", "/opt/homebrew/bin/openssl", "/usr/local/bin/openssl"]
        return candidates.first { fileManager.isExecutableFile(atPath: $0) }
    }

    private func generateKeystoreWithOpenSSL(
        openssl: String,
        destination: URL,
        password: String,
        fileManager: FileManager
    ) async throws {
        let tmpDir = fileManager.temporaryDirectory.appendingPathComponent("castnx-p12-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: tmpDir) }

        let keyPem = tmpDir.appendingPathComponent("key.pem")
        let crtPem = tmpDir.appendingPathComponent("crt.pem")
        let subject = "/\(BrandConfig.keystoreDistinguishedName)"

        let reqRes = await runner.run(
            executable: openssl,
            arguments: [
                "req", "-x509", "-newkey", "rsa:2048", "-nodes",
                "-keyout", keyPem.path,
                "-out", crtPem.path,
                "-days", "10000",
                "-subj", subject,
                "-sha256",
            ],
            timeoutSeconds: 30
        )
        guard reqRes.succeeded else {
            throw KeystoreManagerError.keytoolFailed(reqRes.combinedOutput.trimmingCharacters(in: .whitespacesAndNewlines))
        }

        let p12Res = await runner.run(
            executable: openssl,
            arguments: [
                "pkcs12", "-export",
                "-inkey", keyPem.path,
                "-in", crtPem.path,
                "-out", destination.path,
                "-name", BrandConfig.keystoreAlias,
                "-passout", "pass:\(password)",
            ],
            timeoutSeconds: 30
        )
        guard p12Res.succeeded, fileManager.fileExists(atPath: destination.path) else {
            throw KeystoreManagerError.keytoolFailed(p12Res.combinedOutput.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    private func generateKeystoreWithKeytool(
        keytool: String,
        destination: URL,
        password: String,
        fileManager: FileManager
    ) async throws {
        let res = await runner.run(
            executable: keytool,
            arguments: [
                "-genkeypair",
                "-storetype", "PKCS12",
                "-keystore", destination.path,
                "-storepass", password,
                "-keypass", password,
                "-alias", BrandConfig.keystoreAlias,
                "-keyalg", "RSA",
                "-keysize", "2048",
                "-validity", "10000",
                "-dname", BrandConfig.keystoreDistinguishedName,
            ],
            timeoutSeconds: 30
        )
        guard res.succeeded, fileManager.fileExists(atPath: destination.path) else {
            throw KeystoreManagerError.keytoolFailed(res.combinedOutput.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    private func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
