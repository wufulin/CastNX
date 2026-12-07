import Foundation

/// Record of one Switch game embedded into CastNX's iOS 26+ Shared Shell library.
public struct IOSShellGameRecord: Codable, Equatable, Identifiable, Sendable {
    public var id: String { titleID }
    public let titleID: String
    public var displayName: String
    public var frameworkPath: String
    public var romfsImagePath: String?
    public var aocPath: String?
    public var chain: String?
    public var updatedAt: Date

    public init(
        titleID: String,
        displayName: String,
        frameworkPath: String,
        romfsImagePath: String? = nil,
        aocPath: String? = nil,
        chain: String? = nil,
        updatedAt: Date = Date()
    ) {
        self.titleID = titleID
        self.displayName = displayName
        self.frameworkPath = frameworkPath
        self.romfsImagePath = romfsImagePath
        self.aocPath = aocPath
        self.chain = chain
        self.updatedAt = updatedAt
    }
}

public struct IOSShellState: Codable, Equatable, Sendable {
    public var schema: Int
    public var bundleID: String
    public var lastTeamID: String?
    public var lastDeviceID: String?
    public var games: [IOSShellGameRecord]

    public init(
        schema: Int = 1,
        bundleID: String = BrandConfig.iosShellBundleID,
        lastTeamID: String? = nil,
        lastDeviceID: String? = nil,
        games: [IOSShellGameRecord] = []
    ) {
        self.schema = schema
        self.bundleID = bundleID
        self.lastTeamID = lastTeamID
        self.lastDeviceID = lastDeviceID
        self.games = games
    }
}

/// Persists CastNX's iOS 26+ Shared Shell game registry under `~/Library/Application Support/CastNX/ios-shell/shell.json`.
public struct IOSShellLibrary: Sendable {
    public let paths: CastNXPaths

    public init(paths: CastNXPaths = .resolved()) {
        self.paths = paths
    }

    public func load(fileManager: FileManager = .default) -> IOSShellState {
        let url = paths.iosShellStateFile
        guard fileManager.fileExists(atPath: url.path),
              let data = try? Data(contentsOf: url) else {
            return IOSShellState()
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard var state = try? decoder.decode(IOSShellState.self, from: data) else {
            return IOSShellState()
        }
        // Keep only records whose .framework still exists on disk.
        state.games.removeAll { !fileManager.fileExists(atPath: $0.frameworkPath) }
        return state
    }

    public func save(_ state: IOSShellState, fileManager: FileManager = .default) throws {
        try fileManager.createDirectory(at: paths.iosShellDirectory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(state)
        try data.write(to: paths.iosShellStateFile, options: [.atomic])
    }

    @discardableResult
    public func upsertGame(
        _ record: IOSShellGameRecord,
        bundleID: String? = nil,
        teamID: String? = nil,
        deviceID: String? = nil,
        fileManager: FileManager = .default
    ) throws -> IOSShellState {
        var state = load(fileManager: fileManager)
        if let bundleID, !bundleID.isEmpty { state.bundleID = bundleID }
        if let teamID, !teamID.isEmpty { state.lastTeamID = teamID }
        if let deviceID, !deviceID.isEmpty { state.lastDeviceID = deviceID }
        if let idx = state.games.firstIndex(where: { $0.titleID == record.titleID }) {
            state.games[idx] = record
        } else {
            state.games.append(record)
        }
        state.games.sort { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
        try save(state, fileManager: fileManager)
        return state
    }

    public func allEmbeddedFrameworkURLs(fileManager: FileManager = .default) -> [URL] {
        var urls: [URL] = []
        var seenNames = Set<String>()
        for game in load(fileManager: fileManager).games {
            let url = URL(fileURLWithPath: game.frameworkPath, isDirectory: true).resolvingSymlinksInPath().standardizedFileURL
            if fileManager.fileExists(atPath: url.appendingPathComponent("game.manifest.json").path),
               seenNames.insert(url.lastPathComponent).inserted {
                urls.append(url)
            }
        }
        // Also scan ios-shell/frameworks/ in case a framework was built outside state tracking.
        let fwDir = paths.iosShellFrameworksDirectory.resolvingSymlinksInPath().standardizedFileURL
        if let contents = try? fileManager.contentsOfDirectory(at: fwDir, includingPropertiesForKeys: nil) {
            for rawURL in contents where rawURL.pathExtension == "framework" && rawURL.lastPathComponent.hasPrefix("DmGame") {
                let url = rawURL.resolvingSymlinksInPath().standardizedFileURL
                if fileManager.fileExists(atPath: url.appendingPathComponent("game.manifest.json").path),
                   seenNames.insert(url.lastPathComponent).inserted {
                    urls.append(url)
                }
            }
        }
        return urls.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }
}
