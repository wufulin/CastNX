import Foundation

/// Mac-side engine choices exposed in the Export Page engine drawer (`docs/02-ui-ux-design-spec.md` §4.2).
public enum MacEngineOption: String, Codable, CaseIterable, Identifiable, Sendable {
    case generic         // karto-engine (nxnative / droidplay-core lineage) universal engine
    case macNativeGames  // MacNativeGames (12 titles: 5 unified shared-save, 7 per-game standalone)
    case kidWithSword    // Kid with Sword (OoT Switch 2: 0400486024DEC000)
    case noLagKart       // No Lag Kart (Mario Kart World Switch 2: 0400C3F00006E000)
    case nxkit           // nxkit (independent save structure)

    public var id: String { rawValue }

    public var isTuned: Bool {
        switch self {
        case .macNativeGames, .kidWithSword, .noLagKart:
            return true
        case .generic, .nxkit:
            return false
        }
    }

    public var shortName: String {
        switch self {
        case .generic: return "通用引擎"
        case .macNativeGames: return "MacNativeGames 特调"
        case .kidWithSword: return "Kid with Sword 特调"
        case .noLagKart: return "No Lag Kart 特调"
        case .nxkit: return "nxkit 引擎"
        }
    }

    public func detailedLabel(for titleID: String) -> String {
        let tid = (try? BrandConfig.normalizeTitleID(titleID)) ?? titleID.uppercased()
        switch self {
        case .generic:
            return "通用引擎"
        case .macNativeGames:
            if EngineCatalog.macNativeGamesUnifiedTitleIDs.contains(tid) {
                return "MacNativeGames 特调 · 统一构建"
            }
            return "MacNativeGames 独立移植 · 仅 Mac"
        case .kidWithSword:
            return "Kid with Sword 特调"
        case .noLagKart:
            return "No Lag Kart 特调 · 仅 Mac"
        case .nxkit:
            return "nxkit 引擎 · 仅 Mac"
        }
    }

    public func saveBadgeText(for titleID: String) -> String {
        if EngineCatalog.sharesSaveWithAndroid(macEngine: self, titleID: titleID) {
            if self == .macNativeGames {
                return "统一构建 · 存档互通"
            }
            return "存档互通"
        }
        return "独立存档 · 不互通"
    }

    public var repositorySlug: String? {
        switch self {
        case .generic: return "wufulin/karto-engine"
        case .macNativeGames: return "ly05010419/MacNativeGames"
        case .kidWithSword: return "cheemu21/kid-with-sword-remake"
        case .noLagKart: return "kingbumi31/no-lag-kart"
        case .nxkit: return nil
        }
    }
}

/// Android compatibility status shown on the Home hero card (`docs/02-ui-ux-design-spec.md` §4.1).
public struct AndroidCompatBadge: Codable, Equatable, Sendable {
    public enum Tier: String, Codable, Equatable, Sendable {
        case verifiedOnDevice
        case playable
        case inGame
        case unverified
    }

    public let tier: Tier
    public let label: String
    public let detail: String?

    public init(tier: Tier, label: String, detail: String? = nil) {
        self.tier = tier
        self.label = label
        self.detail = detail
    }

    public static let unverified = AndroidCompatBadge(tier: .unverified, label: "未验证")
}

/// Accurate tuned-engine allowlists & save interoperability rules mirrored from NX2Apple
/// (`EngineUpstream.swift`, `MacNativeGamesBuilder.swift`, `MngSharedSave.swift`).
public enum EngineCatalog {
    public static let ootSwitch2TitleID = "0400486024DEC000"
    public static let mkwSwitch2TitleID = "0400C3F00006E000"

    /// 5 MacNativeGames unified-builder titles that share external `DM_SAVE` with `dm/host` (MNG #2375).
    public static let macNativeGamesUnifiedTitleIDs: Set<String> = [
        "0100F2C0115B6000", // The Legend of Zelda: Tears of the Kingdom
        "01007EF00011E000", // The Legend of Zelda: Breath of the Wild
        "0400486024DEC000", // The Legend of Zelda: Ocarina of Time (Switch 2)
        "040074A01BF12000", // Donkey Kong Bananza (Switch 2)
        "0400A3A01EE4C000", // Pokémon Pokopia (Switch 2)
    ]

    /// 7 MacNativeGames standalone per-game ports with independent save layout (do NOT share `DM_SAVE`).
    public static let macNativeGamesStandaloneTitleIDs: Set<String> = [
        "010093801237C000", // Metroid Dread
        "01002DA013484000", // The Legend of Zelda: Skyward Sword HD
        "010048900CF64000", // WORLDEND SYNDROME
        "0100FE701475A000", // Teenage Mutant Ninja Turtles: Shredder's Revenge
        "01006F8002326000", // Animal Crossing: New Horizons
        "01008CF01BAAC000", // The Legend of Zelda: Echoes of Wisdom
        "0100000000010000", // Super Mario Odyssey
    ]

