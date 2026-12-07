import Foundation

/// Real local macOS volume free-space probe and build-space estimator (never fabricates numbers).
public enum DiskSpaceProbe {
    public static func availableBytes(at url: URL) -> UInt64? {
        var target = url.standardizedFileURL
        while !FileManager.default.fileExists(atPath: target.path) {
            let parent = target.deletingLastPathComponent()
            if parent.path == target.path { break }
            target = parent
        }
        if let values = try? target.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
           let important = values.volumeAvailableCapacityForImportantUsage, important > 0 {
            return UInt64(important)
        }
        if let values = try? target.resourceValues(forKeys: [.volumeAvailableCapacityKey]),
           let cap = values.volumeAvailableCapacity, cap > 0 {
            return UInt64(cap)
        }
        return nil
    }

    /// Estimates required Mac working space from actual source size.
    /// Accounts for `.nsz`/`.xcz` decompression (~2.5× source size) discovered during Phase S2.
    public static func estimatedMacRequiredBytes(
        sourceBytes: UInt64,
        hasCompressedNSZOrXCZ: Bool,
        hasExistingSeed: Bool,
        buildingMac: Bool,
        buildingAndroid: Bool,
        buildingIOS: Bool = false
    ) -> UInt64 {
        let baseSize = max(sourceBytes, 512 * 1024 * 1024)
        var needed: UInt64 = 0
        if !hasExistingSeed {
            needed += hasCompressedNSZOrXCZ ? (baseSize * 5 / 2) : (baseSize * 3 / 2)
        }
        if buildingMac {
            needed += baseSize + 1024 * 1024 * 1024 // Metal app + shader cache margin
        }
        if buildingAndroid {
            needed += 1536 * 1024 * 1024 // APK + Vulkan shaders (romfs uses APFS clone)
        }
        if buildingIOS {
            needed += 1536 * 1024 * 1024 // iOS game framework + DMMSLTR1 shader trailer (romfs uses APFS clone)
        }
        return max(needed, 2 * 1024 * 1024 * 1024)
    }

    /// Estimates required phone `/data` space for APK + optional external `.romfs` + first-boot shader cache.
    public static func estimatedPhoneRequiredBytes(
        sourceBytes: UInt64,
        hasCompressedNSZOrXCZ: Bool
    ) -> UInt64 {
        let effective = hasCompressedNSZOrXCZ ? (sourceBytes * 3 / 2) : sourceBytes
        return max(effective + 1024 * 1024 * 1024, 1536 * 1024 * 1024)
    }
}

public enum ToolchainFixKind: String, Codable, Equatable, Sendable {
    case syncEngine
    case setupPythonVenv
    case installAndroidComponents
    case installDotnet10
    case installJdk21
    case installXcodeCLI
    case installXcodegen
}

public struct ToolchainComponentStatus: Equatable, Identifiable, Sendable {
    public var id: String { name }
    public let name: String
    public let isReady: Bool
    public let resolvedPath: String?
    public let detail: String
    public let fixKind: ToolchainFixKind?

    public init(
        name: String,
        isReady: Bool,
        resolvedPath: String? = nil,
        detail: String,
        fixKind: ToolchainFixKind? = nil
    ) {
        self.name = name
        self.isReady = isReady
        self.resolvedPath = resolvedPath
        self.detail = detail
        self.fixKind = fixKind
    }
}

public struct ResolvedToolchainPaths: Equatable, Sendable {
    public let pythonPath: String?
    public let dotnetPath: String?
    public let javaHome: String?
    public let keytoolPath: String?
    public let androidHome: String?
    public let adbPath: String?
    public let ndkPath: String?
    public let cmakePath: String?
    public let dexTemplatePath: String?
    public let xcodegenPath: String?
    public let iosSDKVersion: String?

