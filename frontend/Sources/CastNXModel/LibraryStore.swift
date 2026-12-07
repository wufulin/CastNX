import CastNXCore
import Combine
import Foundation

public enum LibraryFilterGroup: String, CaseIterable, Identifiable, Sendable {
    case all
    case macPlayable
    case androidBuilt

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .all: return "全部"
        case .macPlayable: return "Mac 可玩"
        case .androidBuilt: return "已出 Android 包"
        }
    }
}

public struct DropImportOutcome: Equatable, Sendable {
    public let importedGames: [GroupedGameInput]
    public let importedProdKeysURL: URL?
    public let warnings: [String]

    public init(importedGames: [GroupedGameInput], importedProdKeysURL: URL? = nil, warnings: [String] = []) {
        self.importedGames = importedGames
        self.importedProdKeysURL = importedProdKeysURL
        self.warnings = warnings
    }
}

public struct GameCatalogEntry: Codable, Equatable, Identifiable, Sendable {
    public var id: String { titleID }
    public let titleID: String
    public var title: String
    public var englishTitle: String?
    public var switchGeneration: SwitchGeneration
    public var baseVersion: String?
    public var updateVersion: String?
    public var sourcePaths: [String]
    public var requiresProdKeys: Bool
    public var hasBase: Bool
    public var hasUpdate: Bool
    public var dlcCount: Int
    public var totalSizeBytes: UInt64
    public var containsCompressedContainer: Bool
    public var warnings: [GameImportWarning]
    public var exportedPlatforms: [PlatformTarget]
    public var macAppPath: String?
    public var androidApkPath: String?
    public var androidRomfsPath: String?
    public var iosFrameworkPath: String?
    public var androidCompat: AndroidCompatBadge
    public var addedAt: Date

    public init(
        titleID: String,
        title: String,
        englishTitle: String? = nil,
        switchGeneration: SwitchGeneration? = nil,
        baseVersion: String? = nil,
        updateVersion: String? = nil,
        sourcePaths: [String],
        requiresProdKeys: Bool,
        hasBase: Bool = true,
        hasUpdate: Bool,
        dlcCount: Int,
        totalSizeBytes: UInt64 = 0,
        containsCompressedContainer: Bool = false,
        warnings: [GameImportWarning] = [],
        exportedPlatforms: [PlatformTarget] = [],
        macAppPath: String? = nil,
        androidApkPath: String? = nil,
        androidRomfsPath: String? = nil,
        iosFrameworkPath: String? = nil,
        androidCompat: AndroidCompatBadge = .unverified,
        addedAt: Date = Date()
    ) {
        self.titleID = titleID
        self.title = title
        self.englishTitle = englishTitle
        self.switchGeneration = switchGeneration ?? (titleID.hasPrefix("0400") ? .switch2 : .switch1)
        self.baseVersion = baseVersion
        self.updateVersion = updateVersion
        self.sourcePaths = sourcePaths
        self.requiresProdKeys = requiresProdKeys
        self.hasBase = hasBase
        self.hasUpdate = hasUpdate
        self.dlcCount = dlcCount
        self.totalSizeBytes = totalSizeBytes
        self.containsCompressedContainer = containsCompressedContainer
        self.warnings = warnings
        self.exportedPlatforms = exportedPlatforms
        self.macAppPath = macAppPath
        self.androidApkPath = androidApkPath
        self.androidRomfsPath = androidRomfsPath
        self.iosFrameworkPath = iosFrameworkPath
        self.androidCompat = androidCompat
        self.addedAt = addedAt
    }

    public var hasMacBuild: Bool {
        exportedPlatforms.contains(.macOS)
    }

    public var hasAndroidBuild: Bool {
        exportedPlatforms.contains(.android)
    }

    public var hasIOSBuild: Bool {
        exportedPlatforms.contains(.iOS)
    }

