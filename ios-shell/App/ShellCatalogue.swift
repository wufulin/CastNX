// CastNX iOS 26+ Shared Shell game discovery, .nxpart stitching, and per-game preferences.
import Foundation
import UIKit

struct ShellGameManifest: Decodable {
    let schema: Int
    let titleID: String
    let name: String
    let displayVersion: String
    let packageVersion: String
    let modules: [String]
    let nroCount: Int?
    let chain: String
    let loader: String
    let framework: String
    let frameworkExecutable: String
    let imageMarker: String?
    let romfsMarker: String
    let romfsIdentity: String?
    let minOS: String?
    let console: String?

    enum CodingKeys: String, CodingKey {
        case schema
        case titleID = "title_id"
        case name
        case displayVersion = "display_version"
        case packageVersion = "package_version"
        case modules
        case nroCount = "nro_count"
        case chain
        case loader
        case framework
        case frameworkExecutable = "framework_executable"
        case imageMarker = "image_marker"
        case romfsMarker = "romfs_marker"
        case romfsIdentity = "romfs_identity"
        case minOS = "min_os"
        case console
    }
}

struct ShellLauncherSetting: Decodable, Identifiable {
    let env: String
    let kind: String
    let label: String
    let note: String?
    let def: String
    let options: [[String]]?

    var id: String { env }

    enum CodingKeys: String, CodingKey {
        case env, kind, label, note, options
        case def = "default"
    }
}

struct ShellLauncherSettingsFile: Decodable {
    let settings: [ShellLauncherSetting]
}

enum ShellGameDataState: Equatable {
    case ready(totalBytes: UInt64, mslBytes: UInt64, chainMatch: Bool)
    case missingData
    case missingShaderTrailer(romfsBytes: UInt64)
    case joiningParts(partCount: Int)
    case invalidImage
}

struct ShellGameItem: Identifiable {
    let manifest: ShellGameManifest
    let frameworkURL: URL
    let artwork: UIImage?
    let romfsURL: URL
    let aocURL: URL?
    let saveBytes: UInt64
    let dataState: ShellGameDataState
    let languages: [(code: String, label: String)]
    let defaultLanguage: String

    var id: String { manifest.titleID }
    var isSwitch2: Bool { manifest.console == "switch2" }

    var isPlayable: Bool {
        if case .ready(_, _, let chainMatch) = dataState {
            return chainMatch
        }
        return false
    }
}

struct ShellGamePreferences: Codable, Equatable {
    var language: String = "en-US"
    var showFPS: Bool = false
    var metalHUD: Bool = false
    var opMode: String = "0" // 0 = Handheld (recommended for iPhone), 1 = Docked

    static func load(titleID: String, defaultLanguage: String) -> ShellGamePreferences {
        let key = "castnx.shell.prefs.\(titleID)"
        if let data = UserDefaults.standard.data(forKey: key),
           let decoded = try? JSONDecoder().decode(ShellGamePreferences.self, from: data) {
            return decoded
        }
        return ShellGamePreferences(language: defaultLanguage)
    }

    func save(titleID: String) {
        let key = "castnx.shell.prefs.\(titleID)"
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}

@MainActor
final class ShellCatalogue: ObservableObject {
    @Published var games: [ShellGameItem] = []
    @Published var freeDiskBytes: UInt64 = 0
    @Published var errorMessage: String?
    @Published var isBusy = false

    private let fm = FileManager.default

    var documentsURL: URL {
        URL(fileURLWithPath: String(cString: castnx_shell_documents_dir()), isDirectory: true)
    }

    var gamesRootURL: URL {
        documentsURL.appendingPathComponent("games", isDirectory: true)
    }

