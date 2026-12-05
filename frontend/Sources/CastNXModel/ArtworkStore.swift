import CastNXCore
import Combine
import Foundation

/// `@MainActor` store managing asynchronous cover + widescreen hero backdrop resolution
/// without importing AppKit or SwiftUI (keeps `CastNXModel` strictly UI-framework-free).
@MainActor
public final class ArtworkStore: ObservableObject {
    @Published public private(set) var filesByTitleID: [String: GameArtworkFiles] = [:]

    public let cache: ArtworkCache
    private var inFlight: Set<String> = []
    private var fetchTasks: [String: Task<Void, Never>] = [:]

    public init(paths: CastNXPaths = .resolved(), transport: any ArtworkTransport = URLSessionArtworkTransport()) {
        self.cache = ArtworkCache(paths: paths, transport: transport)
    }

    public func artwork(for titleID: String) -> GameArtworkFiles {
        let key = (try? BrandConfig.normalizeTitleID(titleID)) ?? titleID.uppercased()
        return filesByTitleID[key] ?? GameArtworkFiles(coverURL: nil, bannerURL: nil)
    }

    public func preloadCached(for titleIDs: [String]) {
        for raw in titleIDs {
            guard let tid = try? BrandConfig.normalizeTitleID(raw) else { continue }
            let cached = cache.cachedFiles(for: tid)
            if cached.coverURL != nil || cached.bannerURL != nil {
                filesByTitleID[tid] = cached
            }
        }
    }

    public func ensureArtwork(for titleIDs: [String]) {
        preloadCached(for: titleIDs)
        for raw in titleIDs {
            guard let tid = try? BrandConfig.normalizeTitleID(raw) else { continue }
            if filesByTitleID[tid]?.isComplete == true { continue }
            guard inFlight.insert(tid).inserted else { continue }

            let cacheCopy = cache
            fetchTasks[tid] = Task { [weak self] in
                let fetched = await cacheCopy.fetchMissingArtwork(for: tid)
                await MainActor.run { [weak self] in
                    guard let self else { return }
                    self.inFlight.remove(tid)
                    self.fetchTasks.removeValue(forKey: tid)
                    if fetched.coverURL != nil || fetched.bannerURL != nil {
                        self.filesByTitleID[tid] = fetched
                    }
                }
            }
        }
    }

    /// Awaits completion of all currently running artwork downloads (useful for deterministic walkthroughs/tests).
    public func waitForAllFetches() async {
        let current = Array(fetchTasks.values)
        for task in current {
            await task.value
        }
    }
}