    public var isLargeGameOver2GiB: Bool {
        totalSizeBytes >= GameInputClassifier.externalRomfsThresholdBytes
    }

    public var displayVersion: String {
        updateVersion ?? baseVersion ?? "v0"
    }

    public var contentSummary: String {
        var parts: [String] = []
        if hasBase { parts.append("本体") }
        if hasUpdate { parts.append("更新") }
        if dlcCount > 0 { parts.append("\(dlcCount) 项 DLC") }
        return parts.isEmpty ? "已导入" : parts.joined(separator: " + ")
    }

    public var sourceDirectory: URL? {
        GameInputClassifier.resolvedSourceDirectory(from: sourcePaths)
    }

    // Backward-compatible decoder for P0 catalog.json entries
    enum CodingKeys: String, CodingKey {
        case titleID, title, englishTitle, switchGeneration, baseVersion, updateVersion
        case sourcePaths, requiresProdKeys, hasBase, hasUpdate, dlcCount
        case totalSizeBytes, containsCompressedContainer, warnings
        case exportedPlatforms, macAppPath, androidApkPath, androidRomfsPath, androidCompat, addedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let tid = try c.decode(String.self, forKey: .titleID)
        titleID = tid
        title = try c.decode(String.self, forKey: .title)
        englishTitle = try c.decodeIfPresent(String.self, forKey: .englishTitle)
        switchGeneration = try c.decodeIfPresent(SwitchGeneration.self, forKey: .switchGeneration)
            ?? (tid.hasPrefix("0400") ? .switch2 : .switch1)
        baseVersion = try c.decodeIfPresent(String.self, forKey: .baseVersion)
        updateVersion = try c.decodeIfPresent(String.self, forKey: .updateVersion)
        sourcePaths = try c.decode([String].self, forKey: .sourcePaths)
        requiresProdKeys = try c.decode(Bool.self, forKey: .requiresProdKeys)
        hasBase = try c.decodeIfPresent(Bool.self, forKey: .hasBase) ?? true
        hasUpdate = try c.decode(Bool.self, forKey: .hasUpdate)
        dlcCount = try c.decode(Int.self, forKey: .dlcCount)
        totalSizeBytes = try c.decodeIfPresent(UInt64.self, forKey: .totalSizeBytes) ?? 0
        containsCompressedContainer = try c.decodeIfPresent(Bool.self, forKey: .containsCompressedContainer) ?? false
        warnings = try c.decodeIfPresent([GameImportWarning].self, forKey: .warnings) ?? []
        exportedPlatforms = try c.decodeIfPresent([PlatformTarget].self, forKey: .exportedPlatforms) ?? []
        macAppPath = try c.decodeIfPresent(String.self, forKey: .macAppPath)
        androidApkPath = try c.decodeIfPresent(String.self, forKey: .androidApkPath)
        androidRomfsPath = try c.decodeIfPresent(String.self, forKey: .androidRomfsPath)
        androidCompat = try c.decodeIfPresent(AndroidCompatBadge.self, forKey: .androidCompat) ?? .unverified
        addedAt = try c.decodeIfPresent(Date.self, forKey: .addedAt) ?? Date()
    }
}

/// Manages CastNX's persistent game library (`library/catalog.json`), TitleID grouping,
/// full-pinyin search, and built-artifact discovery.
@MainActor
public final class LibraryStore: ObservableObject {
    @Published public private(set) var entries: [GameCatalogEntry] = []
    @Published public var searchQuery: String = ""
    @Published public var filterGroup: LibraryFilterGroup = .all
    @Published public private(set) var lastError: String?

    public let paths: CastNXPaths
    private let fileManager: FileManager

    public init(paths: CastNXPaths, fileManager: FileManager = .default) {
        self.paths = paths
        self.fileManager = fileManager
    }

    public func count(for group: LibraryFilterGroup) -> Int {
        switch group {
        case .all: return entries.count
        case .macPlayable: return entries.filter(\.hasMacBuild).count
        case .androidBuilt: return entries.filter(\.hasAndroidBuild).count
        }
    }

