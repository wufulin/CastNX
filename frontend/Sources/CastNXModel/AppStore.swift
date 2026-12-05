import CastNXCore
import Combine
import Foundation

/// Root `@MainActor` coordinator binding library, engine readiness, and selected export target.
@MainActor
public final class AppStore: ObservableObject {
    public let paths: CastNXPaths
    public let library: LibraryStore
    public let engineStatus: EngineStatusStore

    @Published public var selectedGameID: String?
    @Published public var selectedPlatform: PlatformTarget = .android

    public init(paths: CastNXPaths = .resolved(), repoRoot: URL? = nil, fileManager: FileManager = .default) {
        self.paths = paths
        self.library = LibraryStore(paths: paths, fileManager: fileManager)
        self.engineStatus = EngineStatusStore(paths: paths, repoRoot: repoRoot, fileManager: fileManager)
    }

    public func bootstrap() {
        try? paths.ensureBaseDirectories()
        library.load()
        engineStatus.refresh()
        if selectedGameID == nil {
            selectedGameID = library.entries.first?.titleID
        }
    }

    public var selectedGame: GameCatalogEntry? {
        guard let id = selectedGameID else { return nil }
        return library.entries.first { $0.titleID == id }
    }
}
