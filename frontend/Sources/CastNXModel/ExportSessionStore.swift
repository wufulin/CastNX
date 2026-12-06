import CastNXCore
import Combine
import Foundation

public enum ExportSessionPhase: Equatable, Sendable {
    case idle
    case running
    case failed(ExportFailureInfo)
    case completed
}

public enum SigningKeyModalStep: Equatable, Sendable {
    case choose
    case generateBackup
    case importExisting
}

/// `@MainActor` store coordinating the Export Page, inline Preflight, Mandatory Signing Key Modal (D-004),
/// and live Mac + Android build progress session (`P1.3` / `P1.5` / `P1.6`).
@MainActor
public final class ExportSessionStore: ObservableObject {
    // MARK: - Export Page Configuration
    @Published public var macSelected: Bool = true
    @Published public var androidSelected: Bool = true
    @Published public var macEngineOverride: MacEngineOption?
    @Published public var drawerExpanded: Bool = false
    @Published public var androidExportOnly: Bool = false
    @Published public var androidForceExternalRomfs: Bool = false

    // MARK: - Inline Preflight State
    @Published public var showPreflight: Bool = false
    @Published public var preflightRunning: Bool = false
    @Published public var preflightPassed: Bool = false
    @Published public var preflightItems: [PreflightCheckItem] = []
    @Published public var isFixingPreflight: Bool = false

    // MARK: - Signing Key Modal State (D-004)
    @Published public var showSigningKeyModal: Bool = false
    @Published public var signingModalStep: SigningKeyModalStep = .choose
    @Published public var selectedBackupLocationLabel: String?
    @Published public var selectedImportKeyURL: URL?
    @Published public var importBackupAcknowledged: Bool = false
    @Published public var signingModalBusy: Bool = false
    @Published public var signingModalError: String?

    // MARK: - Live Build Session State
    @Published public private(set) var phase: ExportSessionPhase = .idle
    @Published public private(set) var activeGame: GameCatalogEntry?
    @Published public private(set) var activeRequest: ExportBuildRequest?
    @Published public private(set) var platformQueue: [PlatformTarget] = []
    @Published public private(set) var currentPlatform: PlatformTarget?
    @Published public private(set) var milestoneStates: [PlatformTarget: [ExportMilestoneKind: MilestoneRunState]] = [:]
    @Published public private(set) var artifactsByPlatform: [PlatformTarget: ExportPlatformArtifacts] = [:]
    @Published public private(set) var reusedSeedForAndroid: Bool = false
    @Published public private(set) var elapsedSeconds: Int = 0
    @Published public private(set) var transferSpeedMiBPerSec: Double?
    @Published public private(set) var logs: [String] = []
    @Published public var logExpanded: Bool = false

    private let paths: CastNXPaths
    private let library: LibraryStore
    private let engineStatus: EngineStatusStore
    private let deviceStore: AndroidDeviceStore

    private var activeRunner: ExportPipelineRunner?
    private var buildTask: Task<Void, Never>?
    private var timerTask: Task<Void, Never>?
    private var sessionStartDate: Date?
    private var lastToolchain: ResolvedToolchainPaths?
    private var activeMilestoneByPlatform: [PlatformTarget: ExportMilestoneKind] = [:]
    private var onNavigateToSession: (() -> Void)?
    private var onToast: ((String) -> Void)?

    public init(
        paths: CastNXPaths,
        library: LibraryStore,
        engineStatus: EngineStatusStore,
        deviceStore: AndroidDeviceStore
    ) {
        self.paths = paths
        self.library = library
        self.engineStatus = engineStatus
        self.deviceStore = deviceStore
    }

    public func bindCallbacks(
        onNavigateToSession: @escaping () -> Void,
        onToast: @escaping (String) -> Void
    ) {
        self.onNavigateToSession = onNavigateToSession
        self.onToast = onToast
    }

    // MARK: - Export Page Helpers

    public func prepareForExport(game: GameCatalogEntry) {
        activeGame = game
        macEngineOverride = nil
        showPreflight = false
        preflightItems = []
        preflightPassed = false
        preflightRunning = false
        androidForceExternalRomfs = game.isLargeGameOver2GiB
    }

    public var selectedPlatforms: [PlatformTarget] {
        var list: [PlatformTarget] = []
        if macSelected { list.append(.macOS) }
        if androidSelected { list.append(.android) }
        return list
    }