    public var filteredEntries: [GameCatalogEntry] {
        entries.filter { entry in
            switch filterGroup {
            case .all: break
            case .macPlayable:
                if !entry.hasMacBuild { return false }
            case .androidBuilt:
                if !entry.hasAndroidBuild { return false }
            }
            return PinyinSearch.matches(
                query: searchQuery,
                title: entry.title,
                englishTitle: entry.englishTitle,
                titleID: entry.titleID
            )
        }
    }

    public func load(engineRoot: URL? = nil) {
        guard fileManager.fileExists(atPath: paths.catalogFile.path) else {
            entries = []
            return
        }
        do {
            let data = try Data(contentsOf: paths.catalogFile)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            entries = try decoder.decode([GameCatalogEntry].self, from: data)
            lastError = nil
            refreshCompatibilityAndArtifacts(engineRoot: engineRoot)
        } catch {
            lastError = "无法读取游戏库索引：\(error.localizedDescription)"
        }
    }

    public func save() throws {
        try fileManager.createDirectory(at: paths.libraryDirectory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(entries)
        try data.write(to: paths.catalogFile, options: [.atomic])
    }

    @discardableResult
    public func importDroppedURLs(_ urls: [URL], engineRoot: URL? = nil) -> [GroupedGameInput] {
        let gameURLs = urls.filter { $0.lastPathComponent.lowercased() != "prod.keys" }
        let groups = GameInputClassifier.groupDroppedURLs(gameURLs, fileManager: fileManager)

        for group in groups {
            let pathsList = group.items.map { $0.url.path }
            let compat = EngineCatalog.androidCompatStatus(for: group.baseTitleID, engineRoot: engineRoot)

            if let index = entries.firstIndex(where: { $0.titleID == group.baseTitleID }) {
                var merged = Set(entries[index].sourcePaths)
                merged.formUnion(pathsList)
                entries[index].sourcePaths = merged.sorted()
                entries[index].hasBase = entries[index].hasBase || group.hasBase
                entries[index].hasUpdate = entries[index].hasUpdate || group.hasUpdate
                entries[index].dlcCount = max(entries[index].dlcCount, group.dlcCount)
                entries[index].totalSizeBytes = max(entries[index].totalSizeBytes, group.totalSizeBytes)
                entries[index].containsCompressedContainer = entries[index].containsCompressedContainer || group.containsCompressedNSZOrXCZ
                entries[index].requiresProdKeys = entries[index].requiresProdKeys && group.requiresProdKeys
                if let updVer = group.latestUpdateVersion {
                    entries[index].updateVersion = updVer
                }
                if let baseVer = group.baseVersion, entries[index].baseVersion == nil {
                    entries[index].baseVersion = baseVer
                }
                // Recompute base-missing warnings after merging
                if entries[index].hasBase {
                    entries[index].warnings.removeAll {
                        $0.kind == .updateOnlyWithoutBase || $0.kind == .dlcOnlyWithoutBase
                    }
                } else {
                    entries[index].warnings = group.warnings
                }
                entries[index].androidCompat = compat
            } else {
                entries.append(
                    GameCatalogEntry(
                        titleID: group.baseTitleID,
                        title: group.displayName,
                        switchGeneration: group.generation,
                        baseVersion: group.baseVersion,
                        updateVersion: group.latestUpdateVersion,
                        sourcePaths: pathsList.sorted(),
                        requiresProdKeys: group.requiresProdKeys,
                        hasBase: group.hasBase,
                        hasUpdate: group.hasUpdate,
                        dlcCount: group.dlcCount,
                        totalSizeBytes: group.totalSizeBytes,
                        containsCompressedContainer: group.containsCompressedNSZOrXCZ,
                        warnings: group.warnings,
                        androidCompat: compat
                    )
                )
            }
        }
        entries.sort { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        do {
            try save()
            lastError = nil
        } catch {
            lastError = "保存游戏库失败：\(error.localizedDescription)"
        }
        return groups
    }

    public func recordExportedArtifacts(titleID: String, artifacts: ExportPlatformArtifacts) {
        guard let idx = entries.firstIndex(where: { $0.titleID == titleID }) else { return }
        if !entries[idx].exportedPlatforms.contains(artifacts.platform) {
            entries[idx].exportedPlatforms.append(artifacts.platform)
        }
        switch artifacts.platform {
        case .macOS:
            if let url = artifacts.macAppURL {
                entries[idx].macAppPath = url.path
            }
        case .android:
            if let apk = artifacts.androidAPKURL {
                entries[idx].androidApkPath = apk.path
            }
            if let romfs = artifacts.androidRomfsURL {
                entries[idx].androidRomfsPath = romfs.path
            }
        case .iOS:
            if let fw = artifacts.iosFrameworkURL {
                entries[idx].iosFrameworkPath = fw.path
            }
        case .windowsX64:
            break
        }
        try? save()
    }

    public func refreshCompatibilityAndArtifacts(engineRoot: URL?) {
        var changed = false
        for idx in entries.indices {
            let tid = entries[idx].titleID
            let compat = EngineCatalog.androidCompatStatus(for: tid, engineRoot: engineRoot)
            if entries[idx].androidCompat != compat {
                entries[idx].androidCompat = compat
                changed = true
            }
            if let macPath = entries[idx].macAppPath, !fileManager.fileExists(atPath: macPath) {
                entries[idx].macAppPath = nil
                entries[idx].exportedPlatforms.removeAll { $0 == .macOS }
                changed = true
            }
            if let androidDir = try? paths.androidExportDirectory(for: tid),
               let contents = try? fileManager.contentsOfDirectory(at: androidDir, includingPropertiesForKeys: nil),
               let apk = contents.first(where: { $0.pathExtension.lowercased() == "apk" }) {
                let romfsPath = contents.first(where: { $0.pathExtension.lowercased() == "romfs" })?.path
                if entries[idx].androidApkPath != apk.path
                    || entries[idx].androidRomfsPath != romfsPath
                    || !entries[idx].exportedPlatforms.contains(.android) {
                    entries[idx].androidApkPath = apk.path
                    entries[idx].androidRomfsPath = romfsPath
                    if !entries[idx].exportedPlatforms.contains(.android) {
                        entries[idx].exportedPlatforms.append(.android)
                    }
                    changed = true
                }
            } else if entries[idx].androidApkPath != nil || entries[idx].exportedPlatforms.contains(.android) {
                entries[idx].androidApkPath = nil
                entries[idx].androidRomfsPath = nil
                entries[idx].exportedPlatforms.removeAll { $0 == .android }
                changed = true
            }
            let iosFw = paths.iosShellFrameworksDirectory
                .appendingPathComponent("DmGame\(tid).framework", isDirectory: true)
            if fileManager.fileExists(atPath: iosFw.appendingPathComponent("game.manifest.json").path) {
                if entries[idx].iosFrameworkPath != iosFw.path || !entries[idx].exportedPlatforms.contains(.iOS) {
                    entries[idx].iosFrameworkPath = iosFw.path
                    if !entries[idx].exportedPlatforms.contains(.iOS) {
                        entries[idx].exportedPlatforms.append(.iOS)
                    }
                    changed = true
                }
            } else if entries[idx].iosFrameworkPath != nil || entries[idx].exportedPlatforms.contains(.iOS) {
                entries[idx].iosFrameworkPath = nil
                entries[idx].exportedPlatforms.removeAll { $0 == .iOS }
                changed = true
            }
        }
        if changed {
            try? save()
        }
    }

    public func remove(titleID: String) {
        entries.removeAll { $0.titleID == titleID }
        try? save()
    }
}
