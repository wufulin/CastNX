import CastNXCore
import Combine
import Foundation

public enum CastNXScreen: Equatable, Sendable {
    case home
    case export
    case session
}

/// Root `@MainActor` coordinator binding library, engine readiness, ADB device discovery,
/// export preflight, mandatory signing key backup gate, and live build sessions.
@MainActor
public final class AppStore: ObservableObject {
    public let paths: CastNXPaths
    public let library: LibraryStore
    public let engineStatus: EngineStatusStore
    public let deviceStore: AndroidDeviceStore
    public let appleDeviceStore: AppleDeviceStore
    public let artworkStore: ArtworkStore
    public let exportSession: ExportSessionStore
    public let saveCenter: SaveCenterStore
    public let storageStore: StorageStore

    @Published public var activeScreen: CastNXScreen = .home
    @Published public var selectedGameID: String?
    @Published public var selectedPlatform: PlatformTarget = .android
    @Published public var toastMessage: String?
    @Published public var saveCenterSheetGameID: String?
    @Published public var freeSpaceSheetGameID: String?
    @Published public var freeSpaceStartsInOverview: Bool = false

    private var toastTask: Task<Void, Never>?

    public init(
        paths: CastNXPaths = .resolved(),
        repoRoot: URL? = nil,
        fileManager: FileManager = .default,
        commandRunner: any CommandRunning = SystemCommandRunner(),
        artworkTransport: any ArtworkTransport = URLSessionArtworkTransport()
    ) {
        self.paths = paths
        self.library = LibraryStore(paths: paths, fileManager: fileManager)
        self.engineStatus = EngineStatusStore(
            paths: paths,
            repoRoot: repoRoot,
            fileManager: fileManager,
            runner: commandRunner
        )
        self.deviceStore = AndroidDeviceStore(paths: paths, runner: commandRunner)
        self.appleDeviceStore = AppleDeviceStore(paths: paths, runner: commandRunner)
        self.artworkStore = ArtworkStore(paths: paths, transport: artworkTransport)
        self.exportSession = ExportSessionStore(
            paths: paths,
            library: library,
            engineStatus: engineStatus,
            deviceStore: deviceStore,
            appleDeviceStore: appleDeviceStore
        )
        self.saveCenter = SaveCenterStore(
            paths: paths,
            deviceStore: deviceStore,
            runner: commandRunner
        )
        self.storageStore = StorageStore(
            paths: paths,
            library: library,
            engineStatus: engineStatus
        )

        self.exportSession.bindCallbacks(
            onNavigateToSession: { [weak self] in
                self?.activeScreen = .session
            },
            onToast: { [weak self] message in
                self?.showToast(message)
            }
        )
    }

    public func bootstrap(startDevicePolling: Bool = true, fetchArtwork: Bool = true) {
        try? paths.ensureBaseDirectories()
        engineStatus.refresh()
        library.load(engineRoot: engineStatus.engineDirectory)
        let tids = library.entries.map(\.titleID)
        if fetchArtwork {
            artworkStore.ensureArtwork(for: tids)
        } else {
            artworkStore.preloadCached(for: tids)
        }
        if selectedGameID == nil {
            selectedGameID = library.entries.first?.titleID
        }
        if startDevicePolling {
            deviceStore.startPolling(intervalSeconds: 3.0)
            appleDeviceStore.startPolling(intervalSeconds: 6.0)
        }
    }

    public var selectedGame: GameCatalogEntry? {
        if let id = selectedGameID, let match = library.entries.first(where: { $0.titleID == id }) {
            return match
        }
        return library.filteredEntries.first ?? library.entries.first
    }

    public func openHome() {
        activeScreen = .home
    }

    public func openExport(for game: GameCatalogEntry? = nil) {
        guard let target = game ?? selectedGame else { return }
        selectedGameID = target.titleID
        exportSession.prepareForExport(game: target)
        activeScreen = .export
    }

    public func openSaveCenter(for game: GameCatalogEntry? = nil) {
        guard let target = game ?? selectedGame else {
            showToast("请先在游戏库中选中一款游戏")
            return
        }
        selectedGameID = target.titleID
        saveCenter.open(for: target)
        saveCenterSheetGameID = target.titleID
    }

    public func closeSaveCenter() {
        saveCenterSheetGameID = nil
    }

    public func openFreeSpace(for game: GameCatalogEntry? = nil, overview: Bool = false) {
        let target = game ?? selectedGame
        freeSpaceStartsInOverview = overview || target == nil
        if let target {
            selectedGameID = target.titleID
            storageStore.loadGameSurvey(for: target.titleID)
            freeSpaceSheetGameID = target.titleID
        } else {
            storageStore.loadOverview()
            freeSpaceSheetGameID = "__overview__"
        }
    }

    public func closeFreeSpace() {
        freeSpaceSheetGameID = nil
        storageStore.clearBanner()
    }

    public func selectAdjacentGame(delta: Int) {
        let list = library.filteredEntries
        guard !list.isEmpty else { return }
        let currentIndex = list.firstIndex(where: { $0.titleID == selectedGame?.titleID }) ?? 0
        let nextIndex = min(max(currentIndex + delta, 0), list.count - 1)
        selectedGameID = list[nextIndex].titleID
    }

    @discardableResult
    public func handleDroppedURLs(_ urls: [URL]) -> DropImportOutcome {
        var importedKeysURL: URL?
        var warningMessages: [String] = []

        for url in urls where url.lastPathComponent.lowercased() == "prod.keys" {
            do {
                let res = try engineStatus.importProdKeys(from: url)
                importedKeysURL = url
                showToast("prod.keys 导入成功：\(res.summary)")
            } catch {
                let msg = error.localizedDescription
                warningMessages.append(msg)
                showToast(msg)
            }
        }

        let groups = library.importDroppedURLs(urls, engineRoot: engineStatus.engineDirectory)
        if !groups.isEmpty {
            artworkStore.ensureArtwork(for: groups.map(\.baseTitleID))
        }
        if let first = groups.first {
            selectedGameID = first.baseTitleID
            if groups.count == 1 {
                if first.requiresProdKeys && !engineStatus.hasProdKeys {
                    showToast("已入库「\(first.displayName)」（出包前将提示补导入 prod.keys）")
                } else {
                    showToast("已按 TitleID 归组入库「\(first.displayName)」")
                }
            } else {
                showToast("已按 TitleID 归组入库 \(groups.count) 款游戏")
            }
        } else if importedKeysURL == nil && warningMessages.isEmpty {
            showToast("未识别到受支持的 Switch 游戏文件或 prod.keys")
        }

        return DropImportOutcome(
            importedGames: groups,
            importedProdKeysURL: importedKeysURL,
            warnings: warningMessages
        )
    }

    public func showToast(_ message: String) {
        toastMessage = message
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_800_000_000)
            guard !Task.isCancelled else { return }
            self?.toastMessage = nil
        }
    }
}
