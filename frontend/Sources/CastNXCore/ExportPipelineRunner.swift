import Foundation

/// Runs real `droidplay-core` Mac and Android build scripts with CastNX data/keystore/seed isolation,
/// streaming stdout/stderr lines in real time and supporting clean process-tree cancellation.
public final class ExportPipelineRunner: @unchecked Sendable {
    public let paths: CastNXPaths
    public let repoRoot: URL

    private let lock = NSLock()
    private var activeProcess: Process?
    private var cancelled = false

    public init(paths: CastNXPaths, repoRoot: URL) {
        self.paths = paths
        self.repoRoot = repoRoot.standardizedFileURL
    }

    public func cancel() {
        lock.lock()
        cancelled = true
        let proc = activeProcess
        lock.unlock()
        if let proc, proc.isRunning {
            let pid = proc.processIdentifier
            // Terminate child processes in group if possible, then main process.
            kill(-pid, SIGTERM)
            proc.terminate()
        }
    }

    public var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    /// Builds the isolated environment dictionary shared by both Mac and Android engine invocations.
    public func buildEnvironment(toolchain: ResolvedToolchainPaths) -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        env["CASTNX_DATA_DIR"] = paths.root.path
        env["CASTNX_KEYSTORE"] = paths.defaultKeystoreFile.path
        env["CASTNX_BUILD_SEEDS_DIR"] = paths.buildSeedsDirectory.path
        env["PYTHONUNBUFFERED"] = "1"
        env["PYTHONDONTWRITEBYTECODE"] = "1"

