import Foundation

public enum AndroidGPUVendor: String, Codable, Equatable, Sendable {
    case mali
    case adreno
    case xclipse
    case unknown

    public var displayName: String {
        switch self {
        case .mali: return "Mali"
        case .adreno: return "Adreno"
        case .xclipse: return "Xclipse"
        case .unknown: return "未知 GPU"
        }
    }

    public var supportsTurnip: Bool {
        self == .adreno
    }
}

public struct AndroidDeviceInfo: Codable, Equatable, Identifiable, Sendable {
    public var id: String { serial }
    public let serial: String
    public let displayName: String
    public let shortName: String
    public let soc: String
    public let androidVersion: String
    public let sdkInt: Int?
    public let pageSizeBytes: Int?
    public let gpuModel: String
    public let gpuVendor: AndroidGPUVendor
    public let freeDataBytes: UInt64?
    public let totalDataBytes: UInt64?
    public let isWireless: Bool

    public init(
        serial: String,
        displayName: String,
        shortName: String,
        soc: String,
        androidVersion: String,
        sdkInt: Int? = nil,
        pageSizeBytes: Int? = nil,
        gpuModel: String,
        gpuVendor: AndroidGPUVendor,
        freeDataBytes: UInt64?,
        totalDataBytes: UInt64? = nil,
        isWireless: Bool = false
    ) {
        self.serial = serial
        self.displayName = displayName
        self.shortName = shortName
        self.soc = soc
        self.androidVersion = androidVersion
        self.sdkInt = sdkInt
        self.pageSizeBytes = pageSizeBytes
        self.gpuModel = gpuModel
        self.gpuVendor = gpuVendor
        self.freeDataBytes = freeDataBytes
        self.totalDataBytes = totalDataBytes
        self.isWireless = isWireless
    }

    public var freeSpaceText: String {
        guard let free = freeDataBytes else { return "未知" }
        return ByteFormatter.format(free)
    }

    public var inlineSummary: String {
        var parts = [displayName]
        if !soc.isEmpty { parts.append(soc) }
        if !androidVersion.isEmpty { parts.append("Android \(androidVersion)") }
        if freeDataBytes != nil { parts.append("剩余 \(freeSpaceText)") }
        parts.append("GPU \(gpuModel.isEmpty ? gpuVendor.displayName : gpuModel)")
        return parts.joined(separator: " · ")
    }
}

/// Seven idle/discovery ADB connection states defined in `docs/02-ui-ux-design-spec.md` §4.4.
public enum AdbConnectionState: Equatable, Sendable {
    case noAdb
    case noDevice
    case unauthorized(serial: String)
    case offline(serial: String)
    case ready(AndroidDeviceInfo)
    case multipleDevices(devices: [AndroidDeviceInfo], selectedSerial: String)
    case wirelessPairing

    public var isReady: Bool {
        switch self {
        case .ready, .multipleDevices: return true
        default: return false
        }
    }

    public var activeDevice: AndroidDeviceInfo? {
        switch self {
        case .ready(let device):
            return device
        case .multipleDevices(let devices, let selectedSerial):
            return devices.first { $0.serial == selectedSerial } ?? devices.first
        default:
            return nil
        }
    }

    public var statusLabel: String {
        switch self {
        case .noAdb: return "未安装 adb"
        case .noDevice: return "没有设备"
        case .unauthorized: return "未授权"
        case .offline: return "离线"
        case .ready: return "就绪"
        case .multipleDevices: return "多台设备"
        case .wirelessPairing: return "无线调试配对"
        }
    }

    public var pillText: String {
        switch self {
        case .noAdb: return "需要连接工具"
        case .noDevice: return "没有设备"
        case .unauthorized: return "等待授权"
        case .offline: return "连接不稳定"
        case .ready(let d): return "\(d.shortName) · 已连接"
        case .multipleDevices(let devices, _): return "\(devices.count) 台设备"
        case .wirelessPairing: return "无线调试"
        }
    }

    public var message: String {
        switch self {
        case .noAdb:
            return "需要安装 Android 连接工具（adb）"
        case .noDevice:
            return "用数据线连接手机，或使用无线调试"
        case .unauthorized:
            return "请在手机上点「允许 USB 调试」"
        case .offline:
            return "连接不稳定，请重新插拔"
        case .ready(let d):
            return d.inlineSummary
        case .multipleDevices:
            return activeDevice?.inlineSummary ?? "请选择目标设备"
        case .wirelessPairing:
            return "输入手机无线调试的六位配对码与 IP:端口"
        }
    }
}

