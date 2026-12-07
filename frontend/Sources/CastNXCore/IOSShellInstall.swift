import Foundation

/// Parsed `.msl-cache/<TID>.json` emitted by `build_ipa.sh` (`DM_FRAMEWORK_ONLY` mode).
public struct IOSMslCacheMetadata: Decodable, Equatable, Sendable {
    public let schema: Int
    public let titleID: String
    public let gfxAPI: String
    public let chain: String
    public let multiProgram: Bool
    public let libPath: String

    enum CodingKeys: String, CodingKey {
        case schema
        case titleID = "title_id"
        case gfxAPI = "gfx_api"
        case chain
        case multiProgram = "multi_program"
        case libPath = "lib_path"
    }
}

public struct IOSShellInstallOutcome: Equatable, Sendable {
    public let frameworkURL: URL
    public let romfsImageURL: URL
    public let shellAppURL: URL?
    public let bundleID: String
    public let installedDeviceName: String?
    public let skippedRomfsTransfer: Bool

    public init(
        frameworkURL: URL,
        romfsImageURL: URL,
        shellAppURL: URL?,
        bundleID: String,
        installedDeviceName: String?,
        skippedRomfsTransfer: Bool
    ) {
        self.frameworkURL = frameworkURL
        self.romfsImageURL = romfsImageURL
        self.shellAppURL = shellAppURL
        self.bundleID = bundleID
        self.installedDeviceName = installedDeviceName
        self.skippedRomfsTransfer = skippedRomfsTransfer
    }
}

public enum IOSShellInstallError: Error, LocalizedError, Equatable, Sendable {
    case missingFramework(URL)
    case missingMslCache(URL)
    case missingRomfsSource(String)
    case trailerAppendFailed(String)
    case shellProjectFailed(String)
    case xcodebuildSigningFailed(String)
    case deviceInstallFailed(String)
    case dataTransferFailed(String)

    public var errorDescription: String? {
        switch self {
        case .missingFramework(let u): return "未找到生成的游戏框架：\(u.path)"
        case .missingMslCache(let u): return "未找到着色器元数据缓存：\(u.path)"
        case .missingRomfsSource(let tid): return "未找到 \(tid) 的 RomFS.img 源文件"
        case .trailerAppendFailed(let msg): return "附加 DMMSLTR1 着色器尾部失败：\(msg)"
        case .shellProjectFailed(let msg): return "生成 CastNX iOS 共享壳工程失败：\(msg)"
        case .xcodebuildSigningFailed(let msg): return "iOS 共享壳签名编译失败：\(msg)"
        case .deviceInstallFailed(let msg): return "安装 CastNX 共享壳到设备失败：\(msg)"
        case .dataTransferFailed(let msg): return "推送游戏数据到 iOS 设备失败：\(msg)"
        }
    }
}

/// Orchestrates CastNX iOS 26+ Shared Shell packaging, signing, installation, and incremental RomFS+DMMSLTR1 transfer.
/// MIT License — adapted from LNPANDY/NX2Apple `ShellInstall.swift`.
public struct IOSShellInstall: Sendable {
    public let paths: CastNXPaths
    public let repoRoot: URL
    public let runner: any CommandRunning

    public init(
        paths: CastNXPaths,
        repoRoot: URL,
        runner: any CommandRunning = SystemCommandRunner()
    ) {
        self.paths = paths
        self.repoRoot = repoRoot.standardizedFileURL
        self.runner = runner
    }

