// Adapted in part from LNPANDY/NX2Apple `BannerCache.swift` and `NintendoStoreBanner.swift` (MIT License;
// see THIRD_PARTY_LICENSES.md and NOTICE), retargeted to CastNX's isolated `library/covers/` cache.

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Local file URLs for a game's cached square cover art and 16:9 widescreen hero backdrop.
public struct GameArtworkFiles: Equatable, Sendable {
    public let coverURL: URL?
    public let bannerURL: URL?

    public init(coverURL: URL?, bannerURL: URL?) {
        self.coverURL = coverURL
        self.bannerURL = bannerURL
    }

    public var isComplete: Bool {
        coverURL != nil && bannerURL != nil
    }
}

public protocol ArtworkTransport: Sendable {
    func fetch(url: URL, userAgent: String?, timeout: TimeInterval) async -> (data: Data, statusCode: Int, finalURL: URL)?
}

public struct URLSessionArtworkTransport: ArtworkTransport {
    public init() {}

    public func fetch(url: URL, userAgent: String?, timeout: TimeInterval) async -> (data: Data, statusCode: Int, finalURL: URL)? {
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        if let ua = userAgent {
            req.setValue(ua, forHTTPHeaderField: "User-Agent")
        }
        req.setValue("en-US,en;q=0.9,zh-CN;q=0.8", forHTTPHeaderField: "Accept-Language")
        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            guard let http = response as? HTTPURLResponse else { return nil }
            let finalURL = http.url ?? url
            return (data, http.statusCode, finalURL)
        } catch {
            return nil
        }
    }
}

/// Fetches, validates, normalizes, and caches both 1:1 square covers (`<TID>-cover.jpg`) and
/// 16:9 widescreen backdrops (`<TID>-banner.jpg`) into CastNX's isolated `library/covers/` directory.
public struct ArtworkCache: Sendable {
    public static let browserUserAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"

    private static let allowedImageHosts: Set<String> = [
        "api.nlib.cc",
        "assets.nintendo.com",
        "img-eshop.cdn.nintendo.net",
        "www.nintendo.com",
        "store.nintendo.com.hk",
        "ec.nintendo.com",
    ]

    public let paths: CastNXPaths
    public let transport: any ArtworkTransport

    public init(paths: CastNXPaths = .resolved(), transport: any ArtworkTransport = URLSessionArtworkTransport()) {
        self.paths = paths
        self.transport = transport
    }

    /// Reads already-cached cover & banner paths from disk without network I/O.
    public func cachedFiles(for titleID: String, fileManager: FileManager = .default) -> GameArtworkFiles {
        guard let tid = try? BrandConfig.normalizeTitleID(titleID) else {
            return GameArtworkFiles(coverURL: nil, bannerURL: nil)
        }
        let cover = findCached(prefix: "\(tid)-cover", fileManager: fileManager)
            ?? findSeedIcon(for: tid, fileManager: fileManager)
        let banner = findCached(prefix: "\(tid)-banner", fileManager: fileManager)
        return GameArtworkFiles(coverURL: cover, bannerURL: banner)
    }

    /// Fetches missing cover and/or widescreen banner for `titleID`, persisting normalized JPEGs atomically.
    public func fetchMissingArtwork(for titleID: String, timeout: TimeInterval = 10) async -> GameArtworkFiles {
        guard let tid = try? BrandConfig.normalizeTitleID(titleID) else {
            return GameArtworkFiles(coverURL: nil, bannerURL: nil)
        }
        let fm = FileManager.default
        var coverURL = findCached(prefix: "\(tid)-cover", fileManager: fm)
            ?? findSeedIcon(for: tid, fileManager: fm)
        var bannerURL = findCached(prefix: "\(tid)-banner", fileManager: fm)

        // 1. Fetch 16:9 widescreen backdrop banner first (also acts as high-res square cover fallback for Switch 2).
        if bannerURL == nil {
            if let data = await fetchBannerImageData(for: tid, timeout: timeout),
               let saved = saveNormalizedJPEG(data, filename: "\(tid)-banner.jpg") {
                bannerURL = saved
            }
        }

        // 2. Fetch dedicated 1:1 official square cover icon (nlib 512 -> 256 -> default).
        if coverURL == nil {
            if let data = await fetchSquareIconData(for: tid, timeout: timeout),
               let saved = saveNormalizedJPEG(data, filename: "\(tid)-cover.jpg") {
                coverURL = saved
            } else if let bannerURL,
                      let bannerData = try? Data(contentsOf: bannerURL),
                      let croppedSquare = Self.centerSquareCropJPEG(from: bannerData),
                      let saved = saveNormalizedJPEG(croppedSquare, filename: "\(tid)-cover.jpg") {
                coverURL = saved
            }
        }

        return GameArtworkFiles(coverURL: coverURL, bannerURL: bannerURL)
    }

