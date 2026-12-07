import CastNXCore
import Combine
import Foundation

/// `@MainActor` model store driving the Cross-Platform Save Transfer & Backup Center (`P2.2`).
@MainActor
public final class SaveCenterStore: ObservableObject {
    public enum Operation: String, Sendable {
        case inspect
        case backupToFile
        case pushToPhone
        case pullFromPhone
        case previewArchive
        case restoreToMac
    }

    @Published public private(set) var activeGame: GameCatalogEntry?
    @Published public private(set) var overview: GameSaveOverview?
    @Published public private(set) var pendingPreview: SaveArchivePreview?
    @Published public private(set) var activeOperation: Operation?
    @Published public private(set) var lastBannerMessage: String?
    @Published public private(set) var lastPhoneStepsHint: String?
    @Published public private(set) var lastError: String?

    public var isBusy: Bool { activeOperation != nil }

    public let paths: CastNXPaths
    private let vault: SaveVaultManager
    private let adbClient: AdbClient
    private unowned let deviceStore: AndroidDeviceStore

    public init(
        paths: CastNXPaths,
        deviceStore: AndroidDeviceStore,
        runner: any CommandRunning = SystemCommandRunner()
    ) {
        self.paths = paths
        self.deviceStore = deviceStore
        self.vault = SaveVaultManager(paths: paths, runner: runner)
        self.adbClient = AdbClient(paths: paths, runner: runner)
    }

    public func open(for game: GameCatalogEntry) {
        activeGame = game
        pendingPreview = nil
        lastBannerMessage = nil
        lastPhoneStepsHint = nil
        lastError = nil
        Task { await refresh() }
    }

    public func refresh() async {
        guard let game = activeGame else { return }
        activeOperation = .inspect
        lastError = nil
        defer { activeOperation = nil }
        do {
            overview = try await vault.inspectGameSaves(
                titleID: game.titleID,
                device: deviceStore.activeDevice
            )
        } catch {
            lastError = error.localizedDescription
        }
    }

    public func backupMacSave(to destinationURL: URL) async -> String? {
        guard let game = activeGame else { return nil }
        activeOperation = .backupToFile
        lastError = nil
        lastBannerMessage = nil
        defer { activeOperation = nil }
        do {
            let out = try await vault.exportMacSaveArchive(
                titleID: game.titleID,
                gameTitle: game.title,
                to: destinationURL
            )
            let msg = "已备份 Mac 存档到 \(out.lastPathComponent)"
            lastBannerMessage = msg
            await refresh()
            return msg
        } catch {
            lastError = error.localizedDescription
            return nil
        }
    }

    public func createLocalMacSnapshot() async -> String? {
        guard let game = activeGame else { return nil }
        activeOperation = .backupToFile
        lastError = nil
        lastBannerMessage = nil
        defer { activeOperation = nil }
        do {
            let snap = try await vault.createMacSnapshot(
                titleID: game.titleID,
                gameTitle: game.title
            )
            let msg = "已保存 Mac 本地快照：\(snap.fileName)"
            lastBannerMessage = msg
            await refresh()
            return msg
        } catch {
            lastError = error.localizedDescription
            return nil
        }
    }

    public func pushMacSaveToPhone() async -> String? {
        guard let game = activeGame else { return nil }
        guard let device = deviceStore.activeDevice else {
            lastError = "请先通过 USB 或无线调试连接 Android 手机"
            return nil
        }
        activeOperation = .pushToPhone
        lastError = nil
        lastBannerMessage = nil
        lastPhoneStepsHint = nil
        defer { activeOperation = nil }
        do {
            let report = try await vault.pushMacSaveToPhone(
                titleID: game.titleID,
                gameTitle: game.title,
                serial: device.serial
            )
            lastBannerMessage = report.message
            lastPhoneStepsHint = report.phoneStepsHint
            await refresh()
            return report.message
        } catch {
            lastError = error.localizedDescription
            return nil
        }
    }

    public func pushSnapshotToPhone(_ snapshot: SaveSnapshotRecord) async -> String? {
        guard let game = activeGame else { return nil }
        guard let device = deviceStore.activeDevice else {
            lastError = "请先连接 Android 手机后再推送"
            return nil
        }
        activeOperation = .pushToPhone
        lastError = nil
        lastBannerMessage = nil
        lastPhoneStepsHint = nil
        defer { activeOperation = nil }
        do {
            let report = try await vault.pushArchiveToPhone(
                archiveURL: snapshot.fileURL,
                titleID: game.titleID,
                serial: device.serial
            )
            lastBannerMessage = report.message
            lastPhoneStepsHint = report.phoneStepsHint
            await refresh()
            return report.message
        } catch {
            lastError = error.localizedDescription
            return nil
        }
    }

    /// Pulls phone exports from `/sdcard/Android/media/<pkg>/export/` into CastNX's `phone-backups/`
    /// and optionally opens a preview of the latest pulled archive ready for one-click Mac restore.
    public func pullPhoneSaves(previewLatestForRestore: Bool = false) async -> String? {
        guard let game = activeGame else { return nil }
        guard let device = deviceStore.activeDevice else {
            lastError = "未检测到已连接的 Android 手机"
            return nil
        }
        activeOperation = .pullFromPhone
        lastError = nil
        lastBannerMessage = nil
        defer { activeOperation = nil }
        do {
            let result = try await adbClient.backupPhoneSaves(serial: device.serial, titleID: game.titleID)
            lastBannerMessage = result.message
            if previewLatestForRestore {
                let preferred = result.pulledFiles.first(where: { $0.lastPathComponent.lowercased() == "latest.zip" })
                    ?? result.pulledFiles.sorted(by: { $0.lastPathComponent > $1.lastPathComponent }).first
                if let target = preferred {
                    pendingPreview = try await vault.inspectArchive(at: target, expectedTitleID: game.titleID)
                }
            }
            await refresh()
            return result.message
        } catch {
            lastError = error.localizedDescription
            return nil
        }
    }

    public func inspectArchiveForRestore(_ url: URL) async {
        guard let game = activeGame else { return }
        activeOperation = .previewArchive
        lastError = nil
        defer { activeOperation = nil }
        do {
            pendingPreview = try await vault.inspectArchive(at: url, expectedTitleID: game.titleID)
        } catch {
            lastError = error.localizedDescription
        }
    }

    public func clearPreview() {
        pendingPreview = nil
    }

    public func confirmRestorePendingPreviewToMac() async -> String? {
        guard let game = activeGame, let preview = pendingPreview else { return nil }
        activeOperation = .restoreToMac
        lastError = nil
        lastBannerMessage = nil
        defer { activeOperation = nil }
        do {
            let report = try await vault.restoreArchiveToMac(
                archiveURL: preview.archiveURL,
                titleID: game.titleID,
                gameTitle: game.title
            )
            pendingPreview = nil
            lastBannerMessage = report.message
            await refresh()
            return report.message
        } catch {
            lastError = error.localizedDescription
            return nil
        }
    }

    public func launchGameOnPhone() async -> Bool {
        guard let game = activeGame, let device = deviceStore.activeDevice else { return false }
        let res = await adbClient.launchGame(serial: device.serial, titleID: game.titleID)
        return res.succeeded
    }
}
