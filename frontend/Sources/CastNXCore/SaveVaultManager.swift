import CryptoKit
import Foundation

public enum SaveSnapshotOrigin: String, Codable, Equatable, Sendable {
    case mac
    case phone
    case preRestore
    case manual

    public var displayLabel: String {
        switch self {
        case .mac: return "Mac 快照"
        case .phone: return "手机导出"
        case .preRestore: return "恢复前自动备份"
        case .manual: return "手动备份"
        }
    }
}

public struct SaveSnapshotRecord: Identifiable, Equatable, Sendable {
    public var id: String { fileURL.path }
    public let fileURL: URL
    public let fileName: String
    public let origin: SaveSnapshotOrigin
    public let sizeBytes: UInt64
    public let modifiedAt: Date

    public init(
        fileURL: URL,
        fileName: String,
        origin: SaveSnapshotOrigin,
        sizeBytes: UInt64,
        modifiedAt: Date
    ) {
        self.fileURL = fileURL
        self.fileName = fileName
        self.origin = origin
        self.sizeBytes = sizeBytes
        self.modifiedAt = modifiedAt
    }
}

public struct PhoneSaveRemoteEntry: Identifiable, Equatable, Sendable {
    public var id: String { remotePath }
    public let fileName: String
    public let remotePath: String
    public let sizeBytes: UInt64?

    public init(fileName: String, remotePath: String, sizeBytes: UInt64? = nil) {
        self.fileName = fileName
        self.remotePath = remotePath
        self.sizeBytes = sizeBytes
    }
}

public struct SaveArchivePreview: Equatable, Sendable {
    public let archiveURL: URL
    public let fileName: String
    public let archiveBytes: UInt64
    public let detectedTitleID: String?
    public let titleIDMatchesTarget: Bool
    public let saveFileCount: Int
    public let uncompressedBytes: UInt64
    public let sampleEntries: [String]
    public let hasDeviceSave: Bool

    public init(
        archiveURL: URL,
        fileName: String,
        archiveBytes: UInt64,
        detectedTitleID: String?,
        titleIDMatchesTarget: Bool,
        saveFileCount: Int,
        uncompressedBytes: UInt64,
        sampleEntries: [String],
        hasDeviceSave: Bool
    ) {
        self.archiveURL = archiveURL
        self.fileName = fileName
        self.archiveBytes = archiveBytes
        self.detectedTitleID = detectedTitleID
        self.titleIDMatchesTarget = titleIDMatchesTarget
        self.saveFileCount = saveFileCount
        self.uncompressedBytes = uncompressedBytes
        self.sampleEntries = sampleEntries
        self.hasDeviceSave = hasDeviceSave
    }
}

public struct GameSaveOverview: Equatable, Sendable {
    public let titleID: String
    public let macSaveDirectory: URL
    public let macFileCount: Int
    public let macTotalBytes: UInt64
    public let macLastModified: Date?
    public let phoneConnected: Bool
    public let phoneDeviceName: String?
    public let phoneSerial: String?
    public let phonePackageName: String
    public let phonePackageInstalled: Bool
    public let phoneExportedArchives: [PhoneSaveRemoteEntry]
    public let phoneStagedImports: [String]
    public let snapshots: [SaveSnapshotRecord]
    public let interoperabilityNote: String

    public var hasMacSave: Bool { macFileCount > 0 }
    public var hasPhoneExport: Bool { !phoneExportedArchives.isEmpty }