    func refresh() {
        freeDiskBytes = castnx_shell_free_disk_bytes()
        guard let frameworksURL = Bundle.main.privateFrameworksURL else {
            games = []
            return
        }
        let contents = (try? fm.contentsOfDirectory(
            at: frameworksURL,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        )) ?? []

        var discovered: [ShellGameItem] = []
        for url in contents where url.pathExtension == "framework" && url.lastPathComponent.hasPrefix("DmGame") {
            let manifestURL = url.appendingPathComponent("game.manifest.json")
            guard let data = try? Data(contentsOf: manifestURL),
                  let manifest = try? JSONDecoder().decode(ShellGameManifest.self, from: data),
                  manifest.loader == "FH" else {
                continue
            }
            discovered.append(buildItem(manifest: manifest, frameworkURL: url))
        }
        games = discovered.sorted { $0.manifest.name.localizedCaseInsensitiveCompare($1.manifest.name) == .orderedAscending }
    }

    func stitchPendingPartsIfNeeded(for titleID: String) async {
        let gameDir = gamesRootURL.appendingPathComponent(titleID, isDirectory: true)
        let partFiles = Self.findPartFiles(in: gameDir)
        guard !partFiles.isEmpty else { return }

        isBusy = true
        defer {
            isBusy = false
            refresh()
        }

        let targetURL = gameDir.appendingPathComponent("romfs.img")
        let tempURL = gameDir.appendingPathComponent("romfs.img.joining")
        do {
            try await Task.detached(priority: .userInitiated) {
                let fm = FileManager.default
                if fm.fileExists(atPath: tempURL.path) {
                    try fm.removeItem(at: tempURL)
                }
                fm.createFile(atPath: tempURL.path, contents: nil)
                let writer = try FileHandle(forWritingTo: tempURL)
                defer { try? writer.close() }
                for part in partFiles {
                    let reader = try FileHandle(forReadingFrom: part)
                    defer { try? reader.close() }
                    while let chunk = try reader.read(upToCount: 4 * 1024 * 1024), !chunk.isEmpty {
                        try writer.write(contentsOf: chunk)
                    }
                }
                if fm.fileExists(atPath: targetURL.path) {
                    try fm.removeItem(at: targetURL)
                }
                try fm.moveItem(at: tempURL, to: targetURL)
                for part in partFiles {
                    try? fm.removeItem(at: part)
                }
            }.value
        } catch {
            errorMessage = "合并游戏数据分片失败：\(error.localizedDescription)"
        }
    }

    func deleteGameData(for item: ShellGameItem) {
        let gameDir = gamesRootURL.appendingPathComponent(item.id, isDirectory: true)
        try? fm.removeItem(at: gameDir.appendingPathComponent("romfs.img"))
        for part in Self.findPartFiles(in: gameDir) {
            try? fm.removeItem(at: part)
        }
        try? fm.removeItem(at: gameDir.appendingPathComponent("aoc"))
        refresh()
    }

    func readRecentLog(for titleID: String) -> String {
        let logURL = gamesRootURL.appendingPathComponent(titleID, isDirectory: true).appendingPathComponent("log.txt")
        if let txt = try? String(contentsOf: logURL, encoding: .utf8), !txt.isEmpty {
            let lines = txt.components(separatedBy: .newlines)
            return lines.suffix(120).joined(separator: "\n")
        }
        let shellLogURL = documentsURL.appendingPathComponent("shell-log.txt")
        if let txt = try? String(contentsOf: shellLogURL, encoding: .utf8), !txt.isEmpty {
            return txt
        }
        return "暂无运行日志。"
    }

    func launch(_ item: ShellGameItem, window: UIWindow?) {
        guard let window else {
            errorMessage = "当前窗口不可用，无法启动游戏。"
            return
        }
        let prefs = ShellGamePreferences.load(titleID: item.id, defaultLanguage: item.defaultLanguage)
        let extraEnv: [String: String] = ["DM_OPMODE": prefs.opMode]
        let extraJSON = (try? String(data: JSONSerialization.data(withJSONObject: extraEnv), encoding: .utf8)) ?? "{}"
        let aocPath = item.aocURL?.path ?? ""

        let errPtr = castnx_shell_launch_game(
            item.manifest.titleID,
            item.frameworkURL.path,
            item.manifest.frameworkExecutable,
            item.manifest.imageMarker ?? "dmgame_image_marker",
            item.romfsURL.path,
            aocPath,
            prefs.language,
            prefs.showFPS ? 1 : 0,
            prefs.metalHUD ? 1 : 0,
            extraJSON,
            Unmanaged.passUnretained(window).toOpaque()
        )
        if let errPtr {
            errorMessage = String(cString: errPtr)
        }
    }