    public func effectiveMacEngine(for game: GameCatalogEntry) -> MacEngineOption {
        let available = EngineCatalog.availableMacEngines(for: game.titleID)
        if let override = macEngineOverride, available.contains(override) {
            return override
        }
        return EngineCatalog.defaultMacEngine(
            for: game.titleID,
            macSelected: macSelected,
            androidSelected: androidSelected
        )
    }

    public func drawerSummary(for game: GameCatalogEntry) -> String {
        var parts: [String] = []
        if macSelected {
            parts.append("Mac \(effectiveMacEngine(for: game).shortName)")
        }
        if androidSelected {
            parts.append("Android 通用引擎")
        }
        return parts.isEmpty ? "未选择平台" : parts.joined(separator: " · ")
    }

    public func togglePlatform(_ target: PlatformTarget) {
        switch target {
        case .macOS: macSelected.toggle()
        case .android: androidSelected.toggle()
        case .windowsX64, .iOS: return
        }
        macEngineOverride = nil
        showPreflight = false
    }

    // MARK: - Inline Preflight (P1.3 & P1.4)

    public func startPreflight(for game: GameCatalogEntry) {
        guard !selectedPlatforms.isEmpty, !preflightRunning else { return }
        activeGame = game
        showPreflight = true
        preflightRunning = true
        preflightPassed = false

        let installToPhone = androidSelected && !androidExportOnly
        var items: [PreflightCheckItem] = [
            PreflightCheckItem(kind: .toolchain, label: "工具链"),
        ]
        if installToPhone {
            items.append(PreflightCheckItem(kind: .deviceAuth, label: "设备授权"))
        }
        items.append(PreflightCheckItem(
            kind: .freeSpace,
            label: installToPhone ? "手机剩余空间" : "这台 Mac 剩余空间"
        ))
        items.append(PreflightCheckItem(
            kind: .prodKeys,
            label: game.switchGeneration == .switch2 ? "Switch 2 解包检查" : "prod.keys"
        ))
        preflightItems = items

        Task { [weak self] in
            await self?.runPreflightSteps(game: game, installToPhone: installToPhone)
        }
    }