public struct PhoneSpaceCheckResult: Equatable, Sendable {
    public let sufficient: Bool
    public let availableBytes: UInt64?
    public let requiredBytes: UInt64
    public let deficitBytes: UInt64

    public init(sufficient: Bool, availableBytes: UInt64?, requiredBytes: UInt64) {
        self.sufficient = sufficient
        self.availableBytes = availableBytes
        self.requiredBytes = requiredBytes
        if let avail = availableBytes, requiredBytes > avail {
            self.deficitBytes = requiredBytes - avail
        } else {
            self.deficitBytes = 0
        }
    }
}

public struct PhoneSaveBackupResult: Equatable, Sendable {
    public let pulledFiles: [URL]
    public let destinationDirectory: URL
    public let message: String

    public init(pulledFiles: [URL], destinationDirectory: URL, message: String) {
        self.pulledFiles = pulledFiles
        self.destinationDirectory = destinationDirectory
        self.message = message
    }
}

public struct UsbDebuggingBrandGuide: Identifiable, Equatable, Sendable {
    public var id: String { brand }
    public let brand: String
    public let steps: [String]
}

/// Real `adb` discovery, device profiling, `/data` free-space preflight, wireless pairing,
/// and phone save export backup (`Android/media/<pkg>/export/`).
public struct AdbClient: Sendable {
    public struct RawDeviceEntry: Equatable, Sendable {
        public let serial: String
        public let state: String
        public let modelToken: String?
    }

    public let paths: CastNXPaths
    public let runner: any CommandRunning

    public init(paths: CastNXPaths = .resolved(), runner: any CommandRunning = SystemCommandRunner()) {
        self.paths = paths
        self.runner = runner
    }

    /// Brand-specific USB debugging guides with ColorOS prioritized first (`docs/02-ui-ux-design-spec.md` §4.4).
    public static let usbDebuggingGuides: [UsbDebuggingBrandGuide] = [
        UsbDebuggingBrandGuide(
            brand: "OPPO / 一加（ColorOS · 优先）",
            steps: [
                "打开「设置 → 关于本机 → 版本信息」，连点 7 次「版本号」开启开发者模式",
                "进入「设置 → 系统与更新 → 开发者选项」，打开「USB 调试」",
                "同一页面下拉打开「禁止权限监控」（避免 ColorOS 拦截 adb 推送/安装）",
                "用数据线连接 Mac，在手机弹窗点「允许 USB 调试」；安装 APK 时请在手机端确认 ColorOS 安装页",
            ]
        ),
        UsbDebuggingBrandGuide(
            brand: "无线调试（Android 11+ 免数据线）",
            steps: [
                "确保手机与 Mac 连在同一个 Wi-Fi 下",
                "在「开发者选项」中开启「无线调试」，点「使用配对码配对设备」",
                "在 CastNX 顶栏设备浮层点击「无线调试配对」，填入 6 位配对码与 IP:端口",
            ]
        ),
        UsbDebuggingBrandGuide(
            brand: "其他 Android 品牌（Pixel / 三星 / 小米等）",
            steps: [
                "打开「设置 → 关于手机」，连点 7 次「版本号」开启开发者选项",
                "在「开发者选项」中打开「USB 调试」（小米/澎湃 OS 需同时开启「USB 安装」）",
                "连接 Mac 后在手机上勾选「一律允许」并点击确定",
            ]
        ),
    ]

    public static func findAdbBinary(
        paths: CastNXPaths = .resolved(),
        environment: [String: String] = ProcessInfo.processInfo.environment,
        fileManager: FileManager = .default
    ) -> String? {
        var candidates: [String] = [
            paths.toolchainsDirectory.appendingPathComponent("android-sdk/platform-tools/adb").path,
        ]
        if let androidHome = environment["ANDROID_HOME"] ?? environment["ANDROID_SDK_ROOT"], !androidHome.isEmpty {
            candidates.append((androidHome as NSString).appendingPathComponent("platform-tools/adb"))
        }
        candidates.append(contentsOf: [
            "/opt/homebrew/bin/adb",
            "/opt/homebrew/share/android-commandlinetools/platform-tools/adb",
            "/usr/local/bin/adb",
            (NSHomeDirectory() as NSString).appendingPathComponent("Library/Android/sdk/platform-tools/adb"),
        ])
        if let pathEnv = environment["PATH"] {
            for dir in pathEnv.split(separator: ":") {
                candidates.append(String(dir) + "/adb")
            }
        }
        for path in candidates where fileManager.isExecutableFile(atPath: path) {
            return path
        }
        return nil
    }

