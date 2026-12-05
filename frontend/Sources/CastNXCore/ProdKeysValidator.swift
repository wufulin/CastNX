import Foundation

/// Validation result for a user-supplied Switch 1 `prod.keys` file (never exposes key material).
public struct ProdKeysValidationResult: Equatable, Sendable {
    public let isValid: Bool
    public let keyCount: Int
    public let highestMasterKeyRevision: Int?
    public let summary: String
    public let failureReason: String?

    public init(
        isValid: Bool,
        keyCount: Int,
        highestMasterKeyRevision: Int?,
        summary: String,
        failureReason: String? = nil
    ) {
        self.isValid = isValid
        self.keyCount = keyCount
        self.highestMasterKeyRevision = highestMasterKeyRevision
        self.summary = summary
        self.failureReason = failureReason
    }
}

/// Validates Switch 1 `prod.keys` syntax and required core keys without logging or storing secrets.
public enum ProdKeysValidator {
    private static let requiredKeys: Set<String> = [
        "header_key",
        "master_key_00",
        "key_area_key_application_00",
    ]

    public static func validate(fileURL: URL) -> ProdKeysValidationResult {
        guard let text = try? String(contentsOf: fileURL, encoding: .utf8) else {
            return ProdKeysValidationResult(
                isValid: false,
                keyCount: 0,
                highestMasterKeyRevision: nil,
                summary: "无法读取文件",
                failureReason: "无法读取 prod.keys（文件不存在或不是 UTF-8 文本）"
            )
        }
        return validate(contents: text)
    }

    public static func validate(contents: String) -> ProdKeysValidationResult {
        var foundKeys = Set<String>()
        var highestMasterKey: Int?

        for rawLine in contents.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty || line.hasPrefix("#") || line.hasPrefix(";") { continue }
            let parts = line.split(separator: "=", maxSplits: 1)
            guard parts.count == 2 else { continue }
            let name = parts[0].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let val = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, val.count >= 16, val.count % 2 == 0,
                  val.unicodeScalars.allSatisfy(isHex) else {
                continue
            }
            foundKeys.insert(name)
            if name.hasPrefix("master_key_") {
                let suffix = String(name.dropFirst("master_key_".count))
                if let rev = Int(suffix, radix: 16) {
                    highestMasterKey = max(highestMasterKey ?? rev, rev)
                }
            }
        }

        let missing = requiredKeys.subtracting(foundKeys).sorted()
        if !missing.isEmpty {
            return ProdKeysValidationResult(
                isValid: false,
                keyCount: foundKeys.count,
                highestMasterKeyRevision: highestMasterKey,
                summary: "校验未通过",
                failureReason: "prod.keys 缺少必需项（\(missing.joined(separator: ", "))），请重新从自有 Switch 导出"
            )
        }

        let revLabel = highestMasterKey.map { String(format: "master_key_%02x", $0) } ?? "已包含基础密钥"
        return ProdKeysValidationResult(
            isValid: true,
            keyCount: foundKeys.count,
            highestMasterKeyRevision: highestMasterKey,
            summary: "已校验（\(foundKeys.count) 项 · 最高 \(revLabel)）"
        )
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