    /// Clones `sourceRomfs` via APFS CoW (`cp -c`) into `ios-shell/images/<TID>/romfs.img` and appends/replaces
    /// the `DMMSLTR1` iOS Metal shader trailer so the shared `build-seeds/<TID>/RomFS.img` is never mutated.
    public func prepareShaderTailedRomfs(
        titleID: String,
        sourceRomfs: URL,
        pythonPath: String,
        environment: [String: String],
        onLine: @escaping @Sendable (String) -> Void
    ) async throws -> (romfsImageURL: URL, chain: String) {
        let fm = FileManager.default
        let tid = try BrandConfig.normalizeTitleID(titleID)
        let cacheURL = paths.iosShellFrameworksDirectory
            .appendingPathComponent(".msl-cache", isDirectory: true)
            .appendingPathComponent("\(tid).json", isDirectory: false)
        guard let cacheData = try? Data(contentsOf: cacheURL),
              let meta = try? JSONDecoder().decode(IOSMslCacheMetadata.self, from: cacheData) else {
            throw IOSShellInstallError.missingMslCache(cacheURL)
        }
        guard fm.fileExists(atPath: sourceRomfs.path) else {
            throw IOSShellInstallError.missingRomfsSource(tid)
        }

        let imageDir = paths.iosShellImagesDirectory.appendingPathComponent(tid, isDirectory: true)
        try fm.createDirectory(at: imageDir, withIntermediateDirectories: true)
        let destImage = imageDir.appendingPathComponent("romfs.img", isDirectory: false)
        let tempImage = imageDir.appendingPathComponent("romfs.img.part", isDirectory: false)
        try? fm.removeItem(at: tempImage)

        onLine("[iOS] 克隆 RomFS 镜像并附加 DMMSLTR1 Metal 着色器尾部（\(meta.gfxAPI) \(meta.chain)）…")
        // APFS CoW clone first; fall back to regular copy on non-APFS volumes.
        var cloneRes = await runner.run(
            executable: "/bin/cp",
            arguments: ["-c", sourceRomfs.path, tempImage.path],
            timeoutSeconds: 300
        )
        if !cloneRes.succeeded {
            try? fm.removeItem(at: tempImage)
            cloneRes = await runner.run(
                executable: "/bin/cp",
                arguments: [sourceRomfs.path, tempImage.path],
                timeoutSeconds: 600
            )
        }
        guard cloneRes.succeeded else {
            throw IOSShellInstallError.trailerAppendFailed(cloneRes.combinedOutput)
        }

        let romfsTool = repoRoot
            .appendingPathComponent(BrandConfig.engineDirectoryName, isDirectory: true)
            .appendingPathComponent("dm/tools/romfs_image.py", isDirectory: false)
            .path

        var args = ["-I", romfsTool, "--replace-msl", "--gfx-api", meta.gfxAPI]
        if !meta.chain.isEmpty {
            args.append(contentsOf: ["--chain", meta.chain])
        }
        if meta.multiProgram {
            args.append("--multi-program")
        }
        args.append(contentsOf: [tempImage.path, meta.libPath])
        let appendRes = await runner.run(
            executable: pythonPath,
            arguments: args,
            environment: environment,
            timeoutSeconds: 600
        )
        guard appendRes.succeeded else {
            try? fm.removeItem(at: tempImage)
            throw IOSShellInstallError.trailerAppendFailed(appendRes.combinedOutput)
        }

        if fm.fileExists(atPath: destImage.path) {
            try? fm.removeItem(at: destImage)
        }
        try fm.moveItem(at: tempImage, to: destImage)

        let inspectRes = await runner.run(
            executable: pythonPath,
            arguments: ["-I", romfsTool, "--inspect-msl", destImage.path],
            environment: environment,
            timeoutSeconds: 30
        )
        if let summary = inspectRes.stdout.split(whereSeparator: \.isNewline).first {
            onLine("[iOS] 着色器尾部校验通过：\(summary)")
        }
        return (destImage, meta.chain)
    }