    public static func parseDevicesList(_ output: String) -> [RawDeviceEntry] {
        var entries: [RawDeviceEntry] = []
        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty || line.hasPrefix("List of devices") || line.hasPrefix("*") {
                continue
            }
            let parts = line.split(whereSeparator: \.isWhitespace).map(String.init)
            guard parts.count >= 2 else { continue }
            let serial = parts[0]
            let state = parts[1]
            let model = parts.dropFirst(2)
                .first { $0.hasPrefix("model:") }
                .map { String($0.dropFirst("model:".count)) }
            entries.append(RawDeviceEntry(serial: serial, state: state, modelToken: model))
        }
        return entries
    }

    /// Parses `adb shell df -k /data` output (1K-blocks columns: Filesystem, 1K-blocks, Used, Available, Use%, Mounted).
    public static func parseDfDataFreeBytes(_ output: String) -> (available: UInt64, total: UInt64)? {
        let lines = output
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard lines.count >= 2 else { return nil }
        for line in lines.dropFirst() {
            let cols = line.split(whereSeparator: \.isWhitespace).map(String.init)
            // Standard POSIX df -k has 6 columns; wrapped lines may have 5 numeric columns starting at index 0.
            if cols.count >= 5,
               let totalKB = UInt64(cols[cols.count - 5]),
               let availKB = UInt64(cols[cols.count - 3]) {
                return (available: availKB * 1024, total: totalKB * 1024)
            }
            if cols.count >= 4,
               let totalKB = UInt64(cols[1]),
               let availKB = UInt64(cols[3]) {
                return (available: availKB * 1024, total: totalKB * 1024)
            }
        }
        return nil
    }

    public static func classifyGPU(rawGPUString: String) -> (model: String, vendor: AndroidGPUVendor) {
        let cleaned = rawGPUString.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = cleaned.lowercased()
        if lower.contains("mali") || lower.contains("immortalis") {
            return (cleaned.isEmpty ? "Mali" : cleaned, .mali)
        }
        if lower.contains("adreno") || lower.contains("qualcomm") {
            return (cleaned.isEmpty ? "Adreno" : cleaned, .adreno)
        }
        if lower.contains("xclipse") || lower.contains("amd") {
            return (cleaned.isEmpty ? "Xclipse" : cleaned, .xclipse)
        }
        return (cleaned, .unknown)
    }

    public func probeState(
        adbPath: String? = nil,
        selectedSerial: String? = nil
    ) async -> AdbConnectionState {
        guard let adb = adbPath ?? Self.findAdbBinary(paths: paths) else {
            return .noAdb
        }
        let res = await runner.run(executable: adb, arguments: ["devices", "-l"], timeoutSeconds: 8)
        guard res.succeeded else {
            return .noDevice
        }
        let entries = Self.parseDevicesList(res.stdout)
        if entries.isEmpty {
            return .noDevice
        }
        let readyEntries = entries.filter { $0.state == "device" }
        if readyEntries.isEmpty {
            if let unauth = entries.first(where: { $0.state == "unauthorized" }) {
                return .unauthorized(serial: unauth.serial)
            }
            if let off = entries.first(where: { $0.state == "offline" }) {
                return .offline(serial: off.serial)
            }
            return .noDevice
        }

        var detailed: [AndroidDeviceInfo] = []
        for entry in readyEntries {
            let info = await probeDeviceInfo(adb: adb, serial: entry.serial, fallbackModel: entry.modelToken)
            detailed.append(info)
        }
        if detailed.count == 1, let only = detailed.first {
            return .ready(only)
        }
        let chosen = selectedSerial.flatMap { s in detailed.first(where: { $0.serial == s })?.serial }
            ?? detailed[0].serial
        return .multipleDevices(devices: detailed, selectedSerial: chosen)
    }

    public func probeDeviceInfo(
        adb: String,
        serial: String,
        fallbackModel: String? = nil
    ) async -> AndroidDeviceInfo {
        let shellScript = """
        echo "MARKET=$(getprop ro.vendor.oplus.market.name)$(getprop ro.product.marketname)"
        echo "MODEL=$(getprop ro.product.model)"
        echo "BRAND=$(getprop ro.product.manufacturer)"
        echo "SOC=$(getprop ro.soc.model)"
        echo "PLAT=$(getprop ro.board.platform)"
        echo "REL=$(getprop ro.build.version.release)"
        echo "SDK=$(getprop ro.build.version.sdk)"
        echo "PAGE=$(getconf PAGE_SIZE 2>/dev/null)"
        echo "GPU=$(dumpsys SurfaceFlinger 2>/dev/null | grep -iE 'GLES:|Mali|Adreno|Xclipse|Immortalis' | head -n 1)"
        echo "DF_BEGIN"
        df -k /data 2>/dev/null
        echo "DF_END"
        """
        let res = await runner.run(
            executable: adb,
            arguments: ["-s", serial, "shell", shellScript],
            timeoutSeconds: 10
        )

        var kv: [String: String] = [:]
        var dfLines: [String] = []
        var inDf = false
        for rawLine in res.stdout.split(whereSeparator: \.isNewline) {
            let line = String(rawLine).trimmingCharacters(in: .newlines)
            if line == "DF_BEGIN" { inDf = true; continue }
            if line == "DF_END" { inDf = false; continue }
            if inDf {
                dfLines.append(line)
                continue
            }
            if let eq = line.firstIndex(of: "=") {
                let key = String(line[..<eq])
                let val = String(line[line.index(after: eq)...]).trimmingCharacters(in: .whitespacesAndNewlines)
                kv[key] = val
            }
        }

        let market = kv["MARKET"].flatMap { raw -> String? in
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            // Deduplicate if both oplus and generic market props returned the same name
            let half = trimmed.count / 2
            if trimmed.count % 2 == 0,
               trimmed.prefix(half) == trimmed.suffix(half) {
                return String(trimmed.prefix(half))
            }
            return trimmed
        }
        let model = kv["MODEL"].flatMap { $0.isEmpty ? nil : $0 } ?? fallbackModel ?? serial
        let brand = kv["BRAND"].flatMap { $0.isEmpty ? nil : $0 } ?? ""
        let displayName: String
        if let market {
            displayName = market
        } else if !brand.isEmpty && !model.lowercased().hasPrefix(brand.lowercased()) {
            displayName = "\(brand) \(model)"
        } else {
            displayName = model
        }
        let shortName = displayName
            .replacingOccurrences(of: "OPPO ", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let soc = kv["SOC"].flatMap { $0.isEmpty ? nil : $0 }
            ?? kv["PLAT"].flatMap { $0.isEmpty ? nil : $0 }
            ?? ""
        let rel = kv["REL"] ?? ""
        let sdkInt = kv["SDK"].flatMap { Int($0) }
        let pageSize = kv["PAGE"].flatMap { Int($0) }

        let rawGPU = extractGPUModel(from: kv["GPU"] ?? "")
        let gpuInfo = Self.classifyGPU(rawGPUString: rawGPU)
        let dfParsed = Self.parseDfDataFreeBytes(dfLines.joined(separator: "\n"))

        return AndroidDeviceInfo(
            serial: serial,
            displayName: displayName,
            shortName: shortName.isEmpty ? displayName : shortName,
            soc: soc,
            androidVersion: rel,
            sdkInt: sdkInt,
            pageSizeBytes: pageSize,
            gpuModel: gpuInfo.model,
            gpuVendor: gpuInfo.vendor,
            freeDataBytes: dfParsed?.available,
            totalDataBytes: dfParsed?.total,
            isWireless: serial.contains(":")
        )
    }

    public func checkPhoneFreeSpace(
        adbPath: String? = nil,
        serial: String,
        requiredBytes: UInt64
    ) async -> PhoneSpaceCheckResult {
        guard let adb = adbPath ?? Self.findAdbBinary(paths: paths) else {
            return PhoneSpaceCheckResult(sufficient: false, availableBytes: nil, requiredBytes: requiredBytes)
        }
        let res = await runner.run(executable: adb, arguments: ["-s", serial, "shell", "df", "-k", "/data"], timeoutSeconds: 8)
        let parsed = Self.parseDfDataFreeBytes(res.stdout)
        guard let avail = parsed?.available else {
            return PhoneSpaceCheckResult(sufficient: false, availableBytes: nil, requiredBytes: requiredBytes)
        }
        return PhoneSpaceCheckResult(
            sufficient: avail >= requiredBytes,
            availableBytes: avail,
            requiredBytes: requiredBytes
        )
    }

    public func pairWireless(
        adbPath: String? = nil,
        address: String,
        pairingCode: String
    ) async -> CommandResult {
        guard let adb = adbPath ?? Self.findAdbBinary(paths: paths) else {
            return CommandResult(exitCode: 127, stdout: "", stderr: "未找到 adb 工具")
        }
        let cleanAddr = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanCode = pairingCode.trimmingCharacters(in: .whitespacesAndNewlines)
        return await runner.run(
            executable: adb,
            arguments: ["pair", cleanAddr, cleanCode],
            timeoutSeconds: 20
        )
    }

    public func launchGame(
        adbPath: String? = nil,
        serial: String,
        titleID: String
    ) async -> CommandResult {
        guard let adb = adbPath ?? Self.findAdbBinary(paths: paths) else {
            return CommandResult(exitCode: 127, stdout: "", stderr: "未找到 adb 工具")
        }
        guard let pkg = try? BrandConfig.androidGamePackage(for: titleID) else {
            return CommandResult(exitCode: 2, stdout: "", stderr: "无效的 TitleID：\(titleID)")
        }
        return await runner.run(
            executable: adb,
            arguments: ["-s", serial, "shell", "monkey", "-p", pkg, "-c", "android.intent.category.LAUNCHER", "1"],
            timeoutSeconds: 15
        )
    }

    /// Pulls exported save archives from `/sdcard/Android/media/<pkg>/export/` into CastNX's isolated saves directory.
    public func backupPhoneSaves(
        adbPath: String? = nil,
        serial: String,
        titleID: String
    ) async throws -> PhoneSaveBackupResult {
        let fileManager = FileManager.default
        guard let adb = adbPath ?? Self.findAdbBinary(paths: paths) else {
            throw AdbClientError.adbMissing
        }
        let pkg = try BrandConfig.androidGamePackage(for: titleID)
        let remoteExportDir = "/sdcard/Android/media/\(pkg)/export"

        let listRes = await runner.run(
            executable: adb,
            arguments: ["-s", serial, "shell", "ls -1 \(remoteExportDir) 2>/dev/null"],
            timeoutSeconds: 10
        )
        let filenames = listRes.stdout
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.lowercased().hasSuffix(".zip") }

        let destDir = try paths.saveDirectory(for: titleID)
            .appendingPathComponent("phone-backups", isDirectory: true)
        try fileManager.createDirectory(at: destDir, withIntermediateDirectories: true)

        guard !filenames.isEmpty else {
            return PhoneSaveBackupResult(
                pulledFiles: [],
                destinationDirectory: destDir,
                message: "手机的 \(remoteExportDir) 暂无已导出的存档；请先在手机游戏顶部点「≡ → 导出存档」后再备份"
            )
        }

        var pulled: [URL] = []
        for name in filenames {
            let remotePath = "\(remoteExportDir)/\(name)"
            let localPath = destDir.appendingPathComponent(name, isDirectory: false)
            let pullRes = await runner.run(
                executable: adb,
                arguments: ["-s", serial, "pull", remotePath, localPath.path],
                timeoutSeconds: 60
            )
            if pullRes.succeeded {
                pulled.append(localPath)
            }
        }
        if pulled.isEmpty {
            throw AdbClientError.transferFailed("拉取存档失败，请检查手机 USB 连接是否正常")
        }
        return PhoneSaveBackupResult(
            pulledFiles: pulled,
            destinationDirectory: destDir,
            message: "已从手机备份 \(pulled.count) 个存档快照到 \(destDir.path)"
        )
    }

    private func extractGPUModel(from line: String) -> String {
        // Example: "GLES: ARM, Mali-G1-Ultra MC12, OpenGL ES 3.2 v1.r54p1..."
        if let glesRange = line.range(of: "GLES:") {
            let after = line[glesRange.upperBound...]
            let parts = after.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            if parts.count >= 2 {
                return parts[1]
            }
            return after.trimmingCharacters(in: .whitespaces)
        }
        return line.trimmingCharacters(in: .whitespaces)
    }
}

public enum AdbClientError: Error, LocalizedError, Equatable, Sendable {
    case adbMissing
    case transferFailed(String)

    public var errorDescription: String? {
        switch self {
        case .adbMissing:
            return "未检测到 Android 连接工具（adb）"
        case .transferFailed(let detail):
            return detail
        }
    }
}
