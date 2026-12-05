import Foundation

/// Switch hardware generation inferred from TitleID prefix or container format.
public enum SwitchGeneration: String, Codable, Equatable, Sendable {
    case switch1
    case switch2

    public var displayLabel: String {
        switch self {
        case .switch1: return "Switch 1"
        case .switch2: return "Switch 2"
        }
    }
}

/// Non-blocking import warnings displayed on game cards when a dropped set is incomplete or inconsistent.
public struct GameImportWarning: Codable, Equatable, Hashable, Identifiable, Sendable {
    public enum Kind: String, Codable, Equatable, Hashable, Sendable {
        case updateOnlyWithoutBase
        case dlcOnlyWithoutBase
        case prodKeysTooOld
        case dlcMismatch
    }

    public var id: String { "\(kind.rawValue):\(message)" }
    public let kind: Kind
    public let message: String

    public init(kind: Kind, message: String) {
        self.kind = kind
        self.message = message
    }
}

/// Input asset classification and TitleID grouping for Switch 1 & Switch 2 game sources.
public enum GameInputKind: String, Codable, Equatable, Sendable {
    case switch1BaseOrPackage    // .nsp, .nsz, .xci, .xcz
    case switch2Nup              // .nup (unencrypted, no prod.keys required)
    case decryptedDumpFolder     // extracted dump folder (no prod.keys required)
    case castNXBuildSeed         // CastNX build-seeds/<TID>/ (no prod.keys required)
    case unknown

    public var requiresProdKeys: Bool {
        switch self {
        case .switch1BaseOrPackage:
            return true
        case .switch2Nup, .decryptedDumpFolder, .castNXBuildSeed, .unknown:
            return false
        }
    }
}

public enum GameContentRole: String, Codable, Equatable, Sendable {
    case base
    case update
    case dlc
    case seedOrContainer
}

public struct ClassifiedInput: Codable, Equatable, Identifiable, Sendable {
    public var id: String { url.standardizedFileURL.path }
    public let url: URL
    public let kind: GameInputKind
    public let role: GameContentRole
    public let titleID: String?
    public let baseTitleID: String?
    public let versionTag: String?
    public let fileSizeBytes: UInt64

    public init(
        url: URL,
        kind: GameInputKind,
        role: GameContentRole,
        titleID: String?,
        baseTitleID: String?,
        versionTag: String? = nil,
        fileSizeBytes: UInt64 = 0
    ) {
        self.url = url.standardizedFileURL
        self.kind = kind
        self.role = role
        self.titleID = titleID
        self.baseTitleID = baseTitleID
        self.versionTag = versionTag
        self.fileSizeBytes = fileSizeBytes
    }

    public var isCompressedContainer: Bool {
        let ext = url.pathExtension.lowercased()
        return ext == "nsz" || ext == "xcz"
    }
}

public struct GroupedGameInput: Codable, Equatable, Identifiable, Sendable {
    public var id: String { baseTitleID }
    public let baseTitleID: String
    public let displayName: String
    public let items: [ClassifiedInput]
    public let warnings: [GameImportWarning]

    public var generation: SwitchGeneration {
        if baseTitleID.hasPrefix("0400") || items.contains(where: { $0.kind == .switch2Nup }) {
            return .switch2
        }
        return .switch1
    }

    public var requiresProdKeys: Bool {
        if generation == .switch2 {
            return false
        }
        return items.contains { $0.kind.requiresProdKeys }
    }

    public var hasBase: Bool {
        items.contains { $0.role == .base || $0.role == .seedOrContainer }
    }

    public var hasUpdate: Bool {
        items.contains { $0.role == .update }
    }

    public var dlcCount: Int {
        items.filter { $0.role == .dlc }.count
    }

    public var totalSizeBytes: UInt64 {
        items.reduce(0) { $0 &+ $1.fileSizeBytes }
    }

    public var containsCompressedNSZOrXCZ: Bool {
        items.contains { $0.isCompressedContainer }
    }

    public var latestUpdateVersion: String? {
        items
            .filter { $0.role == .update }
            .compactMap(\.versionTag)
            .sorted { $0.compare($1, options: .numeric) == .orderedDescending }
            .first
    }

