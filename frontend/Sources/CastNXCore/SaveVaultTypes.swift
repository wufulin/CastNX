import Foundation

public enum SaveSnapshotOrigin: String, Codable, Equatable, Sendable {
    case mac
    case phone
    case preRestore
    case manual

    public var displayLabel: String {
        switch self {
        case .mac: return "Mac 快照"
        case .phone: return "手机导出"
        case .preRestore: return "恢复前自动备份"
        case .manual: return "手动备份"
        }
    }
}

public struct SaveSnapshotRecord: Identifiable, Equatable, Sendable {
    public var id: String { fileURL.path }
    public let fileURL: URL
    public let fileName: String
    public let origin: SaveSnapshotOrigin
    public let sizeBytes: UInt64
    public let modifiedAt: Date

    public init(
        fileURL: URL,
        fileName: String,
        origin: SaveSnapshotOrigin,
        sizeBytes: UInt64,
        modifiedAt: Date
    ) {
        self.fileURL = fileURL
        self.fileName = fileName
        self.origin = origin
        self.sizeBytes = sizeBytes
        self.modifiedAt = modifiedAt
    }
}

public struct PhoneSaveRemoteEntry: Identifiable, Equatable, Sendable {
    public var id: String { remotePath }
    public let fileName: String
    public let remotePath: String
    public let sizeBytes: UInt64?

    public init(fileName: String, remotePath: String, sizeBytes: UInt64? = nil) {
        self.fileName = fileName
        self.remotePath = remotePath
        self.sizeBytes = sizeBytes
    }
}

public struct SaveArchivePreview: Equatable, Sendable {
    public let archiveURL: URL
    public let fileName: String
    public let archiveBytes: UInt64
    public let detectedTitleID: String?
    public let titleIDMatchesTarget: Bool
    public let saveFileCount: Int
    public let uncompressedBytes: UInt64
    public let sampleEntries: [String]
    public let hasDeviceSave: Bool

    public init(
        archiveURL: URL,
        fileName: String,
        archiveBytes: UInt64,
        detectedTitleID: String?,
        titleIDMatchesTarget: Bool,
        saveFileCount: Int,
        uncompressedBytes: UInt64,
        sampleEntries: [String],
        hasDeviceSave: Bool
    ) {
        self.archiveURL = archiveURL
        self.fileName = fileName
        self.archiveBytes = archiveBytes
        self.detectedTitleID = detectedTitleID
        self.titleIDMatchesTarget = titleIDMatchesTarget
        self.saveFileCount = saveFileCount
        self.uncompressedBytes = uncompressedBytes
        self.sampleEntries = sampleEntries
        self.hasDeviceSave = hasDeviceSave
    }
}

public struct GameSaveOverview: Equatable, Sendable {
    public let titleID: String
    public let macSaveDirectory: URL
    public let macFileCount: Int
    public let macTotalBytes: UInt64
    public let macLastModified: Date?
    public let phoneConnected: Bool
    public let phoneDeviceName: String?
    public let phoneSerial: String?
    public let phonePackageName: String
    public let phonePackageInstalled: Bool
    public let phoneExportedArchives: [PhoneSaveRemoteEntry]
    public let phoneStagedImports: [String]
    public let snapshots: [SaveSnapshotRecord]
    public let interoperabilityNote: String

    public var hasMacSave: Bool { macFileCount > 0 }
    public var hasPhoneExport: Bool { !phoneExportedArchives.isEmpty }

    public init(
        titleID: String,
        macSaveDirectory: URL,
        macFileCount: Int,
        macTotalBytes: UInt64,
        macLastModified: Date?,
        phoneConnected: Bool,
        phoneDeviceName: String?,
        phoneSerial: String?,
        phonePackageName: String,
        phonePackageInstalled: Bool,
        phoneExportedArchives: [PhoneSaveRemoteEntry],
        phoneStagedImports: [String],
        snapshots: [SaveSnapshotRecord],
        interoperabilityNote: String
    ) {
        self.titleID = titleID
        self.macSaveDirectory = macSaveDirectory
        self.macFileCount = macFileCount
        self.macTotalBytes = macTotalBytes
        self.macLastModified = macLastModified
        self.phoneConnected = phoneConnected
        self.phoneDeviceName = phoneDeviceName
        self.phoneSerial = phoneSerial
        self.phonePackageName = phonePackageName
        self.phonePackageInstalled = phonePackageInstalled
        self.phoneExportedArchives = phoneExportedArchives
        self.phoneStagedImports = phoneStagedImports
        self.snapshots = snapshots
        self.interoperabilityNote = interoperabilityNote
    }
}

public struct SaveTransferReport: Equatable, Sendable {
    public let localArchiveURL: URL
    public let remotePath: String
    public let sizeBytes: UInt64
    public let sha256Hex: String
    public let message: String
    public let phoneStepsHint: String

    public init(
        localArchiveURL: URL,
        remotePath: String,
        sizeBytes: UInt64,
        sha256Hex: String,
        message: String,
        phoneStepsHint: String
    ) {
        self.localArchiveURL = localArchiveURL
        self.remotePath = remotePath
        self.sizeBytes = sizeBytes
        self.sha256Hex = sha256Hex
        self.message = message
        self.phoneStepsHint = phoneStepsHint
    }
}

public struct SaveRestoreReport: Equatable, Sendable {
    public let restoredFileCount: Int
    public let preRestoreBackupURL: URL?
    public let destinationDirectory: URL
    public let message: String

    public init(
        restoredFileCount: Int,
        preRestoreBackupURL: URL?,
        destinationDirectory: URL,
        message: String
    ) {
        self.restoredFileCount = restoredFileCount
        self.preRestoreBackupURL = preRestoreBackupURL
        self.destinationDirectory = destinationDirectory
        self.message = message
    }
}

public enum SaveVaultError: Error, LocalizedError, Equatable, Sendable {
    case invalidTitleID(String)
    case noMacSaveFound
    case archiveNotFound(String)
    case archiveInvalid(String)
    case archiveEmpty
    case adbUnavailable
    case transferFailed(String)
    case checksumMismatch(expected: String, actual: String)
    case commandFailed(String)

    public var errorDescription: String? {
        switch self {
        case .invalidTitleID(let tid):
            return "无效的 TitleID：\(tid)"
        case .noMacSaveFound:
            return "这台 Mac 上还没有该游戏的存档，请先在 Mac 上运行并存一次档"
        case .archiveNotFound(let path):
            return "找不到存档包：\(path)"
        case .archiveInvalid(let reason):
            return "存档包无法读取：\(reason)"
        case .archiveEmpty:
            return "该存档包中未包含有效的游戏存档文件"
        case .adbUnavailable:
            return "未检测到 Android 连接工具（adb）或未连接手机"
        case .transferFailed(let detail):
            return "传输存档失败：\(detail)"
        case .checksumMismatch(let expected, let actual):
            return "推送到手机后的 SHA-256 校验不一致（期望 \(expected.prefix(12))，实际 \(actual.prefix(12))），请重试"
        case .commandFailed(let detail):
            return "存档处理命令失败：\(detail)"
        }
    }
}