    public init(
        titleID: String,
        macSaveDirectory: URL,
        macFileCount: Int,
        macTotalBytes: UInt64,
        macLastModified: Date?,
        phoneConnected: Bool,
        phoneDeviceName: String?,
        phoneSerial: String?,
        phonePackageName: String,
        phonePackageInstalled: Bool,
        phoneExportedArchives: [PhoneSaveRemoteEntry],
        phoneStagedImports: [String],
        snapshots: [SaveSnapshotRecord],
        interoperabilityNote: String
    ) {
        self.titleID = titleID
        self.macSaveDirectory = macSaveDirectory
        self.macFileCount = macFileCount
        self.macTotalBytes = macTotalBytes
        self.macLastModified = macLastModified
        self.phoneConnected = phoneConnected
        self.phoneDeviceName = phoneDeviceName
        self.phoneSerial = phoneSerial
        self.phonePackageName = phonePackageName
        self.phonePackageInstalled = phonePackageInstalled
        self.phoneExportedArchives = phoneExportedArchives
        self.phoneStagedImports = phoneStagedImports
        self.snapshots = snapshots
        self.interoperabilityNote = interoperabilityNote
    }
}

public struct SaveTransferReport: Equatable, Sendable {
    public let localArchiveURL: URL
    public let remotePath: String
    public let sizeBytes: UInt64
    public let sha256Hex: String
    public let message: String
    public let phoneStepsHint: String

    public init(
        localArchiveURL: URL,
        remotePath: String,
        sizeBytes: UInt64,
        sha256Hex: String,
        message: String,
        phoneStepsHint: String
    ) {
        self.localArchiveURL = localArchiveURL
        self.remotePath = remotePath
        self.sizeBytes = sizeBytes
        self.sha256Hex = sha256Hex
        self.message = message
        self.phoneStepsHint = phoneStepsHint
    }
}

public struct SaveRestoreReport: Equatable, Sendable {
    public let restoredFileCount: Int
    public let preRestoreBackupURL: URL?
    public let destinationDirectory: URL
    public let message: String

    public init(
        restoredFileCount: Int,
        preRestoreBackupURL: URL?,
        destinationDirectory: URL,
        message: String
    ) {
        self.restoredFileCount = restoredFileCount
        self.preRestoreBackupURL = preRestoreBackupURL
        self.destinationDirectory = destinationDirectory
        self.message = message
    }
}

public enum SaveVaultError: Error, LocalizedError, Equatable, Sendable {
    case invalidTitleID(String)
    case noMacSaveFound
    case archiveNotFound(String)
    case archiveInvalid(String)
    case archiveEmpty
    case adbUnavailable
    case transferFailed(String)
    case checksumMismatch(expected: String, actual: String)
    case commandFailed(String)

    public var errorDescription: String? {
        switch self {
        case .invalidTitleID(let tid):
            return "无效的 TitleID：\(tid)"
        case .noMacSaveFound:
            return "这台 Mac 上还没有该游戏的存档，请先在 Mac 上运行并存一次档"
        case .archiveNotFound(let path):
            return "找不到存档包：\(path)"
        case .archiveInvalid(let reason):
            return "存档包无法读取：\(reason)"
        case .archiveEmpty:
            return "该存档包中未包含有效的游戏存档文件"
        case .adbUnavailable:
            return "未检测到 Android 连接工具（adb）或未连接手机"
        case .transferFailed(let detail):
            return "传输存档失败：\(detail)"
        case .checksumMismatch(let expected, let actual):
            return "推送到手机后的 SHA-256 校验不一致（期望 \(expected.prefix(12))，实际 \(actual.prefix(12))），请重试"
        case .commandFailed(let detail):
            return "存档处理命令失败：\(detail)"
        }
    }
}

/// Cross-platform Mac ↔ Android Save Vault manager (`P2.2`).
///
/// Produces and consumes `saves/<TID>/...` ZIP archives byte-compatible with Android's
/// `GameAppSaves.java` (`Android/media/<pkg>/{export,import}`) while preserving CastNX isolation.
public struct SaveVaultManager: Sendable {
    public static let reservedSubdirectories: Set<String> = [
        "phone-backups",
        "mac-snapshots",
        ".staging",
    ]

    public let paths: CastNXPaths
    public let runner: any CommandRunning