    private func fetchBannerImageData(for tid: String, timeout: TimeInterval) async -> Data? {
        // Priority 1: api.nlib.cc 1080p -> 720p (fast, reliable for Switch 1 titles)
        let nlibCandidates = [
            "https://api.nlib.cc/nx/\(tid)/banner/1080p",
            "https://api.nlib.cc/nx/\(tid)/banner/720p",
        ]
        for raw in nlibCandidates {
            if let url = URL(string: raw),
               let res = await transport.fetch(url: url, userAgent: nil, timeout: timeout),
               res.statusCode == 200,
               Self.isValidImageData(res.data) {
                return res.data
            }
        }

        // Priority 2: Official Nintendo regional store redirect (works for Switch 2 `0400...` & regional Switch 1)
        for region in ["US", "HK"] {
            guard let storeURL = URL(string: "https://ec.nintendo.com/apps/\(tid)/\(region)"),
                  let pageRes = await transport.fetch(url: storeURL, userAgent: Self.browserUserAgent, timeout: timeout),
                  pageRes.statusCode == 200,
                  let html = String(data: pageRes.data, encoding: .utf8),
                  let imageURL = Self.extractNintendoStoreBannerURL(from: html),
                  Self.isAllowedImageURL(imageURL),
                  let imgRes = await transport.fetch(url: imageURL, userAgent: Self.browserUserAgent, timeout: timeout),
                  imgRes.statusCode == 200,
                  Self.isValidImageData(imgRes.data) else {
                continue
            }
            return imgRes.data
        }
        return nil
    }

    private func fetchSquareIconData(for tid: String, timeout: TimeInterval) async -> Data? {
        let iconCandidates = [
            "https://api.nlib.cc/nx/\(tid)/icon/512",
            "https://api.nlib.cc/nx/\(tid)/icon/256",
            "https://api.nlib.cc/nx/\(tid)/icon",
        ]
        for raw in iconCandidates {
            if let url = URL(string: raw),
               let res = await transport.fetch(url: url, userAgent: nil, timeout: timeout),
               res.statusCode == 200,
               Self.isValidImageData(res.data) {
                return res.data
            }
        }
        return nil
    }

    private func findCached(prefix: String, fileManager: FileManager) -> URL? {
        for ext in ["jpg", "png", "jpeg", "webp"] {
            let candidate = paths.coversDirectory.appendingPathComponent("\(prefix).\(ext)", isDirectory: false)
            if fileManager.fileExists(atPath: candidate.path) {
                return candidate
            }
        }
        return nil
    }

    private func findSeedIcon(for tid: String, fileManager: FileManager) -> URL? {
        guard let seedDir = try? paths.buildSeedDirectory(for: tid) else { return nil }
        for name in ["icon.jpg", "icon.png", "icon_AmericanEnglish.dat"] {
            let candidate = seedDir.appendingPathComponent(name, isDirectory: false)
            if fileManager.fileExists(atPath: candidate.path) {
                return candidate
            }
        }
        return nil
    }