    public init(
        pythonPath: String? = nil,
        dotnetPath: String? = nil,
        javaHome: String? = nil,
        keytoolPath: String? = nil,
        androidHome: String? = nil,
        adbPath: String? = nil,
        ndkPath: String? = nil,
        cmakePath: String? = nil,
        dexTemplatePath: String? = nil,
        xcodegenPath: String? = nil,
        iosSDKVersion: String? = nil
    ) {
        self.pythonPath = pythonPath
        self.dotnetPath = dotnetPath
        self.javaHome = javaHome
        self.keytoolPath = keytoolPath
        self.androidHome = androidHome
        self.adbPath = adbPath
        self.ndkPath = ndkPath
        self.cmakePath = cmakePath
        self.dexTemplatePath = dexTemplatePath
        self.xcodegenPath = xcodegenPath
        self.iosSDKVersion = iosSDKVersion
    }
}

public struct ToolchainReport: Equatable, Sendable {
    public let components: [ToolchainComponentStatus]
    public let resolved: ResolvedToolchainPaths

    public var allReady: Bool {
        components.allSatisfy(\.isReady)
    }

    public var firstMissing: ToolchainComponentStatus? {
        components.first { !$0.isReady }
    }

    public var readySummary: String {
        if allReady {
            return "构建组件已全部就绪"
        }
        let missingNames = components.filter { !$0.isReady }.map(\.name)
        return "缺少组件：\(missingNames.joined(separator: "、"))"
    }
}

/// Probes CastNX private toolchains (`~/Library/Application Support/CastNX/toolchains/`)
/// and reuses existing Homebrew / system installations without ever touching sibling app directories.
public struct ToolchainProbe: Sendable {
    public let paths: CastNXPaths
    public let repoRoot: URL?
    public let runner: any CommandRunning

    public init(
        paths: CastNXPaths = .resolved(),
        repoRoot: URL? = nil,
        runner: any CommandRunning = SystemCommandRunner()
    ) {
        self.paths = paths
        self.repoRoot = repoRoot
        self.runner = runner
    }

    public func probe(
        forMac: Bool,
        forAndroid: Bool,
        forIOS: Bool = false,
        needsNszDecompressor: Bool = false
    ) async -> ToolchainReport {
        let fm = FileManager.default
        let env = ProcessInfo.processInfo.environment
        var items: [ToolchainComponentStatus] = []

        // 1. Pinned engine tree
        if let root = repoRoot {
            let state = EngineLayout.inspect(repoRoot: root)
            items.append(ToolchainComponentStatus(
                name: "droidplay-core 引擎",
                isReady: state.isReady,
                resolvedPath: root.appendingPathComponent(BrandConfig.engineDirectoryName).path,
                detail: state.summary,
                fixKind: state.isReady ? nil : .syncEngine
            ))
        } else {
            items.append(ToolchainComponentStatus(
                name: "droidplay-core 引擎",
                isReady: false,
                detail: "未找到 CastNX 引擎仓库路径",
                fixKind: .syncEngine
            ))
        }

        // 2. Python 3.12+ isolated venv (lz4, capstone, fontTools, zbic, optional nsz)
        let pythonPath = findPython(fm: fm)
        let pythonStatus = await checkPythonDeps(pythonPath: pythonPath, needsNsz: needsNszDecompressor)
        items.append(pythonStatus)

        // 3. .NET SDK 10 (required by nx_extract and dmsh_xlate)
        let dotnetPath = findDotnet10(fm: fm, env: env)
        items.append(ToolchainComponentStatus(
            name: ".NET SDK 10",
            isReady: dotnetPath != nil,
            resolvedPath: dotnetPath,
            detail: dotnetPath != nil ? "已就绪" : "需要 .NET SDK 10（运行 nx_extract 与着色器翻译器）",
            fixKind: dotnetPath != nil ? nil : .installDotnet10
        ))

        var javaHome: String?
        var keytoolPath: String?
        var androidHome: String?
        var adbPath: String?
        var ndkPath: String?
        var cmakePath: String?
        var dexTemplatePath: String?
        var xcodegenPath: String?
        var iosSDKVersion: String?

        if forMac {
            let metalRes = await runner.run(executable: "/usr/bin/xcrun", arguments: ["--find", "metal"], timeoutSeconds: 8)
            let metalOK = metalRes.succeeded && !metalRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            items.append(ToolchainComponentStatus(
                name: "Xcode Metal 工具链",
                isReady: metalOK,
                resolvedPath: metalOK ? metalRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines) : nil,
                detail: metalOK ? "Apple Metal 编译器已就绪" : "需要安装 Xcode 及其 Metal 工具链",
                fixKind: metalOK ? nil : .installXcodeCLI
            ))
        }

