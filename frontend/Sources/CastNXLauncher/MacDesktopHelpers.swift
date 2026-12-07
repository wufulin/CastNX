import AppKit
import CastNXCore
import Foundation
import GameController
import UniformTypeIdentifiers

/// macOS desktop interactions (file panels, Finder reveal, app launch, clipboard) isolated in CastNXLauncher.
@MainActor
public enum MacDesktopHelpers {
    public static func pickGameFilesOrFolders() -> [URL] {
        let panel = NSOpenPanel()
        panel.title = "选择游戏文件或文件夹"
        panel.message = "支持文件夹、NSP、NSZ、XCI、XCZ、Switch 2 NUP 或构建种子，按 TitleID 自动归组"
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        return panel.runModal() == .OK ? panel.urls : []
    }

    public static func pickProdKeysFile() -> URL? {
        let panel = NSOpenPanel()
        panel.title = "选择 prod.keys"
        panel.message = "仅限从自有 Switch 导出的 prod.keys（Switch 2 .nup / 导出目录无需密钥）"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        return panel.runModal() == .OK ? panel.url : nil
    }

    public static func pickKeystoreFile() -> URL? {
        let panel = NSOpenPanel()
        panel.title = "选择已有的 Android 签名密钥"
        panel.message = "支持 .p12、.jks 或 .json 密钥文件"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [
            UTType(filenameExtension: "p12") ?? .data,
            UTType(filenameExtension: "jks") ?? .data,
            UTType(filenameExtension: "keystore") ?? .data,
            .json,
        ]
        return panel.runModal() == .OK ? panel.url : nil
    }

    public static func pickSaveArchiveForImport() -> URL? {
        let panel = NSOpenPanel()
        panel.title = "选择要导入的存档压缩包"
        panel.message = "支持 CastNX / DroidPlay 导出的 .zip 存档包或标准 Switch 存档压缩包"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.zip]
        return panel.runModal() == .OK ? panel.url : nil
    }

    public static func pickSaveBackupDestination(defaultFileName: String) -> URL? {
        let panel = NSSavePanel()
        panel.title = "备份 Mac 存档到…"
        panel.nameFieldStringValue = defaultFileName
        panel.allowedContentTypes = [.zip]
        return panel.runModal() == .OK ? panel.url : nil
    }

    public static func pickDirectory(title: String, message: String, initialDirectory: URL? = nil) -> URL? {
        let panel = NSOpenPanel()
        panel.title = title
        panel.message = message
        panel.directoryURL = initialDirectory
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        return panel.runModal() == .OK ? panel.url : nil
    }

    @discardableResult
    public static func saveDiagnosticReport(contents: String, suggestedFilename: String) -> URL? {
        let panel = NSSavePanel()
        panel.title = "保存完整诊断报告"
        panel.nameFieldStringValue = suggestedFilename
        panel.allowedContentTypes = [.plainText]
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        try? contents.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    public static func revealInFinder(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    public static func launchMacApp(at url: URL) {
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: config) { _, _ in }
    }

    public static func copyToClipboard(_ text: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
    }

    /// Extracts local file URLs from SwiftUI `NSItemProvider` drop payloads.
    public static func extractDroppedFileURLs(from providers: [NSItemProvider], completion: @escaping @MainActor ([URL]) -> Void) {
        let group = DispatchGroup()
        let lock = NSLock()
        nonisolated(unsafe) var collected: [URL] = []

        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            group.enter()
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                defer { group.leave() }
                let resolved: URL?
                if let data = item as? Data {
                    resolved = URL(dataRepresentation: data, relativeTo: nil)
                } else if let url = item as? URL {
                    resolved = url
                } else if let nsurl = item as? NSURL {
                    resolved = nsurl as URL
                } else {
                    resolved = nil
                }
                if let resolved {
                    lock.lock()
                    collected.append(resolved)
                    lock.unlock()
                }
            }
        }

        group.notify(queue: .main) {
            let finalURLs = collected
            Task { @MainActor in
                completion(finalURLs)
            }
        }
    }
}

/// Lightweight GameController observer enabling D-pad ←/→ game switching, A confirm, and B back (`docs/02-ui-ux-design-spec.md` §4.1).
@MainActor
public final class PadNavigationController: ObservableObject {
    public enum Action: Sendable {
        case left
        case right
        case confirm
        case back
    }

    private var onAction: ((Action) -> Void)?
    private var connectObserver: NSObjectProtocol?

    public init() {}

    public func start(onAction: @escaping (Action) -> Void) {
        self.onAction = onAction
        for controller in GCController.controllers() {
            attach(controller)
        }
        connectObserver = NotificationCenter.default.addObserver(
            forName: .GCControllerDidConnect,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                for controller in GCController.controllers() {
                    self?.attach(controller)
                }
            }
        }
    }

    public func stop() {
        if let obs = connectObserver {
            NotificationCenter.default.removeObserver(obs)
            connectObserver = nil
        }
        onAction = nil
    }

    private func attach(_ controller: GCController) {
        guard let gamepad = controller.extendedGamepad else { return }
        gamepad.dpad.left.pressedChangedHandler = { [weak self] _, _, pressed in
            guard pressed else { return }
            Task { @MainActor [weak self] in self?.onAction?(.left) }
        }
        gamepad.dpad.right.pressedChangedHandler = { [weak self] _, _, pressed in
            guard pressed else { return }
            Task { @MainActor [weak self] in self?.onAction?(.right) }
        }
        gamepad.buttonA.pressedChangedHandler = { [weak self] _, _, pressed in
            guard pressed else { return }
            Task { @MainActor [weak self] in self?.onAction?(.confirm) }
        }
        gamepad.buttonB.pressedChangedHandler = { [weak self] _, _, pressed in
            guard pressed else { return }
            Task { @MainActor [weak self] in self?.onAction?(.back) }
        }
    }
}
