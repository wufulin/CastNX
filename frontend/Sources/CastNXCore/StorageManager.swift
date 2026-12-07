import Foundation

/// Strictly typed deletable storage categories for a single game (`P2.2` FreeSpaceView).
/// Notice: Save data, signing keys, and user source ROMs are intentionally ABSENT from this enum
/// so they can never be selected or deleted by space cleanup at compile time OR runtime.
public enum StorageDeletablePartID: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case buildWork
    case buildSeed
    case macApp
    case androidExport
    case coverCache

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .buildWork: return "构建中间产物与着色器缓存"
        case .buildSeed: return "共享解包种子 (build-seeds)"
        case .macApp: return "Mac 运行程序 (.app)"
        case .androidExport: return "Android 导出文件 (APK / .romfs)"
        case .coverCache: return "封面与背景图缓存"
        }
    }

    public var rebuildNote: String {
        switch self {
        case .buildWork:
            return "下次重新出包时会重新改写代码与编译着色器，不影响已出包的程序和存档"
        case .buildSeed:
            return "若仍保留原始游戏文件，下次出包会重新解包；若已删除原文件，则需重新拖入"
        case .macApp:
            return "删除这台 Mac 上已生成的 .app，游戏存档不受影响，可随时重新出包"
        case .androidExport:
            return "删除电脑上保存的 APK 与 .romfs 导出副本，不影响手机上已安装的游戏与存档"
        case .coverCache:
            return "下次打开启动器时将自动重新拉取封面与背景主视觉"
        }
    }
}

public enum StorageProtectedKind: String, Codable, Equatable, Sendable {
    case saves
    case logs
    case sources
}

public struct StorageDeletablePart: Identifiable, Equatable, Sendable {
    public let id: StorageDeletablePartID
    public let title: String
    public let rebuildNote: String
    public let bytes: UInt64
    public let targetURLs: [URL]

    public init(
        id: StorageDeletablePartID,
        title: String? = nil,
        rebuildNote: String? = nil,
        bytes: UInt64,
        targetURLs: [URL]
    ) {
        self.id = id
        self.title = title ?? id.title
        self.rebuildNote = rebuildNote ?? id.rebuildNote
        self.bytes = bytes
        self.targetURLs = targetURLs
    }
}

/// Protected (locked) storage item displayed read-only with NO checkbox in FreeSpaceView.
public struct StorageProtectedItem: Identifiable, Equatable, Sendable {
    public var id: String { kind.rawValue }
    public let kind: StorageProtectedKind
    public let title: String
    public let detail: String
    public let bytes: UInt64
    public let isLocked: Bool

    public init(kind: StorageProtectedKind, title: String, detail: String, bytes: UInt64) {
        self.kind = kind
        self.title = title
        self.detail = detail
        self.bytes = bytes
        self.isLocked = true
    }
}

public struct GameStorageSurvey: Equatable, Sendable {
    public let titleID: String
    public let gameTitle: String
    public let deletableParts: [StorageDeletablePart]
    public let protectedItems: [StorageProtectedItem]
    public let measuredAt: Date

    public var totalDeletableBytes: UInt64 {
        deletableParts.reduce(0) { $0 + $1.bytes }
    }

    public func bytes(of selected: Set<StorageDeletablePartID>) -> UInt64 {
        deletableParts
            .filter { selected.contains($0.id) }
            .reduce(0) { $0 + $1.bytes }
    }

    public init(
        titleID: String,
        gameTitle: String,
        deletableParts: [StorageDeletablePart],
        protectedItems: [StorageProtectedItem],
        measuredAt: Date = Date()
    ) {
        self.titleID = titleID
        self.gameTitle = gameTitle
        self.deletableParts = deletableParts
        self.protectedItems = protectedItems
        self.measuredAt = measuredAt
    }
}

public struct StorageSharedPart: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let detail: String
    public let bytes: UInt64
    public let isLocked: Bool

    public init(id: String, title: String, detail: String, bytes: UInt64, isLocked: Bool = false) {
        self.id = id
        self.title = title
        self.detail = detail
        self.bytes = bytes
        self.isLocked = isLocked
    }
}