        if forAndroid {
            dexTemplatePath = findDexTemplate(fm: fm)
            let jdkFreeReady = dexTemplatePath != nil && hasJdkFreePacker(fm: fm)

            (javaHome, keytoolPath) = findJDK(fm: fm, env: env)
            if jdkFreeReady {
                items.append(ToolchainComponentStatus(
                    name: "免 JDK 精简打包",
                    isReady: true,
                    resolvedPath: dexTemplatePath,
                    detail: "预编译 DEX 模板 + mkapk/apksign 已就绪（无需 JDK 与 build-tools）",
                    fixKind: nil
                ))
            } else {
                let javacOK = javaHome.map { fm.isExecutableFile(atPath: $0 + "/bin/javac") } ?? false
                items.append(ToolchainComponentStatus(
                    name: "OpenJDK 21",
                    isReady: javacOK && keytoolPath != nil,
                    resolvedPath: javaHome,
                    detail: javacOK ? "javac / keytool 已就绪" : "回退 SDK 打包模式需要 OpenJDK 17+",
                    fixKind: javacOK ? nil : .installJdk21
                ))
            }

            androidHome = findAndroidHome(fm: fm, env: env)
            adbPath = AdbClient.findAdbBinary(paths: paths, environment: env, fileManager: fm)
            ndkPath = androidHome.flatMap { findFirstSubdir(in: $0 + "/ndk", fm: fm) }
            cmakePath = androidHome.flatMap { findFirstSubdir(in: $0 + "/cmake", fm: fm) }
            let buildTools = androidHome.flatMap { findFirstSubdir(in: $0 + "/build-tools", fm: fm) }
            let platform35 = androidHome.map { fm.fileExists(atPath: $0 + "/platforms/android-35/android.jar") } ?? false

            var sdkMissing: [String] = [
                adbPath == nil ? "adb" : nil,
                ndkPath == nil ? "NDK" : nil,
                cmakePath == nil ? "CMake" : nil,
            ].compactMap { $0 }
            if !jdkFreeReady {
                if buildTools == nil { sdkMissing.append("build-tools") }
                if !platform35 { sdkMissing.append("android-35") }
            }

            items.append(ToolchainComponentStatus(
                name: "Android SDK / NDK",
                isReady: sdkMissing.isEmpty,
                resolvedPath: androidHome,
                detail: sdkMissing.isEmpty
                    ? (jdkFreeReady ? "NDK · CMake · adb 已就绪（免 build-tools）" : "NDK · CMake · build-tools · adb 已就绪")
                    : "缺少：\(sdkMissing.joined(separator: " / "))",
                fixKind: sdkMissing.isEmpty ? nil : .installAndroidComponents
            ))
        }

        if forIOS {
            let sdkRes = await runner.run(executable: "/usr/bin/xcrun", arguments: ["--sdk", "iphoneos", "--show-sdk-version"], timeoutSeconds: 8)
            let sdkVer = sdkRes.succeeded ? sdkRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines) : ""
            let sdkMajor = Int(sdkVer.split(separator: ".").first ?? "") ?? 0
            let iosMetal = await runner.run(executable: "/usr/bin/xcrun", arguments: ["-sdk", "iphoneos", "--find", "metal"], timeoutSeconds: 8)
            let devicectl = await runner.run(executable: "/usr/bin/xcrun", arguments: ["--find", "devicectl"], timeoutSeconds: 8)
            let iosSDKReady = sdkMajor >= 26 && iosMetal.succeeded && devicectl.succeeded
            iosSDKVersion = sdkVer.isEmpty ? nil : sdkVer
            items.append(ToolchainComponentStatus(
                name: "Xcode iOS 26+ SDK",
                isReady: iosSDKReady,
                resolvedPath: iosSDKReady ? iosMetal.stdout.trimmingCharacters(in: .whitespacesAndNewlines) : nil,
                detail: iosSDKReady
                    ? "iOS \(sdkVer) SDK · Metal 4 · devicectl 已就绪"
                    : "需要 Xcode 及 iOS 26+ SDK（当前检测到：\(sdkVer.isEmpty ? "无" : sdkVer)）",
                fixKind: iosSDKReady ? nil : .installXcodeCLI
            ))