    private func runPreflightSteps(game: GameCatalogEntry, installToPhone: Bool) async {
        defer { preflightRunning = false }

        for idx in preflightItems.indices {
            preflightItems[idx].status = .checking
            let kind = preflightItems[idx].kind

            switch kind {
            case .toolchain:
                let report = await engineStatus.probeToolchain(
                    forMac: macSelected,
                    forAndroid: androidSelected,
                    needsNsz: game.containsCompressedContainer
                )
                lastToolchain = report.resolved
                if report.allReady {
                    let detail = androidSelected ? ".NET 10 与 Android 组件已就绪" : "Mac 构建组件已就绪"
                    preflightItems[idx].status = .passed(detail: detail)
                } else {
                    let missing = report.firstMissing
                    let fix = missing?.fixKind ?? .syncEngine
                    let btnTitle: String
                    switch fix {
                    case .syncEngine: btnTitle = "同步引擎"
                    case .setupPythonVenv: btnTitle = "配置 Python 环境"
                    case .installAndroidComponents: btnTitle = "安装 Android 组件"
                    case .installDotnet10: btnTitle = "安装 .NET 10"
                    case .installJdk21: btnTitle = "安装 OpenJDK 21"
                    case .installXcodeCLI: btnTitle = "安装 Xcode 工具"
                    }
                    preflightItems[idx].status = .failed(
                        message: missing?.detail ?? report.readySummary,
                        primaryAction: .repairToolchain(fix, buttonTitle: btnTitle),
                        allowExportOnlyFallback: false
                    )
                    return
                }

            case .deviceAuth:
                await deviceStore.refresh()
                if let dev = deviceStore.activeDevice {
                    preflightItems[idx].status = .passed(detail: dev.displayName)
                } else {
                    let action: PreflightFixAction
                    switch deviceStore.state {
                    case .noAdb:
                        action = .repairToolchain(.installAndroidComponents, buttonTitle: "安装")
                    case .noDevice:
                        action = .openUsbGuide
                    default:
                        action = .retryCheck(buttonTitle: "我已操作，重新检查")
                    }
                    preflightItems[idx].status = .failed(
                        message: deviceStore.state.message,
                        primaryAction: action,
                        allowExportOnlyFallback: true
                    )
                    return
                }

            case .freeSpace:
                let hasSeed = (try? paths.buildSeedDirectory(for: game.titleID))
                    .map { FileManager.default.fileExists(atPath: $0.appendingPathComponent("seed.json").path) } ?? false

                if installToPhone {
                    let req = DiskSpaceProbe.estimatedPhoneRequiredBytes(
                        sourceBytes: game.totalSizeBytes,
                        hasCompressedNSZOrXCZ: game.containsCompressedContainer
                    )
                    let check = await deviceStore.checkPhoneFreeSpace(requiredBytes: req)
                    if check.sufficient, let avail = check.availableBytes {
                        preflightItems[idx].status = .passed(detail: "剩余 \(ByteFormatter.format(avail))")
                    } else if let avail = check.availableBytes {
                        let msg = "手机剩余空间不足（当前 \(ByteFormatter.format(avail))，还差 \(ByteFormatter.format(check.deficitBytes))）"
                        preflightItems[idx].status = .failed(
                            message: msg,
                            primaryAction: .retryCheck(buttonTitle: "空间够了，重试"),
                            allowExportOnlyFallback: true
                        )
                        return
                    } else {
                        preflightItems[idx].status = .failed(
                            message: "无法读取手机 /data 剩余空间，请确认 USB 调试授权",
                            primaryAction: .retryCheck(buttonTitle: "重新检查"),
                            allowExportOnlyFallback: true
                        )
                        return
                    }
                } else {
                    let req = DiskSpaceProbe.estimatedMacRequiredBytes(
                        sourceBytes: game.totalSizeBytes,
                        hasCompressedNSZOrXCZ: game.containsCompressedContainer,
                        hasExistingSeed: hasSeed,
                        buildingMac: macSelected,
                        buildingAndroid: androidSelected
                    )
                    if let avail = DiskSpaceProbe.availableBytes(at: engineStatus.exportRootDirectory) {
                        if avail >= req {
                            preflightItems[idx].status = .passed(detail: "剩余 \(ByteFormatter.format(avail))")
                        } else {
                            let deficit = req - avail
                            preflightItems[idx].status = .failed(
                                message: "这台 Mac 剩余空间不足（当前 \(ByteFormatter.format(avail))，预计还差 \(ByteFormatter.format(deficit))）",
                                primaryAction: .retryCheck(buttonTitle: "空间够了，重试"),
                                allowExportOnlyFallback: false
                            )
                            return
                        }
                    } else {
                        preflightItems[idx].status = .passed(detail: "空间检查就绪")
                    }
                }

            case .prodKeys:
                engineStatus.refresh()
                if !game.requiresProdKeys || game.switchGeneration == .switch2 {
                    preflightItems[idx].status = .passed(detail: "免密钥（.nup / 导出目录 / 构建种子）")
                } else if engineStatus.hasProdKeys {
                    preflightItems[idx].status = .passed(detail: engineStatus.prodKeysValidation?.summary ?? "可以解开本体与更新")
                } else {
                    preflightItems[idx].status = .failed(
                        message: "Switch 1 游戏需要导入 prod.keys 才能解密",
                        primaryAction: .importProdKeys,
                        allowExportOnlyFallback: false
                    )
                    return
                }
            }
        }

        preflightPassed = true
        proceedAfterPreflight(for: game)
    }

    public func repairPreflightToolchain(_ fix: ToolchainFixKind) async {
        guard let game = activeGame else { return }
        isFixingPreflight = true
        let res = await engineStatus.repairToolchain(fix)
        isFixingPreflight = false
        if !res.succeeded {
            onToast?("组件修复未完成：\(res.combinedOutput.split(whereSeparator: \.isNewline).last ?? "")")
        }
        startPreflight(for: game)
    }

    public func switchToExportOnlyAndRecheck() {
        androidExportOnly = true
        if let game = activeGame {
            startPreflight(for: game)
        }
    }

    private func proceedAfterPreflight(for game: GameCatalogEntry) {
        engineStatus.refresh()
        if androidSelected && !engineStatus.keystoreStatus.canProceedWithAndroidExport {
            // Mandatory D-004 Signing Key Backup Gate!
            showPreflight = false
            openSigningKeyModal()
            return
        }
        showPreflight = false
        beginSession(for: game, experimentalBuild: false, installOnlyRetry: false)
    }

    // MARK: - Mandatory Signing Key Modal (P1.5, D-004)

    public func openSigningKeyModal() {
        signingModalStep = .choose
        selectedBackupLocationLabel = nil
        selectedImportKeyURL = nil
        importBackupAcknowledged = false
        signingModalError = nil
        showSigningKeyModal = true
    }

    public func closeSigningKeyModal() {
        showSigningKeyModal = false
        signingModalError = nil
    }

