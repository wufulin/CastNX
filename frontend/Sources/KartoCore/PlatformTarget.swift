import Foundation

/// Four supported destination platforms and their underlying CPU engine families.
public enum PlatformTarget: String, CaseIterable, Codable, Identifiable, Sendable {
    case macOS
    case android
    case windowsX64
    case iOS

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .macOS: return "macOS"
        case .android: return "Android"
        case .windowsX64: return "Windows 11 x64"
        case .iOS: return "iOS"
        }
    }

    public var engineFamily: EngineFamily {
        switch self {
        case .macOS, .android, .iOS:
            return .arm64NativeRewrite
        case .windowsX64:
            return .x64Recompile
        }
    }

    /// Whether the macOS launcher can directly build for this platform.
    public var isSupportedInMacMVP: Bool {
        switch self {
        case .macOS, .android, .iOS:
            return true
        case .windowsX64:
            return false
        }
    }

    public var availabilitySummary: String {
        switch self {
        case .macOS:
            return "Apple Silicon 原生 .app（Metal）"
        case .android:
            return "每款游戏独立 APK（Vulkan · adb 安装）"
        case .windowsX64:
            return "由后续 Windows 启动器提供（x64 重编译）"
        case .iOS:
            return "共享壳一次签名装多款（iOS 26+ · Metal 4）"
        }
    }
}

public enum EngineFamily: String, Codable, Sendable {
    case arm64NativeRewrite
    case x64Recompile
}

/// Captures the D-004 mandatory signing key backup rule before first Android export.
public struct KeystoreBackupStatus: Codable, Equatable, Sendable {
    public let keystoreExists: Bool
    public let fingerprintSHA256: String?
    public let backupConfirmedAt: Date?
    public let backupLocationHint: String?

    public init(
        keystoreExists: Bool,
        fingerprintSHA256: String? = nil,
        backupConfirmedAt: Date? = nil,
        backupLocationHint: String? = nil
    ) {
        self.keystoreExists = keystoreExists
        self.fingerprintSHA256 = fingerprintSHA256
        self.backupConfirmedAt = backupConfirmedAt
        self.backupLocationHint = backupLocationHint
    }

    /// Android export is strictly gated until the private signing key exists and has a confirmed backup.
    public var canProceedWithAndroidExport: Bool {
        keystoreExists && backupConfirmedAt != nil
    }
}

/// Accurate save interoperability classification per `docs/00-master-architecture.md` §6.
public enum SaveInteroperability: String, Codable, Equatable, Sendable {
    case sharedDmHostFormat
    case standaloneManualMigration
    case unverifiedCrossEngine

    public var userNotice: String {
        switch self {
        case .sharedDmHostFormat:
            return "Mac 与 Android 同源引擎共用存档格式，可经暂停菜单导出/导入双向互通。"
        case .standaloneManualMigration:
            return "该特调引擎使用独立存档结构，不与通用引擎自动互通。"
        case .unverifiedCrossEngine:
            return "跨 CPU 引擎家族的存档迁移需在后续阶段实测确认。"
        }
    }
}