    /// Full Route C shared shell build, sign, install, and incremental data push.
    public func installOrExport(
        request: ExportBuildRequest,
        sourceRomfs: URL,
        sourceAoc: URL?,
        pythonPath: String,
        environment: [String: String],
        onLine: @escaping @Sendable (String) -> Void
    ) async throws -> IOSShellInstallOutcome {
        let fm = FileManager.default
        let tid = try BrandConfig.normalizeTitleID(request.titleID)
        let fwURL = paths.iosShellFrameworksDirectory
            .appendingPathComponent("DmGame\(tid).framework", isDirectory: true)
        guard fm.fileExists(atPath: fwURL.appendingPathComponent("game.manifest.json").path) else {
            throw IOSShellInstallError.missingFramework(fwURL)
        }

        // 1. Prepare DMMSLTR1 shader-tailed romfs.img
        let (romfsURL, chain) = try await prepareShaderTailedRomfs(
            titleID: tid,
            sourceRomfs: sourceRomfs,
            pythonPath: pythonPath,
            environment: environment,
            onLine: onLine
        )

        // 2. Register game into CastNX iOS Shell library so all prior games remain embedded
        let library = IOSShellLibrary(paths: paths)
        let preferredBundleID = request.iosShellBundleID.isEmpty ? BrandConfig.iosShellBundleID : request.iosShellBundleID
        try library.upsertGame(
            IOSShellGameRecord(
                titleID: tid,
                displayName: request.displayName,
                frameworkPath: fwURL.path,
                romfsImagePath: romfsURL.path,
                aocPath: sourceAoc?.path,
                chain: chain
            ),
            bundleID: preferredBundleID,
            teamID: request.iosSigningTeamID,
            deviceID: request.iosDeviceID
        )
        let allFrameworks = library.allEmbeddedFrameworkURLs()
        onLine("[iOS] 共享壳将嵌入 \(allFrameworks.count) 款游戏框架")

        // 3. Build & sign CastNX.app (or unsigned when iosExportOnly without a team)
        let teamID = request.iosSigningTeamID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let shouldSign = !request.iosExportOnly && !teamID.isEmpty && teamID != "0000000000"
        let (shellAppURL, resolvedBundleID) = try await buildShellApp(
            frameworks: allFrameworks,
            preferredBundleID: preferredBundleID,
            teamID: shouldSign ? teamID : "0000000000",
            sign: shouldSign,
            pythonPath: pythonPath,
            baseEnvironment: environment,
            onLine: onLine
        )

        if resolvedBundleID != preferredBundleID {
            var state = library.load()
            state.bundleID = resolvedBundleID
            try? library.save(state)
        }

        if request.iosExportOnly {
            onLine("[iOS] 只导出模式完成：框架与镜像保存在 \(paths.iosShellDirectory.path)")
            return IOSShellInstallOutcome(
                frameworkURL: fwURL,
                romfsImageURL: romfsURL,
                shellAppURL: shellAppURL,
                bundleID: resolvedBundleID,
                installedDeviceName: nil,
                skippedRomfsTransfer: true
            )
        }

        guard let deviceID = request.iosDeviceID, !deviceID.isEmpty else {
            throw IOSShellInstallError.deviceInstallFailed("未选择目标 iPhone / iPad 设备")
        }

        // 4. Install CastNX.app onto device via devicectl
        let control = AppleDeviceControl(runner: runner)
        onLine("[iOS] 正在安装 CastNX 共享壳到 \(request.iosDeviceName ?? deviceID)（\(resolvedBundleID)）…")
        let installRes = await control.installApp(deviceID: deviceID, appURL: shellAppURL)
        guard installRes.succeeded else {
            throw IOSShellInstallError.deviceInstallFailed(installRes.combinedOutput)
        }
        onLine("[iOS] CastNX 共享壳安装成功")

        // 5. Incremental transfer of romfs.img (+ optional aoc/) into Documents/games/<TID>/
        let localSize = (try? fm.attributesOfItem(atPath: romfsURL.path)[.size] as? UInt64) ?? 0
        let remoteDir = "Documents/games/\(tid)"
        let remoteEntries = await control.listFiles(deviceID: deviceID, bundleID: resolvedBundleID, subdirectory: remoteDir)
        let existingRemote = remoteEntries.first { $0.name == "romfs.img" && !$0.isDirectory }

        var skipped = false
        if let existingRemote, localSize > 0 && existingRemote.sizeBytes == localSize {
            skipped = true
            onLine("[iOS] 设备已有同体积 romfs.img（\(ByteFormatter.format(localSize))），跳过重复传输 (skipping push)")
        } else {
            onLine("[iOS] 正在推送 romfs.img（\(ByteFormatter.format(localSize))）到设备（transferring）…")
            let startedAt = Date()
            let copyRes = await control.copyToDevice(
                deviceID: deviceID,
                bundleID: resolvedBundleID,
                sourceURL: romfsURL,
                destinationPath: "\(remoteDir)/romfs.img"
            )
            if copyRes.succeeded {
                let elapsed = max(Date().timeIntervalSince(startedAt), 0.1)
                let mibPerSec = (Double(localSize) / (1024.0 * 1024.0)) / elapsed
                onLine(String(format: "[iOS] romfs.img 传输完成（平均 %.1f MiB/s）", mibPerSec))
            } else if Self.isTransientSocketReset(copyRes.combinedOutput) && localSize > Self.chunkSizeBytes {
                onLine("[iOS] 单文件传输中途断连（Wi-Fi 休眠或连接重置），自动切换为 256 MiB 断点续传分片模式…")
                try await pushChunkedRomfs(
                    control: control,
                    deviceID: deviceID,
                    bundleID: resolvedBundleID,
                    romfsURL: romfsURL,
                    localSize: localSize,
                    remoteDir: remoteDir,
                    existingEntries: remoteEntries,
                    onLine: onLine
                )
            } else {
                throw IOSShellInstallError.dataTransferFailed(copyRes.combinedOutput)
            }
        }

        if let sourceAoc, fm.fileExists(atPath: sourceAoc.path) {
            onLine("[iOS] 正在同步 DLC 扩展内容（aoc/）…")
            let aocRes = await control.copyToDevice(
                deviceID: deviceID,
                bundleID: resolvedBundleID,
                sourceURL: sourceAoc,
                destinationPath: "\(remoteDir)/aoc"
            )
            if !aocRes.succeeded {
                onLine("[iOS] 警告：DLC 同步未完全成功（\(aocRes.stderr.prefix(160))）")
            }
        }

        return IOSShellInstallOutcome(
            frameworkURL: fwURL,
            romfsImageURL: romfsURL,
            shellAppURL: shellAppURL,
            bundleID: resolvedBundleID,
            installedDeviceName: request.iosDeviceName ?? deviceID,
            skippedRomfsTransfer: skipped
        )
    }