    private func saveNormalizedJPEG(_ data: Data, filename: String) -> URL? {
        guard let normalized = Self.normalizedJPEGData(data) else { return nil }
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: paths.coversDirectory, withIntermediateDirectories: true)
            let dest = paths.coversDirectory.appendingPathComponent(filename, isDirectory: false)
            try normalized.write(to: dest, options: [.atomic])
            return dest
        } catch {
            return nil
        }
    }

    // MARK: - Parsing, Validation & Image Processing

    public static func isAllowedImageURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased() else {
            return false
        }
        return allowedImageHosts.contains(host) || host.hasSuffix(".nintendo.com") || host.hasSuffix(".nintendo.net")
    }

    /// Extracts official 16:9 key art URL from a Nintendo regional store HTML page (`__NEXT_DATA__`, asset regex, or `og:image`).
    public static func extractNintendoStoreBannerURL(from html: String) -> URL? {
        // 1. Direct assets.nintendo.com hero artwork URL (prefer clean w_1200 / f_jpg rendition without white letterbox)
        let patterns = [
            #"https://assets\.nintendo\.com/image/upload/[^"'\s<>]*/store/software/switch2?/[0-9]+/[0-9a-f]{32,}"#,
            #"<meta[^>]+property=["']og:image["'][^>]+content=["'](https://[^"']+)["']"#,
            #"<meta[^>]+content=["'](https://[^"']+)["'][^>]+property=["']og:image["']"#,
        ]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { continue }
            let ns = html as NSString
            let matches = regex.matches(in: html, range: NSRange(location: 0, length: ns.length))
            for match in matches {
                let range = match.numberOfRanges > 1 && match.range(at: 1).location != NSNotFound ? match.range(at: 1) : match.range
                let raw = ns.substring(with: range)
                if raw.contains("b_white") || raw.contains("c_lpad") { continue }
                if let url = URL(string: raw), isAllowedImageURL(url) {
                    return url
                }
            }
            // Fallback: accept first match even with padding if no unpadded match was found
            if let first = matches.first {
                let range = first.numberOfRanges > 1 && first.range(at: 1).location != NSNotFound ? first.range(at: 1) : first.range
                let raw = ns.substring(with: range)
                if let url = URL(string: raw), isAllowedImageURL(url) {
                    return url
                }
            }
        }
        return nil
    }

    public static func imagePixelSize(_ data: Data, maxBytes: Int = 16 * 1024 * 1024) -> (width: Int, height: Int)? {
        guard data.count >= 12, data.count <= maxBytes else { return nil }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetCount(source) > 0,
              let cg = CGImageSourceCreateImageAtIndex(source, 0, nil),
              cg.width > 0, cg.height > 0 else {
            return nil
        }
        return (cg.width, cg.height)
    }

    public static func isValidImageData(_ data: Data) -> Bool {
        imagePixelSize(data) != nil
    }

    public static func normalizedJPEGData(_ data: Data, quality: CGFloat = 0.92) -> Data? {
        guard imagePixelSize(data) != nil else { return nil }
        let bytes = [UInt8](data.prefix(3))
        if bytes.count == 3 && bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF {
            return data
        }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let cg = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return nil
        }
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(dest, cg, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(dest), out.length > 0 else { return nil }
        return out as Data
    }

    /// Synthesizes a clean 1:1 center-cropped cover JPEG from a 16:9 banner when no dedicated square icon exists (e.g. Switch 2).
    public static func centerSquareCropJPEG(from data: Data, targetSize: Int = 512) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let cg = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return nil
        }
        let side = min(cg.width, cg.height)
        guard side >= 64 else { return nil }
        let rect = CGRect(x: (cg.width - side) / 2, y: (cg.height - side) / 2, width: side, height: side)
        guard let cropped = cg.cropping(to: rect) else { return nil }

        let outSide = min(side, targetSize)
        guard let ctx = CGContext(
            data: nil, width: outSide, height: outSide,
            bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(cropped, in: CGRect(x: 0, y: 0, width: outSide, height: outSide))
        guard let scaled = ctx.makeImage() else { return nil }

        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(dest, scaled, [kCGImageDestinationLossyCompressionQuality: 0.92] as CFDictionary)
        guard CGImageDestinationFinalize(dest), out.length > 0 else { return nil }
        return out as Data
    }
}