public struct GameStorageOverviewRow: Identifiable, Equatable, Sendable {
    public var id: String { titleID }
    public let titleID: String
    public let gameTitle: String
    public let macAppBytes: UInt64
    public let androidExportBytes: UInt64
    public let cacheAndSeedBytes: UInt64
    public let savesBytes: UInt64
    public let sourceBytes: UInt64

    public var managedCastNXBytes: UInt64 {
        macAppBytes + androidExportBytes + cacheAndSeedBytes + savesBytes
    }
}

public struct StorageOverviewReport: Equatable, Sendable {
    public let dataRootPath: String
    public let volumeAvailableBytes: UInt64?
    public let volumeTotalBytes: UInt64?
    public let castnxTotalBytes: UInt64
    public let sharedParts: [StorageSharedPart]
    public let gameRows: [GameStorageOverviewRow]
    public let measuredAt: Date
}

public struct StorageFreeResult: Equatable, Sendable {
    public let freedBytes: UInt64
    public let removedParts: [StorageDeletablePartID]
    public let updatedSurvey: GameStorageSurvey
}

public struct StorageGameDescriptor: Equatable, Sendable {
    public let titleID: String
    public let title: String
    public let macAppPath: String?
    public let androidExportDir: URL?
    public let sourcePaths: [String]

    public init(
        titleID: String,
        title: String,
        macAppPath: String?,
        androidExportDir: URL?,
        sourcePaths: [String]
    ) {
        self.titleID = titleID
        self.title = title
        self.macAppPath = macAppPath
        self.androidExportDir = androidExportDir
        self.sourcePaths = sourcePaths
    }
}

public enum StorageManagerError: Error, LocalizedError, Equatable, Sendable {
    case busyBuilding
    case protectedPathRejected(String)
    case outsideCastNXRoot(String)

    public var errorDescription: String? {
        switch self {
        case .busyBuilding:
            return "当前有出包任务正在运行，请等待完成后再清理空间"
        case .protectedPathRejected(let path):
            return "拒绝删除受保护的存档或密钥目录：\(path)"
        case .outsideCastNXRoot(let path):
            return "拒绝删除 CastNX 数据目录之外的路径：\(path)"
        }
    }
}

/// Real on-disk storage survey & safe cleanup engine for CastNX (`P2.2` FreeSpaceView).
///
/// Measures real allocated/logical disk usage (never fabricates numbers) and enforces
/// strict path confinement + unconditional protection of saves, keystores, and keys.
public struct StorageManager: Sendable {
    public let paths: CastNXPaths
    public let repoRoot: URL?
    public let logsDirectory: URL

    public init(
        paths: CastNXPaths = .resolved(),
        repoRoot: URL? = nil,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) {
        self.paths = paths
        self.repoRoot = repoRoot
        self.logsDirectory = homeDirectory
            .appendingPathComponent("Library/Logs", isDirectory: true)
            .appendingPathComponent(BrandConfig.dataDirectoryName, isDirectory: true)
    }

