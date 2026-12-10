// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Karto Contributors

import AppKit
import KartoCore
import CoreGraphics
import Foundation
import SwiftUI

/// Resolves `Karto_KartoLauncher.bundle` safely across packaged macOS `.app` bundles
/// (`Contents/Resources/`), `swift run` builds, and `swift test` bundles without triggering
/// SwiftPM's hardcoded build-path `fatalError` when running from a relocatable `.app`.
public enum KartoLauncherResources {
    private final class BundleToken {}
    public static let bundleName = "Karto_KartoLauncher.bundle"

    public static let bundle: Bundle = {
        var candidates: [URL] = []
        if let resourceURL = Bundle.main.resourceURL {
            candidates.append(resourceURL)
        }
        candidates.append(Bundle.main.bundleURL)
        if let execDir = Bundle.main.executableURL?.deletingLastPathComponent() {
            candidates.append(execDir)
        }
        let classBundle = Bundle(for: BundleToken.self)
        if let classResURL = classBundle.resourceURL {
            candidates.append(classResURL)
        }
        candidates.append(classBundle.bundleURL)
        candidates.append(classBundle.bundleURL.deletingLastPathComponent())

        if let found = resolveResourceBundle(searchRoots: candidates) {
            return found
        }
        return Bundle.module
    }()

    public static func resolveResourceBundle(searchRoots: [URL]) -> Bundle? {
        for root in searchRoots {
            let candidate = root.appendingPathComponent(bundleName, isDirectory: true)
            if let loaded = Bundle(url: candidate) {
                return loaded
            }
        }
        return nil
    }
}

/// Loads Karto's bundled visual identity assets (`KartoLogo.png` & `KartoDockIcon.png`).
public enum KartoBrandAssets {
    public static var topBarLogoImage: NSImage? {
        loadBundledImage(named: "KartoLogo")
    }

    public static var dockIconImage: NSImage? {
        loadBundledImage(named: "KartoDockIcon") ?? topBarLogoImage
    }

    private static func loadBundledImage(named resource: String) -> NSImage? {
        let bundle = KartoLauncherResources.bundle
        let url = bundle.url(forResource: resource, withExtension: "png", subdirectory: "Brand")
            ?? bundle.url(forResource: resource, withExtension: "png")
        guard let url else { return nil }
        return NSImage(contentsOf: url)
    }
}

/// Main-actor decoded `NSImage` cache for cached game covers and widescreen hero banners.
/// Detects uniform top/bottom matte strips via raw RGBA scanline variance so widescreen
/// eShop banners fill the window edge to edge cleanly.
@MainActor
public enum KartoArtworkImageCache {
    private static let coverCache: NSCache<NSURL, NSImage> = {
        let cache = NSCache<NSURL, NSImage>()
        cache.countLimit = 64
        return cache
    }()

    private static let heroCache: NSCache<NSURL, NSImage> = {
        let cache = NSCache<NSURL, NSImage>()
        cache.countLimit = 32
        return cache
    }()

    public static func image(at url: URL?) -> NSImage? {
        guard let url else { return nil }
        let key = url as NSURL
        if let cached = coverCache.object(forKey: key) {
            return cached
        }
        guard let decoded = NSImage(contentsOf: url),
              decoded.size.width > 0,
              decoded.size.height > 0 else {
            return nil
        }
        coverCache.setObject(decoded, forKey: key)
        return decoded
    }

    public static func heroImage(at url: URL?) -> NSImage? {
        guard let url else { return nil }
        let key = url as NSURL
        if let cached = heroCache.object(forKey: key) {
            return cached
        }
        guard let source = image(at: url) else { return nil }
        let prepared = cropUniformHorizontalBorders(from: source)
        heroCache.setObject(prepared, forKey: key)
        return prepared
    }

    /// Scans horizontal rows on a downsampled RGBA bitmap to remove uniform top/bottom
    /// letterbox bars without mutating full-bleed key art.
    private static func cropUniformHorizontalBorders(from image: NSImage) -> NSImage {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return image
        }
        let width = cgImage.width
        let height = cgImage.height
        guard width >= 96, height >= 96 else { return image }

        let probeW = min(width, 160)
        let probeH = height
        let bytesPerRow = probeW * 4
        var buffer = [UInt8](repeating: 0, count: bytesPerRow * probeH)

        guard let context = CGContext(
            data: &buffer,
            width: probeW,
            height: probeH,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return image
        }
        context.interpolationQuality = .low
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: probeW, height: probeH))

        func isFlatNeutralRow(_ row: Int) -> Bool {
            let rowOffset = row * bytesPerRow
            var minR: UInt8 = 255, maxR: UInt8 = 0
            var minG: UInt8 = 255, maxG: UInt8 = 0
            var minB: UInt8 = 255, maxB: UInt8 = 0
            let step = max(1, probeW / 20)
            var x = step
            while x < probeW - step {
                let i = rowOffset + x * 4
                let r = buffer[i], g = buffer[i + 1], b = buffer[i + 2]
                // Reject colorful rows; matte bars are near-neutral gray/black/white
                let spread = max(r, max(g, b)) - min(r, min(g, b))
                if spread > 10 { return false }
                minR = min(minR, r); maxR = max(maxR, r)
                minG = min(minG, g); maxG = max(maxG, g)
                minB = min(minB, b); maxB = max(maxB, b)
                if (maxR - minR) > 10 || (maxG - minG) > 10 || (maxB - minB) > 10 {
                    return false
                }
                x += step
            }
            return true
        }

        let maxInset = Int(Double(height) * 0.16)
        var topInset = 0
        while topInset < maxInset && isFlatNeutralRow(topInset) {
            topInset += 1
        }
        var bottomInset = 0
        while bottomInset < maxInset && isFlatNeutralRow(height - 1 - bottomInset) {
            bottomInset += 1
        }

        let remainingH = height - topInset - bottomInset
        guard (topInset >= 6 || bottomInset >= 6),
              remainingH > height / 2,
              let cropped = cgImage.cropping(to: CGRect(x: 0, y: topInset, width: width, height: remainingH)) else {
            return image
        }
        return NSImage(cgImage: cropped, size: NSSize(width: width, height: remainingH))
    }
}

/// Square game cover tile thumbnail with smooth continuous corners and deterministic gradient fallback.
public struct GameCoverArtView: View {
    public let titleID: String
    public let coverURL: URL?
    public let bannerURL: URL?
    public let cornerRadius: CGFloat

    public init(titleID: String, coverURL: URL?, bannerURL: URL?, cornerRadius: CGFloat) {
        self.titleID = titleID
        self.coverURL = coverURL
        self.bannerURL = bannerURL
        self.cornerRadius = cornerRadius
    }

    public var hasArtwork: Bool {
        KartoArtworkImageCache.image(at: coverURL) != nil
            || KartoArtworkImageCache.image(at: bannerURL) != nil
    }

    public var body: some View {
        let palette = KartoCoverPalette.forTitleID(titleID)
        let artwork = KartoArtworkImageCache.image(at: coverURL)
            ?? KartoArtworkImageCache.heroImage(at: bannerURL)

        ZStack {
            LinearGradient(
                colors: [palette.leadingColor, palette.trailingColor],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            if let artwork {
                GeometryReader { proxy in
                    Image(nsImage: artwork)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fill)
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .clipped()
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}
