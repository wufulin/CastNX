import Foundation

/// Chinese full-pinyin + polyphone + English + TitleID search matcher (Foundation-only).
///
/// Matches `docs/02-ui-ux-design-spec.md` §4.1: supports Chinese name, English name, full pinyin
/// (including common polyphones such as `saierda` / `seerda`), and TitleID. Initials-only
/// pinyin search is intentionally out of MVP scope per D-005.
public enum PinyinSearch {
    /// Common game-title polyphone variants mapped onto alternative full-pinyin readings.
    private static let polyphoneSubstitutions: [(character: Character, alternates: [String])] = [
        ("塞", ["sai", "se"]),
        ("传", ["chuan", "zhuan"]),
        ("长", ["chang", "zhang"]),
        ("重", ["zhong", "chong"]),
        ("乐", ["le", "yue"]),
        ("行", ["xing", "hang"]),
        ("奇", ["qi", "ji"]),
        ("藏", ["cang", "zang"]),
        ("弹", ["dan", "tan"]),
    ]

    /// Converts a string containing Han characters into normalized lowercase ASCII full-pinyin tokens
    /// with whitespace and punctuation removed.
    public static func fullPinyinVariants(for text: String) -> [String] {
        let base = toPlainLatin(text)
        var results: [String] = [base]

        // Generate bounded alternate variants for common polyphones appearing in the title.
        let matchingRules = polyphoneSubstitutions.filter { text.contains($0.character) }
        if !matchingRules.isEmpty {
            var expandedTexts: [String] = [text]
            for rule in matchingRules.prefix(3) {
                var next: [String] = []
                for variant in expandedTexts {
                    for alt in rule.alternates {
                        next.append(variant.replacingOccurrences(of: String(rule.character), with: " \(alt) "))
                    }
                }
                expandedTexts = next
            }
            for variant in expandedTexts {
                let normalized = toPlainLatin(variant)
                if !normalized.isEmpty && !results.contains(normalized) {
                    results.append(normalized)
                }
            }
        }
        return results
    }

    /// Returns true if `query` matches any of the candidate titles, TitleID, or full-pinyin variants.
    public static func matches(
        query: String,
        title: String,
        englishTitle: String? = nil,
        titleID: String
    ) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }

        if title.localizedCaseInsensitiveContains(trimmed) { return true }
        if let en = englishTitle, !en.isEmpty, en.localizedCaseInsensitiveContains(trimmed) { return true }
        if titleID.localizedCaseInsensitiveContains(trimmed) { return true }

        let compactQuery = compactASCII(trimmed)
        guard !compactQuery.isEmpty else { return false }

        for variant in fullPinyinVariants(for: title) where variant.contains(compactQuery) {
            return true
        }
        if let en = englishTitle, !en.isEmpty, compactASCII(en).contains(compactQuery) {
            return true
        }
        return false
    }

    private static func toPlainLatin(_ text: String) -> String {
        let mutable = NSMutableString(string: text) as CFMutableString
        CFStringTransform(mutable, nil, kCFStringTransformToLatin, false)
        CFStringTransform(mutable, nil, kCFStringTransformStripDiacritics, false)
        return compactASCII(mutable as String)
    }

    private static func compactASCII(_ text: String) -> String {
        var out = ""
        out.reserveCapacity(text.count)
        for scalar in text.lowercased().unicodeScalars {
            if (scalar.value >= 0x30 && scalar.value <= 0x39) || (scalar.value >= 0x61 && scalar.value <= 0x7A) {
                out.unicodeScalars.append(scalar)
            }
        }
        return out
    }
}