    public func surveyGame(
        _ descriptor: StorageGameDescriptor,
        fileManager: FileManager = .default
    ) -> GameStorageSurvey {
        let tid = (try? BrandConfig.normalizeTitleID(descriptor.titleID)) ?? descriptor.titleID.uppercased()

        // 1. Build work intermediates & shader caches
        var workTargets: [URL] = []
        let macWork = paths.root
            .appendingPathComponent("build-work", isDirectory: true)
            .appendingPathComponent(tid, isDirectory: true)
        if fileManager.fileExists(atPath: macWork.path) { workTargets.append(macWork) }
        let seedBuildDir = paths.buildSeedsDirectory
            .appendingPathComponent(tid, isDirectory: true)
            .appendingPathComponent("\(tid)_build", isDirectory: true)
        if fileManager.fileExists(atPath: seedBuildDir.path) { workTargets.append(seedBuildDir) }
        let androidHostDir = paths.root
            .appendingPathComponent("android/hosts", isDirectory: true)
            .appendingPathComponent(tid, isDirectory: true)
        if fileManager.fileExists(atPath: androidHostDir.path) { workTargets.append(androidHostDir) }
        let iosImageDir = paths.iosShellImagesDirectory.appendingPathComponent(tid, isDirectory: true)
        if fileManager.fileExists(atPath: iosImageDir.path) { workTargets.append(iosImageDir) }
        let workBytes = workTargets.reduce(UInt64(0)) { $0 + allocatedSize(of: $1, fileManager: fileManager) }

        // 2. Shared build seed (excluding <TID>_build already counted under buildWork)
        let seedDir = paths.buildSeedsDirectory.appendingPathComponent(tid, isDirectory: true)
        let seedTargets: [URL] = fileManager.fileExists(atPath: seedDir.path) ? [seedDir] : []
        let seedFullBytes = seedTargets.reduce(UInt64(0)) { $0 + allocatedSize(of: $1, fileManager: fileManager) }
        let seedWorkOverlap = fileManager.fileExists(atPath: seedBuildDir.path)
            ? allocatedSize(of: seedBuildDir, fileManager: fileManager)
            : 0
        let seedBytes = seedFullBytes >= seedWorkOverlap ? (seedFullBytes - seedWorkOverlap) : seedFullBytes

        // 3. Mac .app bundle (only deletable if inside CastNX root)
        var macTargets: [URL] = []
        if let macPath = descriptor.macAppPath {
            let url = URL(fileURLWithPath: macPath)
            if fileManager.fileExists(atPath: url.path) && isInsideCastNXRoot(url) {
                macTargets.append(url)
            }
        }
        let macBytes = macTargets.reduce(UInt64(0)) { $0 + allocatedSize(of: $1, fileManager: fileManager) }

        // 4. Android export directory (exports/android/<TID>/)
        var androidTargets: [URL] = []
        let androidDir = descriptor.androidExportDir ?? paths.androidExportsDirectory.appendingPathComponent(tid, isDirectory: true)
        if fileManager.fileExists(atPath: androidDir.path) && isInsideCastNXRoot(androidDir) {
            androidTargets.append(androidDir)
        }
        let androidBytes = androidTargets.reduce(UInt64(0)) { $0 + allocatedSize(of: $1, fileManager: fileManager) }

        // 5. Artwork cover & backdrop cache
        let coverTargets = matchingCoverFiles(for: tid, fileManager: fileManager)
        let coverBytes = coverTargets.reduce(UInt64(0)) { $0 + allocatedSize(of: $1, fileManager: fileManager) }

        let deletable: [StorageDeletablePart] = [
            StorageDeletablePart(id: .buildWork, bytes: workBytes, targetURLs: workTargets),
            StorageDeletablePart(id: .buildSeed, bytes: seedBytes, targetURLs: seedTargets),
            StorageDeletablePart(id: .macApp, bytes: macBytes, targetURLs: macTargets),
            StorageDeletablePart(id: .androidExport, bytes: androidBytes, targetURLs: androidTargets),
            StorageDeletablePart(id: .coverCache, bytes: coverBytes, targetURLs: coverTargets),
        ]

        // Protected (locked, never deletable)
        let saveDir = paths.savesDirectory.appendingPathComponent(tid, isDirectory: true)
        let saveBytes = allocatedSize(of: saveDir, fileManager: fileManager)
        let logFile = logsDirectory.appendingPathComponent("\(tid).log", isDirectory: false)
        let logBytes = allocatedSize(of: logFile, fileManager: fileManager)
        let sourceBytes = descriptor.sourcePaths.reduce(UInt64(0)) { acc, path in
            acc + allocatedSize(of: URL(fileURLWithPath: path), fileManager: fileManager)
        }

        let protected: [StorageProtectedItem] = [
            StorageProtectedItem(
                kind: .saves,
                title: "游戏存档与手机备份快照",
                detail: "强制加锁保护，绝不在此删除（迁移或备份请使用「存档中心」）",
                bytes: saveBytes
            ),
            StorageProtectedItem(
                kind: .logs,
                title: "运行诊断日志",
                detail: "用于排查出画与性能问题，不随空间清理删除",
                bytes: logBytes
            ),
            StorageProtectedItem(
                kind: .sources,
                title: "原始游戏文件（外部目录）",
                detail: "仅统计占用，CastNX 永远不会删除你的原始游戏文件",
                bytes: sourceBytes
            ),
        ]

        return GameStorageSurvey(
            titleID: tid,
            gameTitle: descriptor.title,
            deletableParts: deletable,
            protectedItems: protected
        )
    }

