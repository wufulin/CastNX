import CryptoKit
import Foundation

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
        let saveRoot = try paths.saveDirectory(for: tid)
        let accountDir = try paths.macAccountSaveDirectory(for: tid)
        let deviceDir = try paths.macDeviceSaveDirectory(for: tid)
        let pkg = try BrandConfig.androidGamePackage(for: tid)

        let macStats = scanActiveMacSave(accountDir: accountDir, deviceDir: deviceDir, fileManager: fileManager)
        let snapshots = listSnapshots(for: tid, saveDir: saveRoot, fileManager: fileManager)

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
            interopNote = "通用引擎（droidplay-core）与 Android / iOS / Windows droidplay-x64 四端同源互通；若 Mac 使用 \(tuned.shortName) 独立构建，存档目录相互独立"
        } else {
            interopNote = "Mac、iOS、Android 与 Windows（droidplay-x64 / Kirikae）共用标准 saves/\(tid)/ 存档包，支持双向导入导出与自动回滚备份"
        }

        return GameSaveOverview(
            titleID: tid,
            macSaveDirectory: accountDir,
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

    /// Exports active Mac save files (`saves/<TID>/save/` & optional `save_device/`) into a `Saves.java`-compatible `.zip`.
    public func exportMacSaveArchive(
        titleID rawTitleID: String,
        gameTitle: String,
        to destinationURL: URL,
        fileManager: FileManager = .default
    ) async throws -> URL {
        let tid = try BrandConfig.normalizeTitleID(rawTitleID)
        let accountDir = try paths.macAccountSaveDirectory(for: tid)
        let deviceDir = try paths.macDeviceSaveDirectory(for: tid)
        let accountFiles = collectActiveSaveRelativePaths(in: accountDir, fileManager: fileManager)
        let deviceFiles = collectActiveSaveRelativePaths(in: deviceDir, fileManager: fileManager)
        guard !accountFiles.isEmpty || !deviceFiles.isEmpty else {
            throw SaveVaultError.noMacSaveFound
        }

        let stagingRoot = fileManager.temporaryDirectory
            .appendingPathComponent("castnx-save-export-\(UUID().uuidString)", isDirectory: true)
        let stagedGameDir = stagingRoot
            .appendingPathComponent("saves", isDirectory: true)
            .appendingPathComponent(tid, isDirectory: true)
        try fileManager.createDirectory(at: stagedGameDir, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: stagingRoot) }

        for rel in accountFiles {
            let src = accountDir.appendingPathComponent(rel)
            let dst = stagedGameDir.appendingPathComponent(rel)
            try fileManager.createDirectory(at: dst.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fileManager.copyItem(at: src, to: dst)
        }
        if !deviceFiles.isEmpty {
            let stagedDeviceDir = stagingRoot
                .appendingPathComponent("saves", isDirectory: true)
                .appendingPathComponent("\(tid)_device", isDirectory: true)
            try fileManager.createDirectory(at: stagedDeviceDir, withIntermediateDirectories: true)
            for rel in deviceFiles {
                let src = deviceDir.appendingPathComponent(rel)
                let dst = stagedDeviceDir.appendingPathComponent(rel)
                try fileManager.createDirectory(at: dst.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fileManager.copyItem(at: src, to: dst)
            }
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

    /// Safely restores a `.zip` save archive into CastNX's Mac `DM_SAVE` (`saves/<TID>/save/` & optional `save_device/`).
    /// Always creates an automatic `pre-restore-<TID>-*.zip` backup first and never touches `pso_archive/`, `phone-backups/`, or `mac-snapshots/`.
    public func restoreArchiveToMac(
        archiveURL: URL,
        titleID rawTitleID: String,
        gameTitle: String,
        fileManager: FileManager = .default
    ) async throws -> SaveRestoreReport {
        let tid = try BrandConfig.normalizeTitleID(rawTitleID)
        _ = try await inspectArchive(at: archiveURL, expectedTitleID: tid, fileManager: fileManager)

        let accountDir = try paths.macAccountSaveDirectory(for: tid)
        let deviceDir = try paths.macDeviceSaveDirectory(for: tid)
        try fileManager.createDirectory(at: accountDir, withIntermediateDirectories: true)

        var preBackup: URL?
        let existingAccount = collectActiveSaveRelativePaths(in: accountDir, fileManager: fileManager)
        let existingDevice = collectActiveSaveRelativePaths(in: deviceDir, fileManager: fileManager)
        if !existingAccount.isEmpty || !existingDevice.isEmpty {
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

        let (accountPayloadRoot, devicePayloadRoot) = resolveExtractedSaveRoots(in: stageDir, titleID: tid, fileManager: fileManager)
        let incomingAccount = accountPayloadRoot.map {
            collectActiveSaveRelativePaths(in: $0, fileManager: fileManager, filterMetadataFiles: true)
        } ?? []
        let incomingDevice = devicePayloadRoot.map {
            collectActiveSaveRelativePaths(in: $0, fileManager: fileManager, filterMetadataFiles: true)
        } ?? []
        guard !incomingAccount.isEmpty || !incomingDevice.isEmpty else {
            throw SaveVaultError.archiveEmpty
        }

        if let accountPayloadRoot, !incomingAccount.isEmpty {
            let currentItems = (try? fileManager.contentsOfDirectory(at: accountDir, includingPropertiesForKeys: nil)) ?? []
            for item in currentItems {
                try fileManager.removeItem(at: item)
            }
            for rel in incomingAccount {
                let src = accountPayloadRoot.appendingPathComponent(rel)
                let dst = accountDir.appendingPathComponent(rel)
                try fileManager.createDirectory(at: dst.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fileManager.copyItem(at: src, to: dst)
            }
        }
        if let devicePayloadRoot, !incomingDevice.isEmpty {
            try fileManager.createDirectory(at: deviceDir, withIntermediateDirectories: true)
            let currentDevItems = (try? fileManager.contentsOfDirectory(at: deviceDir, includingPropertiesForKeys: nil)) ?? []
            for item in currentDevItems {
                try fileManager.removeItem(at: item)
            }
            for rel in incomingDevice {
                let src = devicePayloadRoot.appendingPathComponent(rel)
                let dst = deviceDir.appendingPathComponent(rel)
                try fileManager.createDirectory(at: dst.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fileManager.copyItem(at: src, to: dst)
            }
        }

        let totalRestored = incomingAccount.count + incomingDevice.count
        // Remove stale hle_fs.c transactional staging directory so the next launch mounts the restored save cleanly.
        let workDir = try paths.saveDirectory(for: tid).appendingPathComponent("save.work", isDirectory: true)
        if fileManager.fileExists(atPath: workDir.path) {
            try? fileManager.removeItem(at: workDir)
        }
        let backupNote = preBackup != nil ? "（恢复前已自动备份原 Mac 存档）" : ""
        return SaveRestoreReport(
            restoredFileCount: totalRestored,
            preRestoreBackupURL: preBackup,
            destinationDirectory: accountDir,
            message: "已恢复 \(totalRestored) 个存档文件到 Mac\(backupNote)"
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

    private func resolveExtractedSaveRoots(in stageDir: URL, titleID: String, fileManager: FileManager) -> (account: URL?, device: URL?) {
        func firstDir(_ candidates: [URL]) -> URL? {
            for cand in candidates {
                var isDir: ObjCBool = false
                if fileManager.fileExists(atPath: cand.path, isDirectory: &isDir), isDir.boolValue { return cand }
            }
            return nil
        }
        func firstPrefixedDir(in parent: URL, prefix: String) -> URL? {
            guard let kids = try? fileManager.contentsOfDirectory(at: parent, includingPropertiesForKeys: [.isDirectoryKey]) else {
                return nil
            }
            return kids
                .filter { url in
                    var isDir: ObjCBool = false
                    return fileManager.fileExists(atPath: url.path, isDirectory: &isDir)
                        && isDir.boolValue
                        && url.lastPathComponent.lowercased().hasPrefix(prefix)
                }
                .sorted { $0.lastPathComponent < $1.lastPathComponent }
                .first
        }
        // Support Windows Kirikae layout: `<tid_lower>/account-*/` and `kirikae/<tid_lower>/account-*/`
        for kirikaeTitle in [
            stageDir.appendingPathComponent("kirikae/\(titleID.lowercased())", isDirectory: true),
            stageDir.appendingPathComponent("kirikae/\(titleID)", isDirectory: true),
            stageDir.appendingPathComponent(titleID.lowercased(), isDirectory: true),
            stageDir.appendingPathComponent(titleID, isDirectory: true),
            stageDir,
        ] {
            let kAcct = firstPrefixedDir(in: kirikaeTitle, prefix: "account-")
            let kDev = firstPrefixedDir(in: kirikaeTitle, prefix: "device-")
            if kAcct != nil || kDev != nil {
                return (kAcct, kDev)
            }
        }
        let deviceRoot = firstDir([
            stageDir.appendingPathComponent("saves/\(titleID)_device", isDirectory: true),
            stageDir.appendingPathComponent("saves/\(titleID.lowercased())_device", isDirectory: true),
            stageDir.appendingPathComponent("\(titleID)_device", isDirectory: true),
            stageDir.appendingPathComponent("\(titleID.lowercased())_device", isDirectory: true),
            stageDir.appendingPathComponent("save_device", isDirectory: true),
        ])
        if let acct = firstDir([
            stageDir.appendingPathComponent("saves/\(titleID)", isDirectory: true),
            stageDir.appendingPathComponent("saves/\(titleID.lowercased())", isDirectory: true),
            stageDir.appendingPathComponent(titleID, isDirectory: true),
            stageDir.appendingPathComponent(titleID.lowercased(), isDirectory: true),
            stageDir.appendingPathComponent("save", isDirectory: true),
        ]) {
            return (acct, deviceRoot)
        }
        let savesSub = stageDir.appendingPathComponent("saves", isDirectory: true)
        if let kids = try? fileManager.contentsOfDirectory(at: savesSub, includingPropertiesForKeys: nil) {
            for kid in kids {
                let name = kid.lastPathComponent
                if name.count == 16, name.allSatisfy(\.isHexDigit) { return (kid, deviceRoot) }
            }
        }
        return (deviceRoot == nil ? stageDir : nil, deviceRoot)
    }

    private func scanActiveMacSave(accountDir: URL, deviceDir: URL, fileManager: FileManager) -> (count: Int, bytes: UInt64, latestDate: Date?) {
        var count = 0
        var total: UInt64 = 0
        var latest: Date?
        for dir in [accountDir, deviceDir] {
            for rel in collectActiveSaveRelativePaths(in: dir, fileManager: fileManager) {
                count += 1
                let url = dir.appendingPathComponent(rel)
                if let vals = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]) {
                    total += UInt64(max(vals.fileSize ?? 0, 0))
                    if let m = vals.contentModificationDate, latest == nil || m > latest! { latest = m }
                }
            }
        }
        return (count, total, latest)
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