        var extraPathParts: [String] = []
        if let py = toolchain.pythonPath {
            extraPathParts.append((py as NSString).deletingLastPathComponent)
        }
        if let dotnet = toolchain.dotnetPath {
            let dir = (dotnet as NSString).deletingLastPathComponent
            extraPathParts.append(dir)
            if env["DOTNET_ROOT"] == nil {
                env["DOTNET_ROOT"] = (dir as NSString).deletingLastPathComponent + "/libexec"
            }
        }
        if let jh = toolchain.javaHome {
            env["JAVA_HOME"] = jh
            extraPathParts.append(jh + "/bin")
        }
        if let dexTpl = toolchain.dexTemplatePath {
            env["CASTNX_DEX_TEMPLATE"] = dexTpl
        }
        if let ah = toolchain.androidHome {
            env["ANDROID_HOME"] = ah
            env["ANDROID_SDK_ROOT"] = ah
            extraPathParts.append(ah + "/platform-tools")
        }
        if let adb = toolchain.adbPath {
            extraPathParts.append((adb as NSString).deletingLastPathComponent)
        }
        extraPathParts.append(contentsOf: ["/opt/homebrew/bin", "/usr/local/bin"])
        let existingPath = env["PATH"] ?? "/usr/bin:/bin"
        env["PATH"] = (extraPathParts + [existingPath]).joined(separator: ":")
        return env
    }

    /// Resolves the best build input path: reuses an existing `build-seeds/<TID>/` when valid,
    /// otherwise uses the game's source directory.
    public func resolvedInputDirectory(for request: ExportBuildRequest, fileManager: FileManager = .default) -> (url: URL, reusedSeed: Bool) {
        if let seedDir = try? paths.buildSeedDirectory(for: request.titleID),
           fileManager.fileExists(atPath: seedDir.appendingPathComponent("seed.json").path) {
            return (seedDir, true)
        }
        return (request.sourceDirectory, false)
    }

    public func commandForPlatform(
        _ platform: PlatformTarget,
        request: ExportBuildRequest,
        toolchain: ResolvedToolchainPaths,
        installOnlyRetry: Bool = false
    ) throws -> (executable: String, arguments: [String], outputDirectory: URL, reusedSeed: Bool) {
        guard let python = toolchain.pythonPath else {
            throw ExportPipelineError.missingPython
        }
        let engineRoot = repoRoot.appendingPathComponent(BrandConfig.engineDirectoryName, isDirectory: true)
        let (inputDir, reusedSeed) = resolvedInputDirectory(for: request)
        let safeGameName = sanitizeFilename(request.displayName)

        switch platform {
        case .macOS:
            if request.macEngine != .generic {
                let tunedDir = paths.tunedEnginesDirectory.appendingPathComponent(request.macEngine.rawValue, isDirectory: true)
                if !FileManager.default.fileExists(atPath: tunedDir.path) {
                    throw ExportPipelineError.tunedEngineNotInstalled(request.macEngine, expectedDirectory: tunedDir)
                }
            }
            let script = engineRoot.appendingPathComponent("scripts/build_ipa_from_nsp.py").path
            let macDir = request.exportRootDirectory.appendingPathComponent("mac", isDirectory: true)
            let appOut = macDir.appendingPathComponent("\(safeGameName).app", isDirectory: true)
            let workDir = paths.root
                .appendingPathComponent("build-work", isDirectory: true)
                .appendingPathComponent(request.titleID, isDirectory: true)
            let bundleID = try BrandConfig.macGameBundleID(for: request.titleID)
            var args = [
                script,
                inputDir.path,
                "--platform", "mac-app",
                "-o", appOut.path,
                "--work-dir", workDir.path,
                "--bundle-id", bundleID,
                "--save-seed", paths.buildSeedsDirectory.path,
                "--progress", "json",
            ]
            if request.requiresProdKeys && !reusedSeed {
                args.append(contentsOf: ["-k", paths.prodKeysFile.path])
            }
            if request.experimentalBuild {
                args.append("--provisional")
            }
            return (python, args, macDir, reusedSeed)

        case .android:
            let script = engineRoot.appendingPathComponent("scripts/build_android_from_nsp.py").path
            let androidDir = request.exportRootDirectory
                .appendingPathComponent("android", isDirectory: true)
                .appendingPathComponent(request.titleID, isDirectory: true)
            var args = [
                script,
                inputDir.path,
                "--game-apk",
                "--out", androidDir.path,
                "--save-seed", paths.buildSeedsDirectory.path,
                "--progress", "json",
            ]
            if request.requiresProdKeys && !reusedSeed {
                args.append(contentsOf: ["-k", paths.prodKeysFile.path])
            }
            if let sdk = toolchain.androidHome {
                args.append(contentsOf: ["--sdk", sdk])
            }
            if request.androidExternalRomfs {
                args.append("--romfs-beside")
            }
            if !request.androidExportOnly {
                args.append("--install-game-apk")
                if let serial = request.targetDeviceSerial, !serial.isEmpty {
                    args.append(contentsOf: ["--serial", serial])
                }
            }
            if installOnlyRetry {
                args.append("--keep-hosts")
            }
            return (python, args, androidDir, reusedSeed)

        case .windowsX64, .iOS:
            throw ExportPipelineError.unsupportedPlatform(platform)
        }
    }

    public func runPlatformBuild(
        _ platform: PlatformTarget,
        request: ExportBuildRequest,
        toolchain: ResolvedToolchainPaths,
        installOnlyRetry: Bool = false,
        onLine: @escaping @Sendable (String) -> Void
    ) async throws -> ExportPlatformArtifacts {
        let cmd = try commandForPlatform(
            platform,
            request: request,
            toolchain: toolchain,
            installOnlyRetry: installOnlyRetry
        )
        try FileManager.default.createDirectory(at: cmd.outputDirectory, withIntermediateDirectories: true)
        let env = buildEnvironment(toolchain: toolchain)

        let exitCode = try await streamProcess(
            executable: cmd.executable,
            arguments: cmd.arguments,
            environment: env,
            workingDirectory: repoRoot,
            onLine: onLine
        )

        if isCancelled {
            throw ExportPipelineError.cancelled
        }
        guard exitCode == 0 else {
            throw ExportPipelineError.processFailed(exitCode: exitCode)
        }

        return try discoverArtifacts(for: platform, request: request, outputDirectory: cmd.outputDirectory)
    }

    public func discoverArtifacts(
        for platform: PlatformTarget,
        request: ExportBuildRequest,
        outputDirectory: URL,
        fileManager: FileManager = .default
    ) throws -> ExportPlatformArtifacts {
        let safeGameName = sanitizeFilename(request.displayName)
        switch platform {
        case .macOS:
            let expected = outputDirectory.appendingPathComponent("\(safeGameName).app", isDirectory: true)
            let resolved: URL?
            if fileManager.fileExists(atPath: expected.path) {
                resolved = expected
            } else {
                let contents = (try? fileManager.contentsOfDirectory(at: outputDirectory, includingPropertiesForKeys: nil)) ?? []
                resolved = contents.first { $0.pathExtension.lowercased() == "app" }
            }
            return ExportPlatformArtifacts(platform: .macOS, macAppURL: resolved)

        case .android:
            let pkg = try BrandConfig.androidGamePackage(for: request.titleID)
            let contents = (try? fileManager.contentsOfDirectory(at: outputDirectory, includingPropertiesForKeys: nil)) ?? []
            let apk = contents.first { $0.pathExtension.lowercased() == "apk" }
            let romfs = contents.first { $0.pathExtension.lowercased() == "romfs" }
            return ExportPlatformArtifacts(
                platform: .android,
                androidAPKURL: apk,
                androidRomfsURL: romfs,
                androidPackageID: pkg,
                installedDeviceName: request.androidExportOnly ? nil : request.targetDeviceName
            )

        case .windowsX64, .iOS:
            throw ExportPipelineError.unsupportedPlatform(platform)
        }
    }

    private func streamProcess(
        executable: String,
        arguments: [String],
        environment: [String: String],
        workingDirectory: URL,
        onLine: @escaping @Sendable (String) -> Void
    ) async throws -> Int32 {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: executable)
                process.arguments = arguments
                process.environment = environment
                process.currentDirectoryURL = workingDirectory
                process.standardInput = FileHandle.nullDevice

                let pipe = Pipe()
                process.standardOutput = pipe
                process.standardError = pipe

                self.lock.lock()
                if self.cancelled {
                    self.lock.unlock()
                    continuation.resume(returning: 130)
                    return
                }
                self.activeProcess = process
                self.lock.unlock()

                do {
                    try process.run()
                } catch {
                    self.lock.lock()
                    self.activeProcess = nil
                    self.lock.unlock()
                    continuation.resume(throwing: error)
                    return
                }

                // Close parent write end so readData reads until EOF cleanly.
                pipe.fileHandleForWriting.closeFile()
                let reader = pipe.fileHandleForReading
                var buffer = Data()

                while true {
                    let chunk = reader.availableData
                    if chunk.isEmpty { break }
                    buffer.append(chunk)
                    while let nlIndex = buffer.firstIndex(of: 0x0A) {
                        let lineData = buffer[..<nlIndex]
                        buffer.removeSubrange(...nlIndex)
                        if let line = String(data: lineData, encoding: .utf8) {
                            onLine(line.trimmingCharacters(in: CharacterSet(charactersIn: "\r")))
                        }
                    }
                }
                if !buffer.isEmpty, let tail = String(data: buffer, encoding: .utf8) {
                    onLine(tail.trimmingCharacters(in: CharacterSet(charactersIn: "\r\n")))
                }

                process.waitUntilExit()
                self.lock.lock()
                self.activeProcess = nil
                self.lock.unlock()
                continuation.resume(returning: process.terminationStatus)
            }
        }
    }

    private func sanitizeFilename(_ raw: String) -> String {
        let forbidden = CharacterSet(charactersIn: "/:\\?%*|\"<>")
        let parts = raw.components(separatedBy: forbidden).filter { !$0.isEmpty }
        let joined = parts.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        return joined.isEmpty ? "CastNXGame" : joined
    }
}

public enum ExportPipelineError: Error, LocalizedError, Equatable, Sendable {
    case missingPython
    case unsupportedPlatform(PlatformTarget)
    case tunedEngineNotInstalled(MacEngineOption, expectedDirectory: URL)
    case cancelled
    case processFailed(exitCode: Int32)

    public var errorDescription: String? {
        switch self {
        case .missingPython:
            return "未找到可用的 Python 隔离环境"
        case .unsupportedPlatform(let p):
            return "\(p.displayName) 暂不支持在 macOS MVP 中直接构建"
        case .tunedEngineNotInstalled(let engine, let dir):
            let repoHint = engine.repositorySlug.map { "（上游：\($0)）" } ?? ""
            return "尚未拉取 \(engine.shortName)\(repoHint) 到 \(dir.path)；请先切换回「通用引擎」或拉取对应特调引擎后再构建"
        case .cancelled:
            return "已取消出包"
        case .processFailed(let code):
            return "构建进程异常退出（代码 \(code)）"
        }
    }
}