    public func surveyOverview(
        games: [StorageGameDescriptor],
        fileManager: FileManager = .default
    ) -> StorageOverviewReport {
        let volumeAvail = DiskSpaceProbe.availableBytes(at: paths.root)
        let volumeTotal = totalVolumeBytes(at: paths.root)

        let toolchainsBytes = allocatedSize(of: paths.toolchainsDirectory, fileManager: fileManager)
        let repoEngineURL = repoRoot?.appendingPathComponent(BrandConfig.engineDirectoryName)
        let repoEngineBytes = repoEngineURL.map { url -> UInt64 in
            isInsideCastNXRoot(url) ? 0 : allocatedSize(of: url, fileManager: fileManager)
        } ?? 0
        let enginesBytes = allocatedSize(of: paths.enginesDirectory, fileManager: fileManager) + repoEngineBytes
        let libraryMetaBytes = allocatedSize(of: paths.libraryDirectory, fileManager: fileManager)
        let allSavesBytes = allocatedSize(of: paths.savesDirectory, fileManager: fileManager)
        let configBytes = allocatedSize(of: paths.configDirectory, fileManager: fileManager)
            + allocatedSize(of: paths.keysDirectory, fileManager: fileManager)

        let shared: [StorageSharedPart] = [
            StorageSharedPart(id: "toolchains", title: "私有构建工具链", detail: "隔离 Python 环境、按需拉取工具", bytes: toolchainsBytes),
            StorageSharedPart(id: "engines", title: "ARM64 引擎与补丁树", detail: "droidplay-core 锁定引擎与特调缓存", bytes: enginesBytes),
            StorageSharedPart(id: "library", title: "游戏库索引与封面缓存", detail: "catalog.json 及本地封面与背景图", bytes: libraryMetaBytes),
            StorageSharedPart(id: "saves", title: "全部游戏存档与快照（已加锁）", detail: "受保护目录，空间清理绝不删除", bytes: allSavesBytes, isLocked: true),
            StorageSharedPart(id: "config", title: "签名密钥与配置文件（已加锁）", detail: "castnx-user.p12 与 prod.keys", bytes: configBytes, isLocked: true),
        ]

        let rows: [GameStorageOverviewRow] = games.map { desc in
            let s = surveyGame(desc, fileManager: fileManager)
            let byID = Dictionary(uniqueKeysWithValues: s.deletableParts.map { ($0.id, $0.bytes) })
            let saves = s.protectedItems.first(where: { $0.kind == .saves })?.bytes ?? 0
            let sources = s.protectedItems.first(where: { $0.kind == .sources })?.bytes ?? 0
            return GameStorageOverviewRow(
                titleID: s.titleID,
                gameTitle: s.gameTitle,
                macAppBytes: byID[.macApp] ?? 0,
                androidExportBytes: byID[.androidExport] ?? 0,
                cacheAndSeedBytes: (byID[.buildWork] ?? 0) + (byID[.buildSeed] ?? 0) + (byID[.coverCache] ?? 0),
                savesBytes: saves,
                sourceBytes: sources
            )
        }.sorted { $0.managedCastNXBytes > $1.managedCastNXBytes }

        let castnxTotal = allocatedSize(of: paths.root, fileManager: fileManager) + repoEngineBytes
        return StorageOverviewReport(
            dataRootPath: paths.root.path,
            volumeAvailableBytes: volumeAvail,
            volumeTotalBytes: volumeTotal,
            castnxTotalBytes: castnxTotal,
            sharedParts: shared,
            gameRows: rows,
            measuredAt: Date()
        )
    }