    private func buildItem(manifest: ShellGameManifest, frameworkURL: URL) -> ShellGameItem {
        let gameDir = gamesRootURL.appendingPathComponent(manifest.titleID, isDirectory: true)
        let romfsURL = gameDir.appendingPathComponent("romfs.img")
        let aocCandidate = gameDir.appendingPathComponent("aoc", isDirectory: true)
        let aocURL = fm.fileExists(atPath: aocCandidate.path) ? aocCandidate : nil

        let iconURL = frameworkURL.appendingPathComponent("icon.png")
        let artwork = UIImage(contentsOfFile: iconURL.path)

        let partFiles = Self.findPartFiles(in: gameDir)
        let state: ShellGameDataState
        if !partFiles.isEmpty {
            state = .joiningParts(partCount: partFiles.count)
        } else if !fm.fileExists(atPath: romfsURL.path) {
            state = .missingData
        } else {
            var romfsBytes: UInt64 = 0
            var mslBytes: UInt64 = 0
            var chainBuf = [CChar](repeating: 0, count: 64)
            let rc = castnx_shell_check_romfs_trailer(romfsURL.path, &romfsBytes, &mslBytes, &chainBuf, Int32(chainBuf.count))
            let hasLegacyMSL = fm.fileExists(atPath: frameworkURL.appendingPathComponent("msl").path)
            if rc == 2 {
                let trailerChain = String(cString: chainBuf)
                let match = trailerChain.isEmpty || trailerChain == manifest.chain
                let totalSize = (try? fm.attributesOfItem(atPath: romfsURL.path)[.size] as? UInt64) ?? (romfsBytes + mslBytes)
                state = .ready(totalBytes: totalSize, mslBytes: mslBytes, chainMatch: match)
            } else if rc == 1 && hasLegacyMSL {
                state = .ready(totalBytes: romfsBytes, mslBytes: 0, chainMatch: true)
            } else if rc == 1 {
                state = .missingShaderTrailer(romfsBytes: romfsBytes)
            } else {
                state = .invalidImage
            }
        }

        let (langs, defLang) = parseLanguages(in: frameworkURL)
        let saveBytes = directorySize(gameDir.appendingPathComponent("save", isDirectory: true))
        return ShellGameItem(
            manifest: manifest,
            frameworkURL: frameworkURL,
            artwork: artwork,
            romfsURL: romfsURL,
            aocURL: aocURL,
            saveBytes: saveBytes,
            dataState: state,
            languages: langs,
            defaultLanguage: defLang
        )
    }

    private func parseLanguages(in frameworkURL: URL) -> ([(String, String)], String) {
        let url = frameworkURL.appendingPathComponent("dm/launcher.json")
        guard let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(ShellLauncherSettingsFile.self, from: data),
              let langRow = file.settings.first(where: { $0.env == "DM_LANG" }) else {
            return ([("en-US", "English"), ("zh-Hans", "简体中文"), ("ja", "日本語")], "en-US")
        }
        let opts = (langRow.options ?? []).compactMap { pair -> (String, String)? in
            guard pair.count >= 2 else { return nil }
            return (pair[0], pair[1])
        }
        return (opts.isEmpty ? [("en-US", "English")] : opts, langRow.def)
    }

    private func directorySize(_ dir: URL) -> UInt64 {
        guard let enumerator = fm.enumerator(at: dir, includingPropertiesForKeys: [.fileSizeKey], options: [.skipsHiddenFiles]) else {
            return 0
        }
        var total: UInt64 = 0
        for case let fileURL as URL in enumerator {
            if let size = try? fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize {
                total += UInt64(max(0, size))
            }
        }
        return total
    }

    private static func findPartFiles(in dir: URL) -> [URL] {
        let items = (try? FileManager.default.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        )) ?? []
        return items
            .filter { $0.lastPathComponent.hasPrefix("romfs.img.nxpart.") }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }
}