    public var baseVersion: String? {
        items.first(where: { $0.role == .base || $0.role == .seedOrContainer })?.versionTag
    }

    public init(
        baseTitleID: String,
        displayName: String,
        items: [ClassifiedInput],
        warnings: [GameImportWarning] = []
    ) {
        self.baseTitleID = baseTitleID
        self.displayName = displayName
        self.items = items
        self.warnings = warnings
    }
}

public enum GameInputClassifier {
    private static let switch1Extensions: Set<String> = ["nsp", "nsz", "xci", "xcz"]
    public static let externalRomfsThresholdBytes: UInt64 = 2 * 1024 * 1024 * 1024 // 2 GiB

    /// Derives the base application TitleID from a Switch 1/2 content TitleID:
    /// - Base app:  `...000` (low 12 bits == 0x000)
    /// - Update:    `...800` (low 12 bits == 0x800) -> clear low 12 bits
    /// - DLC/AOC:   `...001`..`...FFF` (other than 0x000/0x800) -> subtract 0x1000 and clear low 12 bits
    public static func deriveBaseTitleID(from titleID: String) -> (base: String, role: GameContentRole)? {
        guard let normalized = try? BrandConfig.normalizeTitleID(titleID),
              let value = UInt64(normalized, radix: 16) else {
            return nil
        }
        let low12 = value & 0xFFF
        if low12 == 0x000 {
            return (normalized, .base)
        }
        if low12 == 0x800 {
            let baseVal = value & ~UInt64(0xFFF)
            return (String(format: "%016llX", baseVal), .update)
        }
        let masked = value & ~UInt64(0xFFF)
        let baseVal = masked >= 0x1000 ? masked - 0x1000 : masked
        return (String(format: "%016llX", baseVal), .dlc)
    }

    /// Extracts the first 16-hex Switch TitleID (`0100...` or `0400...`) found in a filename or path.
    public static func extractTitleID(from name: String) -> String? {
        let chars = Array(name.unicodeScalars)
        guard chars.count >= 16 else { return nil }
        for i in 0...(chars.count - 16) {
            let slice = chars[i..<(i + 16)]
            guard slice.allSatisfy(isHex) else { continue }
            if i > 0, isHex(chars[i - 1]) { continue }
            if i + 16 < chars.count, isHex(chars[i + 16]) { continue }
            let candidate = String(String.UnicodeScalarView(slice)).uppercased()
            if candidate.hasPrefix("0100") || candidate.hasPrefix("0400") {
                return candidate
            }
        }
        return nil
    }

