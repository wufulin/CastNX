import Foundation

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

    public init(
        url: URL,
        kind: GameInputKind,
        role: GameContentRole,
        titleID: String?,
        baseTitleID: String?
    ) {
        self.url = url.standardizedFileURL
        self.kind = kind
        self.role = role
        self.titleID = titleID
        self.baseTitleID = baseTitleID
    }
}

public struct GroupedGameInput: Codable, Equatable, Identifiable, Sendable {
    public var id: String { baseTitleID }
    public let baseTitleID: String
    public let displayName: String
    public let items: [ClassifiedInput]

    public var requiresProdKeys: Bool {
        items.contains { $0.kind.requiresProdKeys }
    }

    public var hasUpdate: Bool {
        items.contains { $0.role == .update }
    }

    public var dlcCount: Int {
        items.filter { $0.role == .dlc }.count
    }

    public init(baseTitleID: String, displayName: String, items: [ClassifiedInput]) {
        self.baseTitleID = baseTitleID
        self.displayName = displayName
        self.items = items
    }
}

public enum GameInputClassifier {
    private static let switch1Extensions: Set<String> = ["nsp", "nsz", "xci", "xcz"]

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
            // Enforce non-hex boundaries so 17+ hex strings don't match accidentally.
            if i > 0, isHex(chars[i - 1]) { continue }
            if i + 16 < chars.count, isHex(chars[i + 16]) { continue }
            let candidate = String(String.UnicodeScalarView(slice)).uppercased()
            if candidate.hasPrefix("0100") || candidate.hasPrefix("0400") {
                return candidate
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
                return ClassifiedInput(
                    url: standardized,
                    kind: .castNXBuildSeed,
                    role: .seedOrContainer,
                    titleID: normalized,
                    baseTitleID: normalized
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
                    baseTitleID: derived?.base ?? tid
                )
            }
            return ClassifiedInput(url: standardized, kind: .unknown, role: .base, titleID: nil, baseTitleID: nil)
        }

        let ext = standardized.pathExtension.lowercased()
        let tid = extractTitleID(from: standardized.lastPathComponent)
            ?? extractTitleID(from: standardized.deletingLastPathComponent().lastPathComponent)

        if ext == "nup" {
            let derived = tid.flatMap(deriveBaseTitleID(from:))
            return ClassifiedInput(
                url: standardized,
                kind: .switch2Nup,
                role: .seedOrContainer,
                titleID: tid,
                baseTitleID: derived?.base ?? tid
            )
        }

        if switch1Extensions.contains(ext) {
            let derived = tid.flatMap(deriveBaseTitleID(from:))
            return ClassifiedInput(
                url: standardized,
                kind: .switch1BaseOrPackage,
                role: derived?.role ?? .base,
                titleID: tid,
                baseTitleID: derived?.base ?? tid
            )
        }

        return ClassifiedInput(url: standardized, kind: .unknown, role: .base, titleID: tid, baseTitleID: nil)
    }

    /// Recursively expands dropped folders (unless they are seeds/dumps) and groups items by base TitleID.
    public static func groupDroppedURLs(_ urls: [URL], fileManager: FileManager = .default) -> [GroupedGameInput] {
        var classified: [ClassifiedInput] = []
        for url in urls {
            let item = classify(url: url, fileManager: fileManager)
            if item.kind == .castNXBuildSeed || item.kind == .decryptedDumpFolder {
                classified.append(item)
                continue
            }
            var isDir: ObjCBool = false
            if fileManager.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
                if let children = try? fileManager.contentsOfDirectory(
                    at: url,
                    includingPropertiesForKeys: nil,
                    options: [.skipsHiddenFiles]
                ) {
                    for child in children.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                        let childItem = classify(url: child, fileManager: fileManager)
                        if childItem.kind != .unknown {
                            classified.append(childItem)
                        }
                    }
                }
            } else if item.kind != .unknown {
                classified.append(item)
            }
        }

        var buckets: [String: [ClassifiedInput]] = [:]
        for item in classified {
            guard let base = item.baseTitleID else { continue }
            buckets[base, default: []].append(item)
        }

        return buckets.keys.sorted().map { baseTID in
            let items = buckets[baseTID] ?? []
            let inferredName = inferDisplayName(for: baseTID, items: items)
            return GroupedGameInput(baseTitleID: baseTID, displayName: inferredName, items: items)
        }
    }

    private static func inferDisplayName(for baseTitleID: String, items: [ClassifiedInput]) -> String {
        if let seed = items.first(where: { $0.kind == .castNXBuildSeed }),
           let data = try? Data(contentsOf: seed.url.appendingPathComponent("seed.json")),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let appName = obj["app_name"] as? String,
           !appName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return appName
        }
        let primary = items.first(where: { $0.role == .base }) ?? items.first
        guard let rawName = primary?.url.deletingPathExtension().lastPathComponent else {
            return baseTitleID
        }
        let cleaned = rawName
            .replacingOccurrences(of: #"\[[^\]]*\]"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? baseTitleID : cleaned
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