    /// Permanently deletes ONLY the explicitly selected deletable parts after enforcing
    /// busy-guard, CastNX-root confinement, and unconditional saves/keystore/keys protection.
    public func freeSpace(
        descriptor: StorageGameDescriptor,
        selectedPartIDs: Set<StorageDeletablePartID>,
        isBusy: Bool,
        fileManager: FileManager = .default
    ) throws -> StorageFreeResult {
        guard !isBusy else {
            throw StorageManagerError.busyBuilding
        }
        let before = surveyGame(descriptor, fileManager: fileManager)
        var freed: UInt64 = 0
        var removed: [StorageDeletablePartID] = []

        // Execute buildWork before buildSeed so overlap subdirs are cleanly accounted for.
        let orderedParts = before.deletableParts.filter { selectedPartIDs.contains($0.id) }
        for part in orderedParts {
            var partFreed: UInt64 = 0
            for url in part.targetURLs {
                try validateDeletableURL(url)
                if fileManager.fileExists(atPath: url.path) {
                    let bytes = allocatedSize(of: url, fileManager: fileManager)
                    try fileManager.removeItem(at: url)
                    partFreed += bytes
                }
            }
            if partFreed > 0 || !part.targetURLs.isEmpty {
                freed += partFreed
                removed.append(part.id)
            }
        }

        let after = surveyGame(descriptor, fileManager: fileManager)
        return StorageFreeResult(freedBytes: freed, removedParts: removed, updatedSurvey: after)
    }

    /// Runtime safety barrier: guarantees a URL is strictly inside CastNX root and never inside protected folders.
    public func validateDeletableURL(_ url: URL) throws {
        let std = url.standardizedFileURL.path
        let rootPath = paths.root.standardizedFileURL.path
        guard std.hasPrefix(rootPath + "/") else {
            throw StorageManagerError.outsideCastNXRoot(std)
        }
        let protectedRoots = [
            paths.savesDirectory.standardizedFileURL.path,
            paths.keystoreDirectory.standardizedFileURL.path,
            paths.keysDirectory.standardizedFileURL.path,
            paths.configDirectory.standardizedFileURL.path,
        ]
        for prot in protectedRoots {
            if std == prot || std.hasPrefix(prot + "/") {
                throw StorageManagerError.protectedPathRejected(std)
            }
        }
    }

    private func isInsideCastNXRoot(_ url: URL) -> Bool {
        let std = url.standardizedFileURL.path
        let rootPath = paths.root.standardizedFileURL.path
        return std.hasPrefix(rootPath + "/")
    }

    private func matchingCoverFiles(for titleID: String, fileManager: FileManager) -> [URL] {
        guard let items = try? fileManager.contentsOfDirectory(
            at: paths.coversDirectory,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else { return [] }
        let upper = titleID.uppercased()
        let lower = titleID.lowercased()
        return items.filter { url in
            let name = url.lastPathComponent
            return name.hasPrefix(upper) || name.hasPrefix(lower)
        }
    }

    /// Computes real on-disk footprint (prefers `totalFileAllocatedSizeKey` so sparse/APFS sizes are honest).
    public func allocatedSize(of url: URL, fileManager: FileManager = .default) -> UInt64 {
        var isDir: ObjCBool = false
        guard fileManager.fileExists(atPath: url.path, isDirectory: &isDir) else { return 0 }
        if !isDir.boolValue {
            let vals = try? url.resourceValues(forKeys: [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .fileSizeKey])
            let sz = vals?.totalFileAllocatedSize ?? vals?.fileAllocatedSize ?? vals?.fileSize ?? 0
            return UInt64(max(sz, 0))
        }
        guard let enumerator = fileManager.enumerator(
            at: url,
            includingPropertiesForKeys: [.isRegularFileKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .fileSizeKey],
            options: []
        ) else { return 0 }
        var total: UInt64 = 0
        for case let item as URL in enumerator {
            guard let vals = try? item.resourceValues(
                forKeys: [.isRegularFileKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .fileSizeKey]
            ), vals.isRegularFile == true else { continue }
            let sz = vals.totalFileAllocatedSize ?? vals.fileAllocatedSize ?? vals.fileSize ?? 0
            total += UInt64(max(sz, 0))
        }
        return total
    }

    private func totalVolumeBytes(at url: URL) -> UInt64? {
        var target = url.standardizedFileURL
        while !FileManager.default.fileExists(atPath: target.path) {
            let parent = target.deletingLastPathComponent()
            if parent.path == target.path { break }
            target = parent
        }
        if let vals = try? target.resourceValues(forKeys: [.volumeTotalCapacityKey]),
           let cap = vals.volumeTotalCapacity, cap > 0 {
            return UInt64(cap)
        }
        return nil
    }
}