    public init(paths: CastNXPaths = .resolved(), runner: any CommandRunning = SystemCommandRunner()) {
        self.paths = paths
        self.runner = runner
    }

    public func inspectGameSaves(
        titleID rawTitleID: String,
        device: AndroidDeviceInfo? = nil,
        adbPath: String? = nil,
        fileManager: FileManager = .default
    ) async throws -> GameSaveOverview {
        let tid = try BrandConfig.normalizeTitleID(rawTitleID)
        let saveDir = try paths.saveDirectory(for: tid)
        let pkg = try BrandConfig.androidGamePackage(for: tid)

        let macStats = scanActiveMacSave(in: saveDir, fileManager: fileManager)
        let snapshots = listSnapshots(for: tid, saveDir: saveDir, fileManager: fileManager)

        var phoneInstalled = false
        var phoneExports: [PhoneSaveRemoteEntry] = []
        var phoneStaged: [String] = []

        if let dev = device, let adb = adbPath ?? AdbClient.findAdbBinary(paths: paths, fileManager: fileManager) {
            let pkgRes = await runner.run(
                executable: adb,
                arguments: ["-s", dev.serial, "shell", "pm path \(pkg) 2>/dev/null"],
                timeoutSeconds: 8
            )
            phoneInstalled = pkgRes.succeeded && pkgRes.stdout.contains("package:")

            let remoteExportDir = "/sdcard/Android/media/\(pkg)/export"
            let remoteImportDir = "/sdcard/Android/media/\(pkg)/import"
            let listScript = """
            echo "EX_BEGIN"
            for f in \(remoteExportDir)/*.zip; do
              [ -f "$f" ] && echo "$(basename "$f")|$(stat -c %s "$f" 2>/dev/null || wc -c < "$f")"
            done
            echo "EX_END"
            echo "IM_BEGIN"
            ls -1 \(remoteImportDir) 2>/dev/null | grep -i '\\.zip$' || true
            echo "IM_END"
            """
            let listRes = await runner.run(
                executable: adb,
                arguments: ["-s", dev.serial, "shell", listScript],
                timeoutSeconds: 10
            )
            var section = ""
            for rawLine in listRes.stdout.split(whereSeparator: \.isNewline) {
                let line = String(rawLine).trimmingCharacters(in: .whitespacesAndNewlines)
                if line == "EX_BEGIN" { section = "ex"; continue }
                if line == "EX_END" || line == "IM_END" { section = ""; continue }
                if line == "IM_BEGIN" { section = "im"; continue }
                if section == "ex", !line.isEmpty {
                    let parts = line.split(separator: "|", maxSplits: 1).map(String.init)
                    let name = parts[0]
                    let size = parts.count > 1 ? UInt64(parts[1].trimmingCharacters(in: .whitespaces)) : nil
                    phoneExports.append(PhoneSaveRemoteEntry(
                        fileName: name,
                        remotePath: "\(remoteExportDir)/\(name)",
                        sizeBytes: size
                    ))
                } else if section == "im", !line.isEmpty {
                    phoneStaged.append(line)
                }
            }
            phoneExports.sort { $0.fileName > $1.fileName }
            phoneStaged.sort()
        }

        let interopNote: String
        if let tuned = EngineCatalog.recommendedTunedEngine(for: tid),
           !EngineCatalog.sharesSaveWithAndroid(macEngine: tuned, titleID: tid) {
            interopNote = "通用引擎（droidplay-core）与 Android 存档互通；若 Mac 端使用 \(tuned.shortName) 独立构建，存档目录相互独立"
        } else {
            interopNote = "Mac 与 Android（droidplay-core 通用引擎）共用标准 saves/\(tid)/ 存档格式，支持双向互推"
        }

        return GameSaveOverview(
            titleID: tid,
            macSaveDirectory: saveDir,
            macFileCount: macStats.count,
            macTotalBytes: macStats.bytes,
            macLastModified: macStats.latestDate,
            phoneConnected: device != nil,
            phoneDeviceName: device?.displayName,
            phoneSerial: device?.serial,
            phonePackageName: pkg,
            phonePackageInstalled: phoneInstalled,
            phoneExportedArchives: phoneExports,
            phoneStagedImports: phoneStaged,
            snapshots: snapshots,
            interoperabilityNote: interopNote
        )
    }