    private func buildShellApp(
        frameworks: [URL],
        preferredBundleID: String,
        teamID: String,
        sign: Bool,
        pythonPath: String,
        baseEnvironment: [String: String],
        onLine: @escaping @Sendable (String) -> Void
    ) async throws -> (appURL: URL, bundleID: String) {
        let script = repoRoot.appendingPathComponent("ios-shell/build_shell.sh", isDirectory: false)
        let projectDir = paths.iosShellProjectDirectory
        let derivedData = paths.iosShellDerivedDataDirectory

        var bundleCandidates = [preferredBundleID]
        if sign && !preferredBundleID.hasSuffix(".\(teamID.lowercased())") {
            bundleCandidates.append("\(BrandConfig.iosShellBundleID).\(teamID.lowercased())")
        }

        var lastError = ""
        for (bundleIndex, candidateBundle) in bundleCandidates.enumerated() {
            for includeMemoryLimit in [true, false] {
                if !sign && !includeMemoryLimit { continue }
                var env = baseEnvironment
                env["DM_BUNDLE_ID"] = candidateBundle
                env["DM_TEAM_ID"] = teamID
                env["DM_SHELL_PROJECT_DIR"] = projectDir.path
                env["DM_PYTHON"] = pythonPath
                env["FONT_PY"] = pythonPath
                env["CASTNX_ENGINE_DIR"] = repoRoot.appendingPathComponent(BrandConfig.engineDirectoryName).path
                if !includeMemoryLimit {
                    env["DM_ENTITLEMENTS"] = ""
                } else {
                    env.removeValue(forKey: "DM_ENTITLEMENTS")
                }

                onLine("[iOS] 生成 CastNXShell Xcode 工程（\(candidateBundle)\(includeMemoryLimit ? "" : "，无大内存权限回退")）…")
                let prepArgs = [script.path, "--prepare-xcode"] + frameworks.map(\.path)
                let prepRes = await runner.run(
                    executable: "/bin/bash",
                    arguments: prepArgs,
                    environment: env,
                    workingDirectory: repoRoot,
                    timeoutSeconds: 120
                )
                guard prepRes.succeeded else {
                    throw IOSShellInstallError.shellProjectFailed(prepRes.combinedOutput)
                }

                let xcodeproj = projectDir.appendingPathComponent("CastNXShell.xcodeproj").path
                var buildArgs = [
                    "-project", xcodeproj,
                    "-scheme", "CastNXShell",
                    "-configuration", "Release",
                    "-sdk", "iphoneos",
                    "-derivedDataPath", derivedData.path,
                ]
                if sign {
                    buildArgs.append(contentsOf: [
                        "-allowProvisioningUpdates",
                        "-allowProvisioningDeviceRegistration",
                        "DEVELOPMENT_TEAM=\(teamID)",
                        "PRODUCT_BUNDLE_IDENTIFIER=\(candidateBundle)",
                    ])
                } else {
                    buildArgs.append(contentsOf: [
                        "CODE_SIGNING_ALLOWED=NO",
                        "CODE_SIGNING_REQUIRED=NO",
                        "CODE_SIGN_IDENTITY=",
                    ])
                }
                buildArgs.append("build")

                onLine("[iOS] xcodebuild 正在\(sign ? "编译并签名" : "编译（未签名）") CastNX.app…")
                let buildRes = await runner.run(
                    executable: "/usr/bin/xcodebuild",
                    arguments: buildArgs,
                    environment: env,
                    workingDirectory: projectDir,
                    timeoutSeconds: 600
                )
                if buildRes.succeeded {
                    let appURL = derivedData
                        .appendingPathComponent("Build/Products/Release-iphoneos/CastNX.app", isDirectory: true)
                    if FileManager.default.fileExists(atPath: appURL.path) {
                        onLine("[iOS] CastNX.app 编译完成：\(appURL.path)")
                        return (appURL, candidateBundle)
                    }
                }

                lastError = buildRes.combinedOutput
                let lower = lastError.lowercased()
                let isMemoryEntitlementError = lower.contains("increased-memory-limit")
                    || lower.contains("personal development team")
                    || lower.contains("capability")
                let isBundleIDConflict = lower.contains("cannot be registered")
                    || lower.contains("bundle identifier") && lower.contains("not available")

                if sign && includeMemoryLimit && isMemoryEntitlementError {
                    onLine("[iOS] 当前签名团队不支持 Increased Memory Limit，自动回退标准权限重试…")
                    continue
                }
                if sign && bundleIndex + 1 < bundleCandidates.count && isBundleIDConflict {
                    onLine("[iOS] Bundle ID \(candidateBundle) 已被占用，自动切换为团队专属标识重试…")
                    break
                }
                throw IOSShellInstallError.xcodebuildSigningFailed(Self.extractKeyErrorLines(from: lastError))
            }
        }
        throw IOSShellInstallError.xcodebuildSigningFailed(Self.extractKeyErrorLines(from: lastError))
    }

