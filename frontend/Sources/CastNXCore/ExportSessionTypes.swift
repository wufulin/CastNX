import Foundation

/// Ordered milestone stages for Mac (①–④) and Android (①–⑤) export sessions (`docs/02-ui-ux-design-spec.md` §4.5).
public enum ExportMilestoneKind: Int, CaseIterable, Codable, Identifiable, Sendable {
    case checkProfileAndExtract = 0
    case rewriteGameCode = 1
    case translateShaders = 2
    case linkAndPackage = 3
    case installAndPushData = 4

    public var id: Int { rawValue }

    public var badgeNumber: String {
        switch self {
        case .checkProfileAndExtract: return "①"
        case .rewriteGameCode: return "②"
        case .translateShaders: return "③"
        case .linkAndPackage: return "④"
        case .installAndPushData: return "⑤"
        }
    }

    public var title: String {
        switch self {
        case .checkProfileAndExtract: return "检查 Profile 与解包"
        case .rewriteGameCode: return "改写游戏代码"
        case .translateShaders: return "翻译着色器"
        case .linkAndPackage: return "链接与封装签名包"
        case .installAndPushData: return "安装与推送数据"
        }
    }

    public static func milestones(for platform: PlatformTarget) -> [ExportMilestoneKind] {
        switch platform {
        case .macOS:
            return [.checkProfileAndExtract, .rewriteGameCode, .translateShaders, .linkAndPackage]
        case .android:
            return [.checkProfileAndExtract, .rewriteGameCode, .translateShaders, .linkAndPackage, .installAndPushData]
        case .windowsX64, .iOS:
            return []
        }
    }
}

public enum MilestoneRunState: Equatable, Sendable {
    case pending
    case running(detail: String?, fraction: Double?)
    case completed(detail: String?)
    case failed(reason: String)
}

/// Five canonical failure recovery modes from `docs/02-ui-ux-design-spec.md` §4.5.
public enum ExportFailureKind: String, Codable, CaseIterable, Equatable, Sendable {
    case noProfile
    case toolDownloadFailed
    case buildOrLinkFailed
    case installDeniedByUser
    case phoneOutOfSpace

    public var defaultMilestone: ExportMilestoneKind {
        switch self {
        case .noProfile, .toolDownloadFailed:
            return .checkProfileAndExtract
        case .buildOrLinkFailed:
            return .linkAndPackage
        case .installDeniedByUser, .phoneOutOfSpace:
            return .installAndPushData
        }
    }

    public var primaryActionTitle: String {
        switch self {
        case .noProfile: return "尝试实验构建"
        case .toolDownloadFailed: return "重试"
        case .buildOrLinkFailed: return "保存完整报告"
        case .installDeniedByUser: return "重新安装"
        case .phoneOutOfSpace: return "空间够了，重试"
        }
    }

    public var showsSecondaryRetry: Bool {
        switch self {
        case .noProfile, .buildOrLinkFailed:
            return true
        case .toolDownloadFailed, .installDeniedByUser, .phoneOutOfSpace:
            return false
        }
    }
}

public struct ExportFailureInfo: Equatable, Sendable {
    public let kind: ExportFailureKind
    public let platform: PlatformTarget
    public let milestone: ExportMilestoneKind
    public let headline: String
    public let detail: String

    public init(
        kind: ExportFailureKind,
        platform: PlatformTarget,
        milestone: ExportMilestoneKind,
        headline: String,
        detail: String
    ) {
        self.kind = kind
        self.platform = platform
        self.milestone = milestone
        self.headline = headline
        self.detail = detail
    }
}

public struct ExportPlatformArtifacts: Equatable, Sendable {
    public let platform: PlatformTarget
    public let macAppURL: URL?
    public let androidAPKURL: URL?
    public let androidRomfsURL: URL?
    public let androidPackageID: String?
    public let installedDeviceName: String?

    public init(
        platform: PlatformTarget,
        macAppURL: URL? = nil,
        androidAPKURL: URL? = nil,
        androidRomfsURL: URL? = nil,
        androidPackageID: String? = nil,
        installedDeviceName: String? = nil
    ) {
        self.platform = platform
        self.macAppURL = macAppURL
        self.androidAPKURL = androidAPKURL
        self.androidRomfsURL = androidRomfsURL
        self.androidPackageID = androidPackageID
        self.installedDeviceName = installedDeviceName
    }
}

/// Complete immutable configuration passed to `ExportPipelineRunner` after preflight & signing gate pass.
public struct ExportBuildRequest: Equatable, Sendable {
    public let titleID: String
    public let displayName: String
    public let sourceDirectory: URL
    public let switchGeneration: SwitchGeneration
    public let requiresProdKeys: Bool
    public let platforms: [PlatformTarget]
    public let macEngine: MacEngineOption
    public let androidExportOnly: Bool
    public let androidExternalRomfs: Bool
    public let targetDeviceSerial: String?
    public let targetDeviceName: String?
    public let exportRootDirectory: URL
    public let experimentalBuild: Bool

    public init(
        titleID: String,
        displayName: String,
        sourceDirectory: URL,
        switchGeneration: SwitchGeneration,
        requiresProdKeys: Bool,
        platforms: [PlatformTarget],
        macEngine: MacEngineOption,
        androidExportOnly: Bool,
        androidExternalRomfs: Bool,
        targetDeviceSerial: String?,
        targetDeviceName: String?,
        exportRootDirectory: URL,
        experimentalBuild: Bool = false
    ) {
        self.titleID = titleID
        self.displayName = displayName
        self.sourceDirectory = sourceDirectory
        self.switchGeneration = switchGeneration
        self.requiresProdKeys = requiresProdKeys
        self.platforms = platforms
        self.macEngine = macEngine
        self.androidExportOnly = androidExportOnly
        self.androidExternalRomfs = androidExternalRomfs
        self.targetDeviceSerial = targetDeviceSerial
        self.targetDeviceName = targetDeviceName
        self.exportRootDirectory = exportRootDirectory
        self.experimentalBuild = experimentalBuild
    }
}

/// Inline preflight item displayed before starting a build (`docs/02-ui-ux-design-spec.md` §4.2).
public struct PreflightCheckItem: Identifiable, Equatable, Sendable {
    public enum Kind: String, Equatable, Sendable {
        case toolchain
        case deviceAuth
        case freeSpace
        case prodKeys
    }

    public enum Status: Equatable, Sendable {
        case pending
        case checking
        case passed(detail: String)
        case failed(message: String, primaryAction: PreflightFixAction, allowExportOnlyFallback: Bool)
    }

    public var id: String { kind.rawValue }
    public let kind: Kind
    public let label: String
    public var status: Status

    public init(kind: Kind, label: String, status: Status = .pending) {
        self.kind = kind
        self.label = label
        self.status = status
    }
}

public enum PreflightFixAction: Equatable, Sendable {
    case repairToolchain(ToolchainFixKind, buttonTitle: String)
    case openUsbGuide
    case retryCheck(buttonTitle: String)
    case importProdKeys
    case switchToExportOnly

    public var buttonTitle: String {
        switch self {
        case .repairToolchain(_, let title): return title
        case .openUsbGuide: return "如何开启 USB 调试"
        case .retryCheck(let title): return title
        case .importProdKeys: return "导入 prod.keys"
        case .switchToExportOnly: return "改为只导出文件"
        }
    }
}