    public func generateAndBackupKeystore(to backupURL: URL, label: String) async {
        signingModalBusy = true
        signingModalError = nil
        defer { signingModalBusy = false }
        do {
            _ = try await engineStatus.generateAndBackupKeystore(
                to: backupURL,
                locationLabel: label,
                keytoolPath: lastToolchain?.keytoolPath
            )
            selectedBackupLocationLabel = label
        } catch {
            signingModalError = error.localizedDescription
        }
    }

    public func confirmImportKeystoreAndContinue() {
        guard let url = selectedImportKeyURL else {
            signingModalError = "请先选择 .p12 或 .jks 密钥文件"
            return
        }
        signingModalError = nil
        do {
            _ = try engineStatus.importExistingKeystore(from: url, backupAcknowledged: importBackupAcknowledged)
            completeSigningGateAndStartBuild()
        } catch {
            signingModalError = error.localizedDescription
        }
    }

    public func completeSigningGateAndStartBuild() {
        guard engineStatus.keystoreStatus.canProceedWithAndroidExport else {
            signingModalError = "请先完成签名密钥备份确认后再继续出包"
            return
        }
        showSigningKeyModal = false
        if let game = activeGame {
            beginSession(for: game, experimentalBuild: false, installOnlyRetry: false)
        }
    }

    // MARK: - Live Build Session Execution (P1.6)

    public func beginSession(
        for game: GameCatalogEntry,
        experimentalBuild: Bool,
        installOnlyRetry: Bool
    ) {
        guard let sourceDir = game.sourceDirectory else {
            onToast?("游戏源文件目录无效，请重新拖入游戏文件")
            return
        }
        let platforms = selectedPlatforms
        guard !platforms.isEmpty else { return }

        // Hard D-004 guard even if called programmatically
        if platforms.contains(.android) && !engineStatus.keystoreStatus.canProceedWithAndroidExport {
            openSigningKeyModal()
            return
        }

        let request = ExportBuildRequest(
            titleID: game.titleID,
            displayName: game.title,
            sourceDirectory: sourceDir,
            switchGeneration: game.switchGeneration,
            requiresProdKeys: game.requiresProdKeys,
            platforms: platforms,
            macEngine: effectiveMacEngine(for: game),
            androidExportOnly: androidExportOnly,
            androidExternalRomfs: androidForceExternalRomfs || game.isLargeGameOver2GiB,
            targetDeviceSerial: deviceStore.activeDevice?.serial,
            targetDeviceName: deviceStore.activeDevice?.displayName,
            exportRootDirectory: engineStatus.exportRootDirectory,
            experimentalBuild: experimentalBuild
        )

        activeGame = game
        activeRequest = request
        platformQueue = platforms
        currentPlatform = platforms.first
        reusedSeedForAndroid = platforms.contains(.macOS) && platforms.contains(.android)
        artifactsByPlatform = [:]
        milestoneStates = [:]
        for p in platforms {
            var map: [ExportMilestoneKind: MilestoneRunState] = [:]
            for ms in ExportMilestoneKind.milestones(for: p) {
                map[ms] = .pending
            }
            milestoneStates[p] = map
        }

        logs = ["[preflight] 全部检查通过，准备开始出包（\(platforms.map(\.displayName).joined(separator: " + "))）"]
        elapsedSeconds = 0
        transferSpeedMiBPerSec = nil
        phase = .running
        sessionStartDate = Date()

        onNavigateToSession?()
        startElapsedClock()

        buildTask?.cancel()
        buildTask = Task { [weak self] in
            await self?.executePipeline(request: request, installOnlyRetry: installOnlyRetry)
        }
    }

