import CastNXCore
import Combine
import Foundation

public struct GameCatalogEntry: Codable, Equatable, Identifiable, Sendable {
    public var id: String { titleID }
    public let titleID: String
    public var title: String
    public var sourcePaths: [String]
    public var requiresProdKeys: Bool
    public var hasUpdate: Bool
    public var dlcCount: Int
    public var exportedPlatforms: [PlatformTarget]
    public var addedAt: Date

    public init(
        titleID: String,
        title: String,
        sourcePaths: [String],
        requiresProdKeys: Bool,
        hasUpdate: Bool,
        dlcCount: Int,
        exportedPlatforms: [PlatformTarget] = [],
        addedAt: Date = Date()
    ) {
        self.titleID = titleID
        self.title = title
        self.sourcePaths = sourcePaths
        self.requiresProdKeys = requiresProdKeys
        self.hasUpdate = hasUpdate
        self.dlcCount = dlcCount
        self.exportedPlatforms = exportedPlatforms
        self.addedAt = addedAt
    }
}

/// Manages CastNX's persistent game library (`library/catalog.json`) and TitleID-grouped imports.
@MainActor
public final class LibraryStore: ObservableObject {
    @Published public private(set) var entries: [GameCatalogEntry] = []
    @Published public var searchQuery: String = ""
    @Published public private(set) var lastError: String?

    public let paths: CastNXPaths
    private let fileManager: FileManager

    public init(paths: CastNXPaths, fileManager: FileManager = .default) {
        self.paths = paths
        self.fileManager = fileManager
    }

    public var filteredEntries: [GameCatalogEntry] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return entries }
        return entries.filter { entry in
            entry.title.localizedCaseInsensitiveContains(q)
                || entry.titleID.localizedCaseInsensitiveContains(q)
        }
    }

    public func load() {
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
    public func importDroppedURLs(_ urls: [URL]) -> [GroupedGameInput] {
        let groups = GameInputClassifier.groupDroppedURLs(urls, fileManager: fileManager)
        for group in groups {
            let pathsList = group.items.map { $0.url.path }
            if let index = entries.firstIndex(where: { $0.titleID == group.baseTitleID }) {
                var merged = Set(entries[index].sourcePaths)
                merged.formUnion(pathsList)
                entries[index].sourcePaths = merged.sorted()
                entries[index].hasUpdate = entries[index].hasUpdate || group.hasUpdate
                entries[index].dlcCount = max(entries[index].dlcCount, group.dlcCount)
                entries[index].requiresProdKeys = entries[index].requiresProdKeys && group.requiresProdKeys
            } else {
                entries.append(
                    GameCatalogEntry(
                        titleID: group.baseTitleID,
                        title: group.displayName,
                        sourcePaths: pathsList.sorted(),
                        requiresProdKeys: group.requiresProdKeys,
                        hasUpdate: group.hasUpdate,
                        dlcCount: group.dlcCount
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

    public func remove(titleID: String) {
        entries.removeAll { $0.titleID == titleID }
        try? save()
    }
}