    /// Extracts a version tag such as `[v131072]` or `v1.2.1` from a filename if present.
    public static func extractVersionTag(from name: String) -> String? {
        let patterns = [
            #"(?i)\[(v\d+(?:\.\d+)*)\]"#,
            #"(?i)\b(v\d+\.\d+(?:\.\d+)*)\b"#,
        ]
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern),
               let match = regex.firstMatch(in: name, range: NSRange(name.startIndex..., in: name)),
               match.numberOfRanges >= 2,
               let range = Range(match.range(at: 1), in: name) {
                return String(name[range])
            }
        }
        return nil
    }

    public static func classify(url: URL, fileManager: FileManager = .default) -> ClassifiedInput {
        let standardized = url.standardizedFileURL
        var isDir: ObjCBool = false
        let exists = fileManager.fileExists(atPath: standardized.path, isDirectory: &isDir)

        if exists && isDir.boolValue {
            let seedManifest = standardized.appendingPathComponent("seed.json", isDirectory: false)
            if fileManager.fileExists(atPath: seedManifest.path),
               let data = try? Data(contentsOf: seedManifest),
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let tid = obj["title_id"] as? String,
               let normalized = try? BrandConfig.normalizeTitleID(tid) {
                let ver = obj["display_version"] as? String
                return ClassifiedInput(
                    url: standardized,
                    kind: .castNXBuildSeed,
                    role: .seedOrContainer,
                    titleID: normalized,
                    baseTitleID: normalized,
                    versionTag: ver,
                    fileSizeBytes: directorySize(at: standardized, fileManager: fileManager)
                )
            }
            let exefsMain = standardized.appendingPathComponent("exefs/main.npdm", isDirectory: false)
            let baseExefs = standardized.appendingPathComponent("base/exefs/main.npdm", isDirectory: false)
            if fileManager.fileExists(atPath: exefsMain.path) || fileManager.fileExists(atPath: baseExefs.path) {
                let tid = extractTitleID(from: standardized.lastPathComponent)
                let derived = tid.flatMap(deriveBaseTitleID(from:))
                return ClassifiedInput(
                    url: standardized,
                    kind: .decryptedDumpFolder,
                    role: .seedOrContainer,
                    titleID: tid,
                    baseTitleID: derived?.base ?? tid,
                    versionTag: extractVersionTag(from: standardized.lastPathComponent),
                    fileSizeBytes: directorySize(at: standardized, fileManager: fileManager)
                )
            }
            return ClassifiedInput(url: standardized, kind: .unknown, role: .base, titleID: nil, baseTitleID: nil)
        }

        let ext = standardized.pathExtension.lowercased()
        let tid = extractTitleID(from: standardized.lastPathComponent)
            ?? extractTitleID(from: standardized.deletingLastPathComponent().lastPathComponent)
        let ver = extractVersionTag(from: standardized.lastPathComponent)
        let size = fileSize(at: standardized, fileManager: fileManager)

        if ext == "nup" {
            let derived = tid.flatMap(deriveBaseTitleID(from:))
            return ClassifiedInput(
                url: standardized,
                kind: .switch2Nup,
                role: .seedOrContainer,
                titleID: tid,
                baseTitleID: derived?.base ?? tid,
                versionTag: ver,
                fileSizeBytes: size
            )
        }

        if switch1Extensions.contains(ext) {
            let derived = tid.flatMap(deriveBaseTitleID(from:))
            return ClassifiedInput(
                url: standardized,
                kind: .switch1BaseOrPackage,
                role: derived?.role ?? .base,
                titleID: tid,
                baseTitleID: derived?.base ?? tid,
                versionTag: ver,
                fileSizeBytes: size
            )
        }

        return ClassifiedInput(url: standardized, kind: .unknown, role: .base, titleID: tid, baseTitleID: nil, fileSizeBytes: size)
    }

    /// Recursively expands dropped folders (up to depth 3, unless they are seeds/dumps) and groups by base TitleID.
    public static func groupDroppedURLs(_ urls: [URL], fileManager: FileManager = .default) -> [GroupedGameInput] {
        var classified: [ClassifiedInput] = []
        var visitedPaths = Set<String>()

        func collect(_ url: URL, depth: Int) {
            let std = url.standardizedFileURL
            guard visitedPaths.insert(std.path).inserted else { return }

            let item = classify(url: std, fileManager: fileManager)
            if item.kind == .castNXBuildSeed || item.kind == .decryptedDumpFolder {
                classified.append(item)
                return
            }
            var isDir: ObjCBool = false
            if fileManager.fileExists(atPath: std.path, isDirectory: &isDir), isDir.boolValue {
                guard depth < 3 else { return }
                if let children = try? fileManager.contentsOfDirectory(
                    at: std,
                    includingPropertiesForKeys: nil,
                    options: [.skipsHiddenFiles]
                ) {
                    for child in children.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                        if child.lastPathComponent.hasSuffix("_build") { continue }
                        collect(child, depth: depth + 1)
                    }
                }
            } else if item.kind != .unknown {
                classified.append(item)
            }
        }

        for url in urls {
            collect(url, depth: 0)
        }

        var buckets: [String: [ClassifiedInput]] = [:]
        for item in classified {
            guard let base = item.baseTitleID else { continue }
            buckets[base, default: []].append(item)
        }

        return buckets.keys.sorted().map { baseTID in
            let items = buckets[baseTID] ?? []
            let inferredName = inferDisplayName(for: baseTID, items: items)
            var warnings: [GameImportWarning] = []
            let hasBase = items.contains { $0.role == .base || $0.role == .seedOrContainer }
            let hasUpdate = items.contains { $0.role == .update }
            let hasDLC = items.contains { $0.role == .dlc }
            if !hasBase && hasUpdate {
                warnings.append(GameImportWarning(
                    kind: .updateOnlyWithoutBase,
                    message: "只检测到更新包，缺少游戏本体（请一并拖入本体文件）"
                ))
            } else if !hasBase && hasDLC {
                warnings.append(GameImportWarning(
                    kind: .dlcOnlyWithoutBase,
                    message: "只检测到 DLC，缺少对应的游戏本体"
                ))
            }
            return GroupedGameInput(baseTitleID: baseTID, displayName: inferredName, items: items, warnings: warnings)
        }
    }

    /// Computes a common source folder to hand to droidplay-core scripts (which scan a directory).
    public static func resolvedSourceDirectory(from sourcePaths: [String], fileManager: FileManager = .default) -> URL? {
        guard !sourcePaths.isEmpty else { return nil }
        let urls = sourcePaths.map { URL(fileURLWithPath: $0).standardizedFileURL }
        if urls.count == 1 {
            var isDir: ObjCBool = false
            if fileManager.fileExists(atPath: urls[0].path, isDirectory: &isDir), isDir.boolValue {
                return urls[0]
            }
            return urls[0].deletingLastPathComponent()
        }
        let parents = urls.map { url -> [String] in
            var isDir: ObjCBool = false
            let dir = (fileManager.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue)
                ? url
                : url.deletingLastPathComponent()
            return dir.pathComponents
        }
        guard var common = parents.first else { return nil }
        for comps in parents.dropFirst() {
            var idx = 0
            while idx < common.count && idx < comps.count && common[idx] == comps[idx] {
                idx += 1
            }
            common = Array(common.prefix(idx))
        }
        guard !common.isEmpty else { return urls[0].deletingLastPathComponent() }
        return NSURL.fileURL(withPathComponents: common)
    }

    private static func inferDisplayName(for baseTitleID: String, items: [ClassifiedInput]) -> String {
        if let seed = items.first(where: { $0.kind == .castNXBuildSeed }),
           let data = try? Data(contentsOf: seed.url.appendingPathComponent("seed.json")),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let appName = obj["app_name"] as? String,
           !appName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return appName
        }

        // Prefer base item name, then update/other items, then parent folder name.
        let ordered = items.sorted { lhs, rhs in
            let rank: (GameContentRole) -> Int = { role in
                switch role {
                case .base, .seedOrContainer: return 0
                case .update: return 1
                case .dlc: return 2
                }
            }
            return rank(lhs.role) < rank(rhs.role)
        }
        for item in ordered {
            let rawName = item.url.deletingPathExtension().lastPathComponent
            let cleaned = cleanGameName(rawName)
            if !cleaned.isEmpty {
                return cleaned
            }
        }
        if let parent = ordered.first?.url.deletingLastPathComponent().lastPathComponent {
            let cleanedParent = cleanGameName(parent)
            if !cleanedParent.isEmpty && cleanedParent.lowercased() != "downloads" {
                return cleanedParent
            }
        }
        return baseTitleID
    }

    private static func cleanGameName(_ raw: String) -> String {
        raw
            .replacingOccurrences(of: #"\[[^\]]*\]"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\([^)]*\)"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func fileSize(at url: URL, fileManager: FileManager) -> UInt64 {
        guard let attrs = try? fileManager.attributesOfItem(atPath: url.path),
              let num = attrs[.size] as? NSNumber else {
            return 0
        }
        return num.uint64Value
    }

    private static func directorySize(at url: URL, fileManager: FileManager) -> UInt64 {
        guard let enumerator = fileManager.enumerator(
            at: url,
            includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return 0
        }
        var total: UInt64 = 0
        for case let fileURL as URL in enumerator {
            if let values = try? fileURL.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]),
               values.isRegularFile == true,
               let size = values.fileSize, size > 0 {
                total &+= UInt64(size)
            }
        }
        return total
    }

    private static func isHex(_ scalar: UnicodeScalar) -> Bool {
        switch scalar.value {
        case 0x30...0x39, 0x41...0x46, 0x61...0x66:
            return true
        default:
            return false
        }
    }
}