    private func executePipeline(request: ExportBuildRequest, installOnlyRetry: Bool) async {
        guard let root = engineStatus.repoRoot else {
            failSession(ExportFailureInfo(
                kind: .toolDownloadFailed,
                platform: request.platforms.first ?? .macOS,
                milestone: .checkProfileAndExtract,
                headline: "未找到 CastNX 引擎目录",
                detail: "请先运行 tools/engine.py sync 同步 droidplay-core 引擎"
            ))
            return
        }

        let toolchain: ResolvedToolchainPaths
        if let cached = lastToolchain {
            toolchain = cached
        } else {
            let report = await engineStatus.probeToolchain(
                forMac: request.platforms.contains(.macOS),
                forAndroid: request.platforms.contains(.android),
                needsNsz: activeGame?.containsCompressedContainer ?? false
            )
            toolchain = report.resolved
            lastToolchain = toolchain
        }

        let runner = ExportPipelineRunner(paths: paths, repoRoot: root)
        activeRunner = runner

        for platform in request.platforms {
            if Task.isCancelled || runner.isCancelled { return }
            currentPlatform = platform
            activeMilestoneByPlatform[platform] = .checkProfileAndExtract
            markMilestone(.checkProfileAndExtract, on: platform, state: .running(detail: nil, fraction: 0))

            do {
                let artifacts = try await runner.runPlatformBuild(
                    platform,
                    request: request,
                    toolchain: toolchain,
                    installOnlyRetry: installOnlyRetry && platform == .android,
                    onLine: { [weak self] line in
                        Task { @MainActor [weak self] in
                            self?.ingestBuildLine(line, platform: platform)
                        }
                    }
                )
                // Mark remaining milestones completed
                for ms in ExportMilestoneKind.milestones(for: platform) {
                    if case .completed = milestoneStates[platform]?[ms] { continue }
                    let detail: String? = (platform == .android && ms == .checkProfileAndExtract && reusedSeedForAndroid)
                        ? "已复用"
                        : (platform == .android && ms == .installAndPushData && request.androidExportOnly ? "只导出文件，跳过安装" : "完成")
                    markMilestone(ms, on: platform, state: .completed(detail: detail))
                }
                artifactsByPlatform[platform] = artifacts
                library.recordExportedArtifacts(titleID: request.titleID, artifacts: artifacts)
                logs.append("[\(platform.rawValue)] ✓ 出包完成")
            } catch ExportPipelineError.cancelled {
                stopElapsedClock()
                phase = .idle
                return
            } catch {
                logs.append("[\(platform.rawValue)] ✕ \(error.localizedDescription)")
                let lastMilestone = activeMilestoneByPlatform[platform] ?? .checkProfileAndExtract
                let classified = BuildLogParser.classifyFailure(
                    logs: logs,
                    platform: platform,
                    lastMilestone: lastMilestone
                )
                markMilestone(classified.milestone, on: platform, state: .failed(reason: classified.headline))
                failSession(classified)
                return
            }
        }

        stopElapsedClock()
        transferSpeedMiBPerSec = nil
        currentPlatform = nil
        phase = .completed
        logs.append("[done] 全部目标平台已完成")
        engineStatus.refresh()
    }

    private func ingestBuildLine(_ line: String, platform: PlatformTarget) {
        guard let update = BuildLogParser.parseLine(line, platform: platform) else { return }
        var currentMilestone = activeMilestoneByPlatform[platform] ?? .checkProfileAndExtract
        if let displayLine = update.displayLogLine {
            logs.append(displayLine)
            if logs.count > 2000 {
                logs.removeFirst(logs.count - 2000)
            }
        }
        if update.reusedSeed && platform == .android {
            reusedSeedForAndroid = true
        }
        if let speed = update.transferSpeedMiBPerSec {
            transferSpeedMiBPerSec = speed
        }
        if let targetMs = update.milestone, targetMs.rawValue >= currentMilestone.rawValue {
            if targetMs.rawValue > currentMilestone.rawValue {
                for ms in ExportMilestoneKind.milestones(for: platform) where ms.rawValue < targetMs.rawValue {
                    if case .completed = milestoneStates[platform]?[ms] { continue }
                    let reused = (platform == .android && ms == .checkProfileAndExtract && reusedSeedForAndroid)
                    markMilestone(ms, on: platform, state: .completed(detail: reused ? "已复用" : "完成"))
                }
            }
            currentMilestone = targetMs
            activeMilestoneByPlatform[platform] = targetMs
            if let frac = update.fraction, frac >= 1.0 {
                markMilestone(targetMs, on: platform, state: .completed(detail: update.detailText ?? "完成"))
            } else {
                markMilestone(targetMs, on: platform, state: .running(detail: update.detailText, fraction: update.fraction))
            }
        } else if let detail = update.detailText {
            markMilestone(currentMilestone, on: platform, state: .running(detail: detail, fraction: update.fraction))
        }
    }

    private func markMilestone(_ ms: ExportMilestoneKind, on platform: PlatformTarget, state: MilestoneRunState) {
        var map = milestoneStates[platform] ?? [:]
        map[ms] = state
        milestoneStates[platform] = map
    }

    private func failSession(_ info: ExportFailureInfo) {
        stopElapsedClock()
        transferSpeedMiBPerSec = nil
        phase = .failed(info)
    }

