import Foundation

/// Single source of truth for CastNX brand identifiers, bundle/package IDs, and engine pin metadata.
///
/// Mirrors `tools/brand_config.py`. All Swift targets must read identifiers from here instead of
/// hard-coding namespaces or data directory names.
public enum BrandConfig {
    public static let appName = "CastNX"
    public static let reverseDomain = "io.github.wufulin.castnx"

    public static let macLauncherBundleID = "\(reverseDomain).mac"
    public static let macGameBundlePrefix = "\(reverseDomain).macgame."
    public static let iosShellBundleID = "\(reverseDomain).shell"
    public static let iosGameBundlePrefix = "\(reverseDomain).iosgame."
    public static let androidLauncherPackage = "\(reverseDomain).android"
    public static let androidGamePackagePrefix = "\(reverseDomain).game.t"

    public static let dataDirectoryName = appName
    public static let iCloudSavesDirectoryName = "\(appName) Saves"
    public static let keystoreFilename = "castnx-user.p12"
    public static let keystoreAlias = "castnx"
    public static let keystoreDistinguishedName = "CN=CastNX User"

    public static let upstreamRepoURL = "https://github.com/enjoyerofslop/droidplay-core.git"
    public static let upstreamPinFilename = ".upstream-ref"
    public static let engineDirectoryName = "engine"
    public static let engineStampFilename = "castnx-stamp"

    /// Validates and normalizes a 16-character hexadecimal Switch Title ID to uppercase.
    public static func normalizeTitleID(_ raw: String) throws -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count == 16, trimmed.unicodeScalars.allSatisfy(isHexDigit) else {
            throw BrandError.invalidTitleID(raw)
        }
        return trimmed.uppercased()
    }

    public static func androidGamePackage(for titleID: String) throws -> String {
        let normalized = try normalizeTitleID(titleID)
        return androidGamePackagePrefix + normalized.lowercased()
    }

    public static func macGameBundleID(for titleID: String) throws -> String {
        let normalized = try normalizeTitleID(titleID)
        return macGameBundlePrefix + normalized.lowercased()
    }

    public static func iosGameBundleID(for titleID: String) throws -> String {
        let normalized = try normalizeTitleID(titleID)
        return iosGameBundlePrefix + normalized.lowercased()
    }

    private static func isHexDigit(_ scalar: UnicodeScalar) -> Bool {
        switch scalar.value {
        case 0x30...0x39, 0x41...0x46, 0x61...0x66:
            return true
        default:
            return false
        }
    }
}

public enum BrandError: Error, LocalizedError, Equatable, Sendable {
    case invalidTitleID(String)

    public var errorDescription: String? {
        switch self {
        case .invalidTitleID(let raw):
            return "Expected a 16-character hexadecimal Title ID, got '\(raw)'."
        }
    }
}