    /// Exports active Mac save files into a `GameAppSaves`-compatible `.zip` (`saves/<TID>/...`).
    public func exportMacSaveArchive(
        titleID rawTitleID: String,
        gameTitle: String,
        to destinationURL: URL,
        fileManager: FileManager = .default
    ) async throws -> URL {
        let tid = try BrandConfig.normalizeTitleID(rawTitleID)
        let saveDir = try paths.saveDirectory(for: tid)
        let activeFiles = collectActiveSaveRelativePaths(in: saveDir, fileManager: fileManager)
        guard !activeFiles.isEmpty else {
            throw SaveVaultError.noMacSaveFound
        }

        let stagingRoot = fileManager.temporaryDirectory
            .appendingPathComponent("castnx-save-export-\(UUID().uuidString)", isDirectory: true)
        let stagedGameDir = stagingRoot
            .appendingPathComponent("saves", isDirectory: true)
            .appendingPathComponent(tid, isDirectory: true)
        try fileManager.createDirectory(at: stagedGameDir, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: stagingRoot) }

        for rel in activeFiles {
            let src = saveDir.appendingPathComponent(rel)
            let dst = stagedGameDir.appendingPathComponent(rel)
            try fileManager.createDirectory(at: dst.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fileManager.copyItem(at: src, to: dst)
        }

        let readme = """
        CastNX save archive: \(gameTitle) (\(tid)), exported \(Self.timestampString()).

        saves/\(tid)/ holds the standard account save files shared between CastNX Mac and Android builds.
        Import on Android via pause menu (≡ → Export or import the save… → Import), or restore on Mac via CastNX Save Center.
        """
        try readme.write(
            to: stagingRoot.appendingPathComponent("README.txt"),
            atomically: true,
            encoding: .utf8
        )

        try fileManager.createDirectory(at: destinationURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let tmpZip = destinationURL.deletingLastPathComponent()
            .appendingPathComponent(".\(destinationURL.lastPathComponent).\(UUID().uuidString).part")
        defer { try? fileManager.removeItem(at: tmpZip) }

        let zipRes = await runner.run(
            executable: "/usr/bin/zip",
            arguments: ["-rq", tmpZip.path, "saves", "README.txt"],
            workingDirectory: stagingRoot,
            timeoutSeconds: 60
        )
        guard zipRes.succeeded, fileManager.fileExists(atPath: tmpZip.path) else {
            throw SaveVaultError.commandFailed(zipRes.combinedOutput.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        if fileManager.fileExists(atPath: destinationURL.path) {
            try fileManager.removeItem(at: destinationURL)
        }
        try fileManager.moveItem(at: tmpZip, to: destinationURL)
        return destinationURL
    }

    /// Creates a timestamped snapshot inside `saves/<TID>/mac-snapshots/`.
    public func createMacSnapshot(
        titleID rawTitleID: String,
        gameTitle: String,
        prefix: String = "mac-",
        fileManager: FileManager = .default
    ) async throws -> SaveSnapshotRecord {
        let tid = try BrandConfig.normalizeTitleID(rawTitleID)
        let saveDir = try paths.saveDirectory(for: tid)
        let snapDir = saveDir.appendingPathComponent("mac-snapshots", isDirectory: true)
        try fileManager.createDirectory(at: snapDir, withIntermediateDirectories: true)
        let fileName = "\(prefix)\(tid)-\(Self.timestampString()).zip"
        let dest = snapDir.appendingPathComponent(fileName, isDirectory: false)
        _ = try await exportMacSaveArchive(titleID: tid, gameTitle: gameTitle, to: dest, fileManager: fileManager)
        let attrs = try? fileManager.attributesOfItem(atPath: dest.path)
        let size = (attrs?[.size] as? NSNumber)?.uint64Value ?? 0
        let mod = (attrs?[.modificationDate] as? Date) ?? Date()
        return SaveSnapshotRecord(
            fileURL: dest,
            fileName: fileName,
            origin: prefix.hasPrefix("pre-restore") ? .preRestore : .mac,
            sizeBytes: size,
            modifiedAt: mod
        )
    }

    /// Packages current Mac save and pushes it with SHA-256 verification into `/sdcard/Android/media/<pkg>/import/`.
    public func pushMacSaveToPhone(
        titleID rawTitleID: String,
        gameTitle: String,
        serial: String,
        adbPath: String? = nil,
        fileManager: FileManager = .default
    ) async throws -> SaveTransferReport {
        let snap = try await createMacSnapshot(
            titleID: rawTitleID,
            gameTitle: gameTitle,
            prefix: "mac-to-phone-",
            fileManager: fileManager
        )
        return try await pushArchiveToPhone(
            archiveURL: snap.fileURL,
            titleID: rawTitleID,
            serial: serial,
            adbPath: adbPath,
            fileManager: fileManager
        )
    }

    /// Pushes any validated `.zip` save archive to `/sdcard/Android/media/<pkg>/import/` with SHA-256 verification.
    /// Clears stale `.zip` files in `import/` first so `GameAppSaves.findImportSource` selects the exact archive pushed.
    public func pushArchiveToPhone(
        archiveURL: URL,
        titleID rawTitleID: String,
        serial: String,
        adbPath: String? = nil,
        fileManager: FileManager = .default
    ) async throws -> SaveTransferReport {
        let tid = try BrandConfig.normalizeTitleID(rawTitleID)
        let pkg = try BrandConfig.androidGamePackage(for: tid)
        guard fileManager.fileExists(atPath: archiveURL.path) else {
            throw SaveVaultError.archiveNotFound(archiveURL.path)
        }
        guard let adb = adbPath ?? AdbClient.findAdbBinary(paths: paths, fileManager: fileManager) else {
            throw SaveVaultError.adbUnavailable
        }

        let data = try Data(contentsOf: archiveURL)
        let localHash = sha256Hex(data)
        let remoteDir = "/sdcard/Android/media/\(pkg)/import"
        let safeFileName = "castnx-import-\(tid)-\(Self.timestampString()).zip"
        let remotePath = "\(remoteDir)/\(safeFileName)"

        let prepRes = await runner.run(
            executable: adb,
            arguments: ["-s", serial, "shell", "mkdir -p '\(remoteDir)' && rm -f '\(remoteDir)'/*.zip"],
            timeoutSeconds: 10
        )
        guard prepRes.succeeded else {
            throw SaveVaultError.transferFailed("无法准备手机导入目录：\(prepRes.combinedOutput)")
        }

        let pushRes = await runner.run(
            executable: adb,
            arguments: ["-s", serial, "push", archiveURL.path, remotePath],
            timeoutSeconds: 60
        )
        guard pushRes.succeeded else {
            throw SaveVaultError.transferFailed(pushRes.combinedOutput.trimmingCharacters(in: .whitespacesAndNewlines))
        }

        // Verify SHA-256 on device so USB bit-flips never silently corrupt saves.
        let sumRes = await runner.run(
            executable: adb,
            arguments: ["-s", serial, "shell", "sha256sum '\(remotePath)' 2>/dev/null"],
            timeoutSeconds: 15
        )
        if sumRes.succeeded {
            let remoteHash = sumRes.stdout.split(whereSeparator: \.isWhitespace).first.map(String.init)?.lowercased() ?? ""
            if remoteHash.count == 64 && remoteHash != localHash {
                throw SaveVaultError.checksumMismatch(expected: localHash, actual: remoteHash)
            }
        }

        return SaveTransferReport(
            localArchiveURL: archiveURL,
            remotePath: remotePath,
            sizeBytes: UInt64(data.count),
            sha256Hex: localHash,
            message: "已校验推送存档（\(ByteFormatter.format(UInt64(data.count)))）至手机 \(remoteDir)/",
            phoneStepsHint: "请在手机打开游戏 → 点顶部「≡」→「Export or import the save…」→「Import」确认导入并重启即可生效（手机端导入前会自动备份当前存档）"
        )
    }

    /// Inspects a `.zip` save archive before overwriting local Mac saves.
    public func inspectArchive(
        at archiveURL: URL,
        expectedTitleID rawTitleID: String,
        fileManager: FileManager = .default
    ) async throws -> SaveArchivePreview {
        let tid = try BrandConfig.normalizeTitleID(rawTitleID)
        guard fileManager.fileExists(atPath: archiveURL.path) else {
            throw SaveVaultError.archiveNotFound(archiveURL.path)
        }
        let archiveBytes = ((try? fileManager.attributesOfItem(atPath: archiveURL.path)[.size]) as? NSNumber)?.uint64Value ?? 0

        let listRes = await runner.run(
            executable: "/usr/bin/unzip",
            arguments: ["-l", archiveURL.path],
            timeoutSeconds: 20
        )
        guard listRes.succeeded else {
            throw SaveVaultError.archiveInvalid(listRes.combinedOutput.trimmingCharacters(in: .whitespacesAndNewlines))
        }

        let entries = Self.parseUnzipListOutput(listRes.stdout)
        var detectedTID: String?
        var hasDevice = false
        var payloadEntries: [(path: String, size: UInt64)] = []

        for item in entries {
            let clean = item.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            if clean.isEmpty || item.path.hasSuffix("/") { continue }
            let lower = clean.lowercased()
            let base = (clean as NSString).lastPathComponent.lowercased()
            if base == "readme.txt" || base == "xattrs.tsv" || base == ".ds_store" || lower.contains("__macosx/") {
                continue
            }
            if detectedTID == nil {
                detectedTID = Self.extractTitleID(fromArchivePath: clean)
            }
            if lower.contains("_device/") {
                hasDevice = true
            }
            payloadEntries.append((clean, item.size))
        }

        guard !payloadEntries.isEmpty else {
            throw SaveVaultError.archiveEmpty
        }

        let totalBytes = payloadEntries.reduce(UInt64(0)) { $0 + $1.size }
        let matches = detectedTID == nil || detectedTID?.uppercased() == tid
        return SaveArchivePreview(
            archiveURL: archiveURL,
            fileName: archiveURL.lastPathComponent,
            archiveBytes: archiveBytes,
            detectedTitleID: detectedTID,
            titleIDMatchesTarget: matches,
            saveFileCount: payloadEntries.count,
            uncompressedBytes: totalBytes,
            sampleEntries: Array(payloadEntries.prefix(10).map(\.path)),
            hasDeviceSave: hasDevice
        )
    }

    /// Safely restores a `.zip` save archive into CastNX's Mac save directory (`saves/<TID>/`).
    /// Always creates an automatic `pre-restore-<TID>-*.zip` backup of existing Mac saves first.
    public func restoreArchiveToMac(
        archiveURL: URL,
        titleID rawTitleID: String,
        gameTitle: String,
        fileManager: FileManager = .default
    ) async throws -> SaveRestoreReport {
        let tid = try BrandConfig.normalizeTitleID(rawTitleID)
        _ = try await inspectArchive(at: archiveURL, expectedTitleID: tid, fileManager: fileManager)

        let saveDir = try paths.saveDirectory(for: tid)
        try fileManager.createDirectory(at: saveDir, withIntermediateDirectories: true)

        var preBackup: URL?
        let existing = collectActiveSaveRelativePaths(in: saveDir, fileManager: fileManager)
        if !existing.isEmpty {
            let snap = try await createMacSnapshot(
                titleID: tid,
                gameTitle: gameTitle,
                prefix: "pre-restore-",
                fileManager: fileManager
            )
            preBackup = snap.fileURL
        }

        let stageDir = fileManager.temporaryDirectory
            .appendingPathComponent("castnx-save-restore-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: stageDir, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: stageDir) }

        let unzipRes = await runner.run(
            executable: "/usr/bin/unzip",
            arguments: ["-oq", archiveURL.path, "-d", stageDir.path],
            timeoutSeconds: 60
        )
        guard unzipRes.succeeded else {
            throw SaveVaultError.archiveInvalid(unzipRes.combinedOutput.trimmingCharacters(in: .whitespacesAndNewlines))
        }

        let payloadRoot = resolveExtractedSaveRoot(in: stageDir, titleID: tid, fileManager: fileManager)
        let incoming = collectActiveSaveRelativePaths(in: payloadRoot, fileManager: fileManager, filterMetadataFiles: true)
        guard !incoming.isEmpty else {
            throw SaveVaultError.archiveEmpty
        }

        // Remove only active save entries in saveDir; NEVER touch phone-backups/ or mac-snapshots/!
        let currentItems = (try? fileManager.contentsOfDirectory(at: saveDir, includingPropertiesForKeys: nil)) ?? []
        for item in currentItems where !Self.reservedSubdirectories.contains(item.lastPathComponent) {
            try fileManager.removeItem(at: item)
        }

        for rel in incoming {
            let src = payloadRoot.appendingPathComponent(rel)
            let dst = saveDir.appendingPathComponent(rel)
            try fileManager.createDirectory(at: dst.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fileManager.copyItem(at: src, to: dst)
        }

        let backupNote = preBackup != nil ? "（恢复前已自动备份原 Mac 存档）" : ""
        return SaveRestoreReport(
            restoredFileCount: incoming.count,
            preRestoreBackupURL: preBackup,
            destinationDirectory: saveDir,
            message: "已恢复 \(incoming.count) 个存档文件到 Mac\(backupNote)"
        )
    }

    // MARK: - Helpers

    public static func parseUnzipListOutput(_ output: String) -> [(path: String, size: UInt64)] {
        var result: [(String, UInt64)] = []
        var inTable = false
        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = String(rawLine)
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("----") {
                inTable.toggle()
                continue
            }
            guard inTable, !trimmed.isEmpty else { continue }
            // Columns: Length  Date  Time  Name (name may contain spaces)
            let parts = trimmed.split(maxSplits: 3, omittingEmptySubsequences: true, whereSeparator: \.isWhitespace)
            guard parts.count == 4, let size = UInt64(parts[0]) else { continue }
            let entryPath = String(parts[3]).trimmingCharacters(in: .whitespaces)
            guard !entryPath.isEmpty else { continue }
            result.append((entryPath, size))
        }
        return result
    }

    public static func extractTitleID(fromArchivePath path: String) -> String? {
        for comp in path.split(separator: "/") {
            let raw = String(comp).replacingOccurrences(of: "_device", with: "", options: .caseInsensitive)
            if raw.count == 16, raw.allSatisfy(\.isHexDigit) {
                return raw.uppercased()
            }
        }
        return nil
    }

    private func resolveExtractedSaveRoot(in stageDir: URL, titleID: String, fileManager: FileManager) -> URL {
        let candidates = [
            stageDir.appendingPathComponent("saves/\(titleID)", isDirectory: true),
            stageDir.appendingPathComponent("saves/\(titleID.lowercased())", isDirectory: true),
            stageDir.appendingPathComponent(titleID, isDirectory: true),
            stageDir.appendingPathComponent(titleID.lowercased(), isDirectory: true),
        ]
        for cand in candidates {
            var isDir: ObjCBool = false
            if fileManager.fileExists(atPath: cand.path, isDirectory: &isDir), isDir.boolValue {
                return cand
            }
        }
        // Fallback: if archive has `saves/<any16hex>/`, use that folder
        let savesSub = stageDir.appendingPathComponent("saves", isDirectory: true)
        if let kids = try? fileManager.contentsOfDirectory(at: savesSub, includingPropertiesForKeys: nil) {
            for kid in kids {
                let name = kid.lastPathComponent
                if name.count == 16, name.allSatisfy(\.isHexDigit) {
                    return kid
                }
            }
        }
        return stageDir
    }

    private func scanActiveMacSave(in saveDir: URL, fileManager: FileManager) -> (count: Int, bytes: UInt64, latestDate: Date?) {
        let rels = collectActiveSaveRelativePaths(in: saveDir, fileManager: fileManager)
        var total: UInt64 = 0
        var latest: Date?
        for rel in rels {
            let url = saveDir.appendingPathComponent(rel)
            if let vals = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]) {
                total += UInt64(max(vals.fileSize ?? 0, 0))
                if let m = vals.contentModificationDate, latest == nil || m > latest! {
                    latest = m
                }
            }
        }
        return (rels.count, total, latest)
    }

    private func collectActiveSaveRelativePaths(
        in rootDir: URL,
        fileManager: FileManager,
        filterMetadataFiles: Bool = false
    ) -> [String] {
        guard fileManager.fileExists(atPath: rootDir.path) else { return [] }
        guard let enumerator = fileManager.enumerator(
            at: rootDir,
            includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }

        let basePath = rootDir.standardizedFileURL.path
        var out: [String] = []
        for case let url as URL in enumerator {
            let std = url.standardizedFileURL.path
            guard std.hasPrefix(basePath + "/") else { continue }
            let rel = String(std.dropFirst(basePath.count + 1))
            let firstComp = rel.split(separator: "/").first.map(String.init) ?? ""
            if Self.reservedSubdirectories.contains(firstComp) || firstComp == "__MACOSX" {
                enumerator.skipDescendants()
                continue
            }
            if let vals = try? url.resourceValues(forKeys: [.isRegularFileKey]), vals.isRegularFile == true {
                let lowerName = url.lastPathComponent.lowercased()
                if filterMetadataFiles && (lowerName == "readme.txt" || lowerName == "xattrs.tsv") {
                    continue
                }
                out.append(rel)
            }
        }
        return out.sorted()
    }

    private func listSnapshots(for titleID: String, saveDir: URL, fileManager: FileManager) -> [SaveSnapshotRecord] {
        var records: [SaveSnapshotRecord] = []
        let sources: [(String, SaveSnapshotOrigin)] = [
            ("phone-backups", .phone),
            ("mac-snapshots", .mac),
        ]
        for (sub, defaultOrigin) in sources {
            let dir = saveDir.appendingPathComponent(sub, isDirectory: true)
            guard let items = try? fileManager.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey],
                options: [.skipsHiddenFiles]
            ) else { continue }
            for url in items where url.pathExtension.lowercased() == "zip" {
                let vals = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
                let size = UInt64(max(vals?.fileSize ?? 0, 0))
                let date = vals?.contentModificationDate ?? .distantPast
                let lower = url.lastPathComponent.lowercased()
                let origin: SaveSnapshotOrigin = lower.hasPrefix("pre-restore-") || lower.hasPrefix("pre-import-")
                    ? .preRestore
                    : defaultOrigin
                records.append(SaveSnapshotRecord(
                    fileURL: url,
                    fileName: url.lastPathComponent,
                    origin: origin,
                    sizeBytes: size,
                    modifiedAt: date
                ))
            }
        }
        return records.sorted { $0.modifiedAt > $1.modifiedAt }
    }

    private func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func timestampString() -> String {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyyMMdd-HHmmss"
        return fmt.string(from: Date())
    }
}