            xcodegenPath = findXcodegen(fm: fm)
            items.append(ToolchainComponentStatus(
                name: "XcodeGen",
                isReady: xcodegenPath != nil,
                resolvedPath: xcodegenPath,
                detail: xcodegenPath != nil ? "已就绪" : "需要 xcodegen 生成 iOS 共享壳与框架工程",
                fixKind: xcodegenPath != nil ? nil : .installXcodegen
            ))
        }

        let resolved = ResolvedToolchainPaths(
            pythonPath: pythonPath,
            dotnetPath: dotnetPath,
            javaHome: javaHome,
            keytoolPath: keytoolPath,
            androidHome: androidHome,
            adbPath: adbPath,
            ndkPath: ndkPath,
            cmakePath: cmakePath,
            dexTemplatePath: dexTemplatePath,
            xcodegenPath: xcodegenPath,
            iosSDKVersion: iosSDKVersion
        )
        return ToolchainReport(components: items, resolved: resolved)
    }

    /// Executes an in-place repair action for a missing toolchain component.
    public func runFix(_ kind: ToolchainFixKind) async -> CommandResult {
        switch kind {
        case .syncEngine:
            guard let root = repoRoot else {
                return CommandResult(exitCode: 1, stdout: "", stderr: "未找到 CastNX 仓库根目录")
            }
            let script = root.appendingPathComponent("tools/engine.py").path
            return await runner.run(
                executable: "/usr/bin/python3",
                arguments: ["-B", script, "sync"],
                workingDirectory: root,
                timeoutSeconds: 300
            )
        case .setupPythonVenv:
            let basePython = [
                "/opt/homebrew/bin/python3.14",
                "/opt/homebrew/bin/python3.13",
                "/opt/homebrew/bin/python3.12",
                "/opt/homebrew/bin/python3",
                "/usr/bin/python3",
            ].first { FileManager.default.isExecutableFile(atPath: $0) } ?? "/usr/bin/python3"
            let venvDir = paths.toolchainsDirectory.appendingPathComponent("venv", isDirectory: true)
            let cmd = """
            mkdir -p "\(paths.toolchainsDirectory.path)" && \
            "\(basePython)" -m venv "\(venvDir.path)" && \
            "\(venvDir.path)/bin/pip" install --upgrade lz4 capstone fonttools zbic nsz
            """
            return await runner.run(executable: "/bin/zsh", arguments: ["-c", cmd], timeoutSeconds: 300)
        case .installAndroidComponents:
            let env = ProcessInfo.processInfo.environment
            let sdkRoot = findAndroidHome(fm: .default, env: env)
                ?? paths.toolchainsDirectory.appendingPathComponent("android-sdk", isDirectory: true).path
            let sdkmanager = [
                sdkRoot + "/cmdline-tools/latest/bin/sdkmanager",
                "/opt/homebrew/share/android-commandlinetools/cmdline-tools/latest/bin/sdkmanager",
                "/opt/homebrew/bin/sdkmanager",
            ].first { FileManager.default.isExecutableFile(atPath: $0) }
            guard let mgr = sdkmanager else {
                return CommandResult(
                    exitCode: 1,
                    stdout: "",
                    stderr: "请先安装 Android 命令行工具（brew install --cask android-commandlinetools）"
                )
            }
            let (jHome, _) = findJDK(fm: .default, env: env)
            var procEnv = env
            if let jHome {
                procEnv["JAVA_HOME"] = jHome
                procEnv["PATH"] = "\(jHome)/bin:" + (procEnv["PATH"] ?? "")
            }
            let packages = (findDexTemplate(fm: .default) != nil && hasJdkFreePacker(fm: .default))
                ? #""platform-tools" "cmake;3.22.1" "ndk;28.2.13676358""#
                : #""platform-tools" "platforms;android-35" "build-tools;36.0.0" "cmake;3.22.1" "ndk;28.2.13676358""#
            let script = """
            yes | "\(mgr)" --sdk_root="\(sdkRoot)" \(packages)
            """
            return await runner.run(executable: "/bin/zsh", arguments: ["-c", script], environment: procEnv, timeoutSeconds: 600)
        case .installDotnet10:
            if FileManager.default.isExecutableFile(atPath: "/opt/homebrew/bin/brew") {
                return await runner.run(executable: "/opt/homebrew/bin/brew", arguments: ["install", "dotnet@10"], timeoutSeconds: 600)
            }
            return CommandResult(exitCode: 1, stdout: "", stderr: "请安装 .NET SDK 10（brew install dotnet@10）")
        case .installJdk21:
            if FileManager.default.isExecutableFile(atPath: "/opt/homebrew/bin/brew") {
                return await runner.run(executable: "/opt/homebrew/bin/brew", arguments: ["install", "openjdk@21"], timeoutSeconds: 600)
            }
            return CommandResult(exitCode: 1, stdout: "", stderr: "请安装 OpenJDK 21（brew install openjdk@21）")
        case .installXcodeCLI:
            return await runner.run(executable: "/usr/bin/xcode-select", arguments: ["--install"], timeoutSeconds: 30)
        case .installXcodegen:
            if FileManager.default.isExecutableFile(atPath: "/opt/homebrew/bin/brew") {
                return await runner.run(executable: "/opt/homebrew/bin/brew", arguments: ["install", "xcodegen"], timeoutSeconds: 300)
            }
            return CommandResult(exitCode: 1, stdout: "", stderr: "请安装 xcodegen（brew install xcodegen）")
        }
    }

    public func findPython(fm: FileManager = .default) -> String? {
        var candidates: [String] = [
            paths.toolchainsDirectory.appendingPathComponent("venv/bin/python").path,
        ]
        if let root = repoRoot {
            candidates.append(root.appendingPathComponent(".venv/bin/python").path)
        }
        candidates.append(contentsOf: [
            "/opt/homebrew/bin/python3.14",
            "/opt/homebrew/bin/python3.13",
            "/opt/homebrew/bin/python3.12",
            "/opt/homebrew/bin/python3",
        ])
        return candidates.first { fm.isExecutableFile(atPath: $0) }
    }

    private func checkPythonDeps(pythonPath: String?, needsNsz: Bool) async -> ToolchainComponentStatus {
        guard let py = pythonPath else {
            return ToolchainComponentStatus(
                name: "Python 隔离环境",
                isReady: false,
                detail: "未找到 Python 3.12+（需 lz4 / capstone / fonttools / zbic）",
                fixKind: .setupPythonVenv
            )
        }
        let nszCheck = needsNsz ? ", 'nsz'" : ""
        let snippet = """
        import importlib, sys
        assert sys.version_info >= (3, 12), f'Python {sys.version_info[:2]} < 3.12'
        missing = []
        for m in ['lz4', 'capstone', 'fontTools', 'zbic'\(nszCheck)]:
            try: importlib.import_module(m)
            except Exception: missing.append(m)
        print('OK' if not missing else 'MISSING:' + ','.join(missing))
        """
        let res = await runner.run(executable: py, arguments: ["-c", snippet], timeoutSeconds: 10)
        let out = res.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        if res.succeeded && out == "OK" {
            return ToolchainComponentStatus(
                name: "Python 隔离环境",
                isReady: true,
                resolvedPath: py,
                detail: needsNsz ? "lz4 · capstone · fontTools · zbic · nsz 已就绪" : "依赖已就绪"
            )
        }
        return ToolchainComponentStatus(
            name: "Python 隔离环境",
            isReady: false,
            resolvedPath: py,
            detail: out.hasPrefix("MISSING:") ? "缺少 Python 模块：\(out.dropFirst(8))" : "需要 Python 3.12+ 隔离依赖环境",
            fixKind: .setupPythonVenv
        )
    }

    public func findDotnet10(fm: FileManager = .default, env: [String: String] = ProcessInfo.processInfo.environment) -> String? {
        var candidates = [
            paths.toolchainsDirectory.appendingPathComponent("dotnet/dotnet").path,
            "/opt/homebrew/opt/dotnet@10/bin/dotnet",
            "/opt/homebrew/bin/dotnet",
            "/usr/local/share/dotnet/dotnet",
        ]
        if let root = env["DOTNET_ROOT"], !root.isEmpty {
            candidates.insert(root + "/dotnet", at: 0)
        }
        return candidates.first { fm.isExecutableFile(atPath: $0) }
    }

    public func findJDK(fm: FileManager = .default, env: [String: String] = ProcessInfo.processInfo.environment) -> (String?, String?) {
        var homes: [String] = [
            paths.toolchainsDirectory.appendingPathComponent("jdk/Contents/Home").path,
            paths.toolchainsDirectory.appendingPathComponent("jdk").path,
        ]
        if let jh = env["JAVA_HOME"], !jh.isEmpty {
            homes.insert(jh, at: 0)
        }
        homes.append(contentsOf: [
            "/opt/homebrew/opt/openjdk@21/libexec/openjdk.jdk/Contents/Home",
            "/opt/homebrew/opt/openjdk/libexec/openjdk.jdk/Contents/Home",
        ])
        for home in homes {
            let kt = home + "/bin/keytool"
            if fm.isExecutableFile(atPath: kt) {
                return (home, kt)
            }
        }
        if fm.isExecutableFile(atPath: "/usr/bin/keytool") {
            return (nil, "/usr/bin/keytool")
        }
        return (nil, nil)
    }

    public func findDexTemplate(fm: FileManager = .default, env: [String: String] = ProcessInfo.processInfo.environment) -> String? {
        var candidates: [String] = []
        if let override = env["CASTNX_DEX_TEMPLATE"]?.trimmingCharacters(in: .whitespacesAndNewlines), !override.isEmpty {
            candidates.append(override)
        }
        if let root = repoRoot {
            candidates.append(root.appendingPathComponent("tools/dex_template/classes.dex").path)
            candidates.append(root.appendingPathComponent("\(BrandConfig.engineDirectoryName)/dm/android/apk/classes.dex").path)
        }
        return candidates.first { fm.fileExists(atPath: $0) }
    }

    public func hasJdkFreePacker(fm: FileManager = .default) -> Bool {
        guard let root = repoRoot else { return false }
        let toolsDir = root.appendingPathComponent("\(BrandConfig.engineDirectoryName)/dm/android/tools", isDirectory: true)
        return fm.fileExists(atPath: toolsDir.appendingPathComponent("mkapk.py").path)
            && fm.fileExists(atPath: toolsDir.appendingPathComponent("apksign.py").path)
    }

    public func findAndroidHome(fm: FileManager = .default, env: [String: String] = ProcessInfo.processInfo.environment) -> String? {
        var candidates: [String] = [
            paths.toolchainsDirectory.appendingPathComponent("android-sdk").path,
        ]
        if let ah = env["ANDROID_HOME"] ?? env["ANDROID_SDK_ROOT"], !ah.isEmpty {
            candidates.insert(ah, at: 0)
        }
        candidates.append(contentsOf: [
            "/opt/homebrew/share/android-commandlinetools",
            (NSHomeDirectory() as NSString).appendingPathComponent("Library/Android/sdk"),
        ])
        return candidates.first { fm.fileExists(atPath: $0) }
    }

    public func findXcodegen(fm: FileManager = .default) -> String? {
        [
            "/opt/homebrew/bin/xcodegen",
            "/usr/local/bin/xcodegen",
            paths.toolchainsDirectory.appendingPathComponent("bin/xcodegen").path,
        ].first { fm.isExecutableFile(atPath: $0) }
    }

    private func findFirstSubdir(in dir: String, fm: FileManager) -> String? {
        guard let entries = try? fm.contentsOfDirectory(atPath: dir) else { return nil }
        let sorted = entries.filter { !$0.hasPrefix(".") }.sorted {
            $0.compare($1, options: .numeric) == .orderedDescending
        }
        guard let top = sorted.first else { return nil }
        return dir + "/" + top
    }
}