    private static let chunkSizeBytes: UInt64 = 256 * 1024 * 1024

    private static func isTransientSocketReset(_ output: String) -> Bool {
        let lower = output.lowercased()
        return lower.contains("socket was closed")
            || lower.contains("error 54")
            || lower.contains("coredeviceerror error 7000")
            || lower.contains("connection was invalidated")
            || lower.contains("timed out")
    }

    private func pushChunkedRomfs(
        control: AppleDeviceControl,
        deviceID: String,
        bundleID: String,
        romfsURL: URL,
        localSize: UInt64,
        remoteDir: String,
        existingEntries: [AppleDeviceFileEntry],
        onLine: @escaping @Sendable (String) -> Void
    ) async throws {
        let fm = FileManager.default
        let chunkCount = Int((localSize + Self.chunkSizeBytes - 1) / Self.chunkSizeBytes)
        let existingByName = Dictionary(uniqueKeysWithValues: existingEntries.map { ($0.name, $0.sizeBytes) })
        let tempChunk = fm.temporaryDirectory.appendingPathComponent("castnx-nxpart-\(UUID().uuidString)", isDirectory: false)
        defer { try? fm.removeItem(at: tempChunk) }

        let reader = try FileHandle(forReadingFrom: romfsURL)
        defer { try? reader.close() }

        for idx in 0..<chunkCount {
            let offset = UInt64(idx) * Self.chunkSizeBytes
            let expectedSize = min(Self.chunkSizeBytes, localSize - offset)
            let partName = String(format: "romfs.img.nxpart.%03d", idx)
            if existingByName[partName] == expectedSize {
                onLine("[iOS] 分片 \(idx + 1)/\(chunkCount)（\(partName)）已存在，跳过续传")
                continue
            }

            try reader.seek(toOffset: offset)
            try? fm.removeItem(at: tempChunk)
            fm.createFile(atPath: tempChunk.path, contents: nil)
            let writer = try FileHandle(forWritingTo: tempChunk)
            var remaining = expectedSize
            while remaining > 0 {
                let toRead = Int(min(remaining, 4 * 1024 * 1024))
                guard let data = try reader.read(upToCount: toRead), !data.isEmpty else { break }
                try writer.write(contentsOf: data)
                remaining -= UInt64(data.count)
            }
            try writer.close()

            var lastErr = ""
            var sent = false
            for attempt in 1...3 {
                onLine("[iOS] 推送分片 \(idx + 1)/\(chunkCount)（\(ByteFormatter.format(expectedSize))，第 \(attempt) 次尝试）…")
                let res = await control.copyToDevice(
                    deviceID: deviceID,
                    bundleID: bundleID,
                    sourceURL: tempChunk,
                    destinationPath: "\(remoteDir)/\(partName)",
                    timeoutSeconds: 600
                )
                if res.succeeded {
                    sent = true
                    break
                }
                lastErr = res.combinedOutput
                if attempt < 3 && Self.isTransientSocketReset(lastErr) {
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                } else {
                    break
                }
            }
            guard sent else {
                throw IOSShellInstallError.dataTransferFailed("分片 \(partName) 推送失败：\(lastErr)")
            }
        }
        onLine("[iOS] 全部 \(chunkCount) 个分片传输完成，在 iOS 端打开 CastNX 将自动无损合并为 romfs.img")
    }

    private static func extractKeyErrorLines(from output: String) -> String {
        let lines = output.split(whereSeparator: \.isNewline).map(String.init)
        let errors = lines.filter { $0.contains("error:") || $0.contains("FAIL:") }
        let picked = errors.isEmpty ? Array(lines.suffix(12)) : Array(errors.prefix(8))
        return picked.joined(separator: "\n")
    }
}