    public static let macNativeGamesAllTitleIDs: Set<String> =
        macNativeGamesUnifiedTitleIDs.union(macNativeGamesStandaloneTitleIDs)

    /// Returns tuned engines allowed for `titleID` (empty for titles without specialized engines).
    public static func tunedEngines(for titleID: String) -> [MacEngineOption] {
        guard let tid = try? BrandConfig.normalizeTitleID(titleID) else { return [] }
        var out: [MacEngineOption] = []
        if tid == ootSwitch2TitleID {
            out.append(.kidWithSword)
        }
        if tid == mkwSwitch2TitleID {
            out.append(.noLagKart)
        }
        if macNativeGamesAllTitleIDs.contains(tid) {
            out.append(.macNativeGames)
        }
        return out
    }

    /// Returns the preferred tuned engine for Mac-only builds, if one exists.
    public static func recommendedTunedEngine(for titleID: String) -> MacEngineOption? {
        tunedEngines(for: titleID).first
    }

    /// Returns all Mac engine choices to display in the Export Page drawer for `titleID`.
    public static func availableMacEngines(for titleID: String) -> [MacEngineOption] {
        var options: [MacEngineOption] = [.generic]
        options.append(contentsOf: tunedEngines(for: titleID))
        options.append(.nxkit)
        return options
    }

    /// Per `docs/02-ui-ux-design-spec.md` §4.2:
    /// - Multi-platform selection ALWAYS defaults to `.generic` for consistent behavior and shared saves.
    /// - Mac-only selection defaults to the matching tuned engine when available.
    public static func defaultMacEngine(
        for titleID: String,
        macSelected: Bool,
        androidSelected: Bool
    ) -> MacEngineOption {
        if macSelected && !androidSelected, let tuned = recommendedTunedEngine(for: titleID) {
            return tuned
        }
        return .generic
    }

    /// Strict save-interoperability classification with Android's `droidplay-core` (`dm/host`).
    public static func sharesSaveWithAndroid(macEngine: MacEngineOption, titleID: String) -> Bool {
        let tid = (try? BrandConfig.normalizeTitleID(titleID)) ?? titleID.uppercased()
        switch macEngine {
        case .generic, .kidWithSword, .noLagKart:
            return true
        case .macNativeGames:
            return macNativeGamesUnifiedTitleIDs.contains(tid)
        case .nxkit:
            return false
        }
    }

    /// Only show the cross-platform save incompatibility warning when the chosen Mac engine does NOT
    /// share saves with `dm/host` AND (Android is selected OR the game already has an Android build).
    public static func shouldShowSaveIncompatibilityWarning(
        macEngine: MacEngineOption,
        titleID: String,
        macSelected: Bool,
        androidSelected: Bool,
        gameHasAndroidBuild: Bool
    ) -> Bool {
        guard macSelected else { return false }
        guard !sharesSaveWithAndroid(macEngine: macEngine, titleID: titleID) else { return false }
        return androidSelected || gameHasAndroidBuild
    }

    /// Real local Phase S hardware-verified records on OPPO Find X10 (Mali-G1-Ultra MC12, Android 17).
    public static let localVerifiedAndroidRecords: [String: AndroidCompatBadge] = [
        "0100A3501946E000": AndroidCompatBadge(
            tier: .verifiedOnDevice,
            label: "已在 Find X10 进局",
            detail: "Phase S 实测 · 26–29 fps（原版 30 fps）· 双向存档往返通过"
        ),
        "0100ABF008968000": AndroidCompatBadge(
            tier: .verifiedOnDevice,
            label: "已在 Find X10 进局",
            detail: "Phase S 实测 · 稳跑 30 fps · 41,516 着色器含 2 项 DLC"
        ),
    ]

    /// Resolves Android compatibility status from local hardware-verified records plus the synced
    /// `engine/README.md` Game Status table (when present).
    public static func androidCompatStatus(for titleID: String, engineRoot: URL?) -> AndroidCompatBadge {
        guard let tid = try? BrandConfig.normalizeTitleID(titleID) else { return .unverified }
        if let verified = localVerifiedAndroidRecords[tid] {
            return verified
        }
        guard let engineRoot else { return .unverified }
        let readmeURL = engineRoot.appendingPathComponent("README.md", isDirectory: false)
        guard let text = try? String(contentsOf: readmeURL, encoding: .utf8) else {
            return .unverified
        }
        for line in text.split(whereSeparator: \.isNewline) {
            guard line.contains(tid) else { continue }
            let lower = line.lowercased()
            if lower.contains("playable") {
                return AndroidCompatBadge(tier: .playable, label: "可玩", detail: "droidplay-core Game Status")
            }
            if lower.contains("in-game") || lower.contains("in game") {
                return AndroidCompatBadge(tier: .inGame, label: "可进局", detail: "droidplay-core Game Status")
            }
        }
        return .unverified
    }
}
