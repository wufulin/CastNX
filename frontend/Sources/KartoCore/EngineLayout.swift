import CryptoKit
import Foundation

/// Reads `.upstream-ref`, `patches/series`, and `engine/.git/karto-stamp` directly from Swift
/// without spawning Python, computing the exact same SHA-256 stamp key as `tools/engine.py`.
public enum EngineSyncState: Sendable, Equatable {
    case upToDate(pin: String, key: String, patchCount: Int)
    case missingEngine(pin: String)
    case missingStamp(pin: String)
    case pinMoved(expected: String, actual: String)
    case patchesChanged(pin: String, expectedKey: String, actualKey: String)
    case invalidRepository(reason: String)

    public var isReady: Bool {
        if case .upToDate = self { return true }
        return false
    }

    public var summary: String {
        switch self {
        case .upToDate(let pin, _, let count):
            return count == 0
                ? "引擎已同步（\(pin.prefix(12))）"
                : "引擎已同步（\(pin.prefix(12)) + \(count) 个补丁）"
        case .missingEngine(let pin):
            return "尚未拉取引擎（目标提交 \(pin.prefix(12))）"
        case .missingStamp:
            return "引擎目录缺少 Karto 同步标记，请执行 tools/engine.py sync"
        case .pinMoved(let expected, let actual):
            return "上游锁版本已变更（\(actual.prefix(12)) → \(expected.prefix(12))）"
        case .patchesChanged(_, let expectedKey, let actualKey):
            return "补丁队列已变更（\(actualKey.prefix(12)) → \(expectedKey.prefix(12))）"
        case .invalidRepository(let reason):
            return "仓库状态异常：\(reason)"
        }
    }
}

public enum EngineLayout {
    public static func readPin(repoRoot: URL) throws -> String {
        let pinURL = repoRoot.appendingPathComponent(BrandConfig.upstreamPinFilename, isDirectory: false)
        let raw = try String(contentsOf: pinURL, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
        guard raw.count == 40, raw.unicodeScalars.allSatisfy({
            ($0.value >= 0x30 && $0.value <= 0x39) || ($0.value >= 0x61 && $0.value <= 0x66)
        }) else {
            throw EngineLayoutError.invalidPin(raw)
        }
        return raw
    }

    public static func readSeries(repoRoot: URL) throws -> [String] {
        let seriesURL = repoRoot
            .appendingPathComponent("patches", isDirectory: true)
            .appendingPathComponent("series", isDirectory: false)
        guard FileManager.default.fileExists(atPath: seriesURL.path) else {
            return []
        }
        let text = try String(contentsOf: seriesURL, encoding: .utf8)
        return text
            .split(whereSeparator: \.isNewline)
            .compactMap { rawLine -> String? in
                let stripped = rawLine.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""
                let trimmed = stripped.trimmingCharacters(in: .whitespacesAndNewlines)
                return trimmed.isEmpty ? nil : trimmed
            }
    }

    /// Computes the exact SHA-256 stamp key mirrored by `tools/engine.py stamp-key`.
    public static func stampKey(repoRoot: URL) throws -> String {
        let pin = try readPin(repoRoot: repoRoot)
        let series = try readSeries(repoRoot: repoRoot)
        var hasher = SHA256()
        hasher.update(data: Data("pin \(pin)\n".utf8))
        let patchesDir = repoRoot.appendingPathComponent("patches", isDirectory: true)
        for rel in series {
            let patchURL = patchesDir.appendingPathComponent(rel, isDirectory: false)
            guard FileManager.default.fileExists(atPath: patchURL.path) else {
                throw EngineLayoutError.missingPatch(rel)
            }
            let normalized = normalizeLF(try Data(contentsOf: patchURL))
            let patchDigest = sha256Hex(normalized)
            hasher.update(data: Data("patch \(rel)\n\(patchDigest)\n".utf8))
        }
        return hexString(hasher.finalize())
    }

    public static func readStamp(repoRoot: URL) -> [String: String]? {
        let stampURL = repoRoot
            .appendingPathComponent(BrandConfig.engineDirectoryName, isDirectory: true)
            .appendingPathComponent(".git", isDirectory: true)
            .appendingPathComponent(BrandConfig.engineStampFilename, isDirectory: false)
        guard let text = try? String(contentsOf: stampURL, encoding: .utf8) else {
            return nil
        }
        var parsed: [String: String] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: " ", maxSplits: 1)
            if parts.count == 2 {
                parsed[String(parts[0])] = String(parts[1])
            }
        }
        return parsed
    }

    public static func inspect(repoRoot: URL) -> EngineSyncState {
        let pin: String
        let series: [String]
        let expectedKey: String
        do {
            pin = try readPin(repoRoot: repoRoot)
            series = try readSeries(repoRoot: repoRoot)
            expectedKey = try stampKey(repoRoot: repoRoot)
        } catch {
            return .invalidRepository(reason: error.localizedDescription)
        }

        let engineGit = repoRoot
            .appendingPathComponent(BrandConfig.engineDirectoryName, isDirectory: true)
            .appendingPathComponent(".git", isDirectory: true)
        guard FileManager.default.fileExists(atPath: engineGit.path) else {
            return .missingEngine(pin: pin)
        }
        guard let stamp = readStamp(repoRoot: repoRoot), !stamp.isEmpty else {
            return .missingStamp(pin: pin)
        }
        let actualPin = stamp["pin"] ?? ""
        let actualKey = stamp["key"] ?? ""
        if actualPin != pin {
            return .pinMoved(expected: pin, actual: actualPin)
        }
        if actualKey != expectedKey {
            return .patchesChanged(pin: pin, expectedKey: expectedKey, actualKey: actualKey)
        }
        return .upToDate(pin: pin, key: expectedKey, patchCount: series.count)
    }

    private static func normalizeLF(_ data: Data) -> Data {
        var out = Data()
        out.reserveCapacity(data.count)
        var idx = data.startIndex
        while idx < data.endIndex {
            let next = data.index(after: idx)
            if data[idx] == 0x0D, next < data.endIndex, data[next] == 0x0A {
                out.append(0x0A)
                idx = data.index(after: next)
            } else {
                out.append(data[idx])
                idx = next
            }
        }
        return out
    }

    private static func sha256Hex(_ data: Data) -> String {
        hexString(SHA256.hash(data: data))
    }

    private static func hexString(_ digest: SHA256Digest) -> String {
        digest.map { String(format: "%02x", $0) }.joined()
    }
}

public enum EngineLayoutError: Error, LocalizedError, Equatable, Sendable {
    case invalidPin(String)
    case missingPatch(String)

    public var errorDescription: String? {
        switch self {
        case .invalidPin(let raw):
            return "Invalid .upstream-ref commit SHA: '\(raw)'."
        case .missingPatch(let rel):
            return "Patch listed in patches/series is missing: 'patches/\(rel)'."
        }
    }
}
