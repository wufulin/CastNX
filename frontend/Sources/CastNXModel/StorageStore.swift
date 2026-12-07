import CastNXCore
import Combine
import Foundation

/// `@MainActor` store backing `FreeSpaceView` and `StorageOverview` (`P2.2`).
///
/// Tracks per-game deletable categories separately from unconditionally locked save data,
/// refreshes real on-disk byte counts after cleanup, and keeps `LibraryStore` badges in sync.
@MainActor
public final class StorageStore: ObservableObject {
    @Published public private(set) var activeGameID: String?
    @Published public private(set) var gameSurvey: GameStorageSurvey?
    @Published public private(set) var overview: StorageOverviewReport?
    @Published public var selectedParts: Set<StorageDeletablePartID> = []
    @Published public private(set) var isLoading = false
    @Published public private(set) var isFreeing = false
    @Published public private(set) var lastFreedBytes: UInt64?
    @Published public private(set) var lastError: String?

    public let paths: CastNXPaths
    private let manager: StorageManager
    private unowned let library: LibraryStore
    private unowned let engineStatus: EngineStatusStore

    public init(
        paths: CastNXPaths,
        library: LibraryStore,
        engineStatus: EngineStatusStore
    ) {
        self.paths = paths
        self.library = library
        self.engineStatus = engineStatus
        self.manager = StorageManager(paths: paths, repoRoot: engineStatus.repoRoot)
    }

    public var selectedTotalBytes: UInt64 {
        gameSurvey?.bytes(of: selectedParts) ?? 0
    }

    public func toggleSelection(_ id: StorageDeletablePartID) {
        if selectedParts.contains(id) {
            selectedParts.remove(id)
        } else {
            selectedParts.insert(id)
        }
    }

    public func clearBanner() {
        lastFreedBytes = nil
        lastError = nil
    }

    public func loadGameSurvey(for gameID: String) {
        activeGameID = gameID
        selectedParts = []
        lastError = nil
        guard let entry = library.entries.first(where: { $0.titleID == gameID }) else {
            gameSurvey = nil
            return
        }
        isLoading = true
        let desc = makeDescriptor(for: entry)
        gameSurvey = manager.surveyGame(desc)
        isLoading = false
    }

    public func loadOverview() {
        isLoading = true
        lastError = nil
        let descriptors = library.entries.map(makeDescriptor(for:))
        overview = manager.surveyOverview(games: descriptors)
        isLoading = false
    }

    /// Permanently deletes the currently selected deletable categories (NEVER saves/keys)
    /// and immediately refreshes both the survey and `LibraryStore` build badges.
    public func freeSelectedParts(isExportBusy: Bool) -> StorageFreeResult? {
        guard let gameID = activeGameID,
              let entry = library.entries.first(where: { $0.titleID == gameID }),
              !selectedParts.isEmpty else {
            return nil
        }
        isFreeing = true
        lastError = nil
        defer { isFreeing = false }

        do {
            let desc = makeDescriptor(for: entry)
            let result = try manager.freeSpace(
                descriptor: desc,
                selectedPartIDs: selectedParts,
                isBusy: isExportBusy
            )
            selectedParts = []
            lastFreedBytes = result.freedBytes
            gameSurvey = result.updatedSurvey
            library.refreshCompatibilityAndArtifacts(engineRoot: engineStatus.engineDirectory)
            if overview != nil {
                loadOverview()
            }
            return result
        } catch {
            lastError = error.localizedDescription
            return nil
        }
    }

    private func makeDescriptor(for entry: GameCatalogEntry) -> StorageGameDescriptor {
        StorageGameDescriptor(
            titleID: entry.titleID,
            title: entry.title,
            macAppPath: entry.macAppPath,
            androidExportDir: try? paths.androidExportDirectory(for: entry.titleID),
            sourcePaths: entry.sourcePaths
        )
    }
}