    public func cancelSession() {
        activeRunner?.cancel()
        buildTask?.cancel()
        stopElapsedClock()
        phase = .idle
        onToast?("已取消出包")
    }

    public func retryFromFailure() {
        guard let game = activeGame else { return }
        switch phase {
        case .failed(let info):
            switch info.kind {
            case .noProfile:
                beginSession(for: game, experimentalBuild: true, installOnlyRetry: false)
            case .installDeniedByUser, .phoneOutOfSpace:
                beginSession(for: game, experimentalBuild: false, installOnlyRetry: true)
            case .toolDownloadFailed, .buildOrLinkFailed:
                beginSession(for: game, experimentalBuild: false, installOnlyRetry: false)
            }
        default:
            beginSession(for: game, experimentalBuild: false, installOnlyRetry: false)
        }
    }

    // MARK: - Real Progress Metrics (Never Fabricated)

    public var overallProgressFraction: Double {
        if phase == .completed { return 1.0 }
        let totalSteps = platformQueue.reduce(0.0) { $0 + Double(ExportMilestoneKind.milestones(for: $1).count) }
        guard totalSteps > 0 else { return 0 }
        var doneSteps = 0.0
        for p in platformQueue {
            for ms in ExportMilestoneKind.milestones(for: p) {
                switch milestoneStates[p]?[ms] ?? .pending {
                case .completed:
                    doneSteps += 1.0
                case .running(_, let frac):
                    doneSteps += min(max(frac ?? 0.2, 0.05), 0.95)
                case .pending, .failed:
                    break
                }
            }
        }
        return min(max(doneSteps / totalSteps, 0), 1)
    }

    public var formattedElapsed: String {
        let mins = elapsedSeconds / 60
        let secs = elapsedSeconds % 60
        return String(format: "%02d:%02d", mins, secs)
    }

    /// Only displays an ETA once real throughput data exists (`fraction >= 0.12` and `elapsed >= 5s`).
    public var formattedETA: String {
        guard phase == .running else { return "—" }
        let frac = overallProgressFraction
        guard frac >= 0.12, elapsedSeconds >= 5 else {
            return "正在估算"
        }
        let remainingSec = Double(elapsedSeconds) * (1.0 - frac) / frac
        let remainingMin = max(1, Int(ceil(remainingSec / 60.0)))
        return "约 \(remainingMin) 分钟"
    }

    public var formattedTransferSpeed: String {
        guard let speed = transferSpeedMiBPerSec, speed > 0 else { return "—" }
        return String(format: "%.1f MiB/s", speed)
    }

    public func sanitizedDiagnosticSummary() -> String {
        let serials = deviceStore.activeDevice.map { [$0.serial] } ?? []
        let header = [
            "CastNX Diagnostic Summary",
            "Game: \(activeGame?.title ?? "N/A") (\(activeGame?.titleID ?? "N/A"))",
            "Platforms: \(platformQueue.map(\.rawValue).joined(separator: ", "))",
            "Elapsed: \(formattedElapsed)",
            "---",
        ]
        return BuildLogParser.sanitizeDiagnosticLog((header + logs).joined(separator: "\n"), knownSerials: serials)
    }

    private func startElapsedClock() {
        stopElapsedClock()
        timerTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard let self, let start = self.sessionStartDate, self.phase == .running else { continue }
                self.elapsedSeconds = max(0, Int(Date().timeIntervalSince(start)))
            }
        }
    }

    private func stopElapsedClock() {
        timerTask?.cancel()
        timerTask = nil
    }

    /// Deterministic state injection for unit tests and visual layout verification.
    public func applySimulatedSession(
        game: GameCatalogEntry,
        phase: ExportSessionPhase,
        platforms: [PlatformTarget],
        currentPlatform: PlatformTarget?,
        milestones: [PlatformTarget: [ExportMilestoneKind: MilestoneRunState]],
        artifacts: [PlatformTarget: ExportPlatformArtifacts] = [:],
        reusedSeedForAndroid: Bool = false,
        elapsedSeconds: Int = 0,
        transferSpeedMiBPerSec: Double? = nil,
        logs: [String] = []
    ) {
        self.activeGame = game
        self.phase = phase
        self.platformQueue = platforms
        self.currentPlatform = currentPlatform
        self.milestoneStates = milestones
        self.artifactsByPlatform = artifacts
        self.reusedSeedForAndroid = reusedSeedForAndroid
        self.elapsedSeconds = elapsedSeconds
        self.transferSpeedMiBPerSec = transferSpeedMiBPerSec
        self.logs = logs
    }
}
