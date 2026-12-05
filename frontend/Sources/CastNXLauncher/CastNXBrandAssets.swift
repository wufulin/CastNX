// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 S2Arm contributors
//
// Modified for CastNX (2026):
//   - Adapted `trimBannerLetterbox` image-cache helper from S2Arm's `HomeBackdrop.swift`
//     and added CastNX bundled brand mark (`CastNXLogo.png`) and Dock icon (`CastNXDockIcon.png`) loaders.

import AppKit
import Foundation
import SwiftUI

/// Loads CastNX's bundled brand logo (top bar / About) and macOS Dock icon from `CastNXLauncher` resources.
public enum CastNXBrandAssets {
    public static var topBarLogoImage: NSImage? {
        loadBundledPNG(named: "CastNXLogo")
    }

    public static var dockIconImage: NSImage? {
        loadBundledPNG(named: "CastNXDockIcon") ?? topBarLogoImage
    }

    private static func loadBundledPNG(named name: String) -> NSImage? {
        guard let url = Bundle.module.url(forResource: name, withExtension: "png")
                ?? Bundle.module.url(forResource: name, withExtension: "png", subdirectory: "Brand") else {
            return nil
        }
        return NSImage(contentsOf: url)
    }
}

/// In-memory decoded `NSImage` cache + banner letterbox trimmer for instant game switching.
public enum CastNXArtworkImageCache {
    private static nonisolated(unsafe) let rawCache: NSCache<NSURL, NSImage> = {
        let c = NSCache<NSURL, NSImage>()
        c.countLimit = 64
        return c
    }()

    private static nonisolated(unsafe) let trimmedBannerCache: NSCache<NSURL, NSImage> = {
        let c = NSCache<NSURL, NSImage>()
        c.countLimit = 32
        return c
    }()

    public static func image(at url: URL?) -> NSImage? {
        guard let url else { return nil }
        let key = url as NSURL
        if let hit = rawCache.object(forKey: key) {
            return hit
        }
        guard let loaded = NSImage(contentsOf: url), loaded.size.width > 0, loaded.size.height > 0 else {
            return nil
        }
        rawCache.setObject(loaded, forKey: key)
        return loaded
    }

    /// Trims uniform monochrome bottom/top letterbox bars (e.g. eShop 1920x1080 banners with gray edge strips)
    /// so widescreen hero artwork truly fills the window edge to edge.
    public static func trimmedBannerImage(at url: URL?) -> NSImage? {
        guard let url else { return nil }
        let key = url as NSURL
        if let hit = trimmedBannerCache.object(forKey: key) {
            return hit
        }
        guard let base = image(at: url) else { return nil }
        let trimmed = trimLetterbox(base)
        trimmedBannerCache.setObject(trimmed, forKey: key)
        return trimmed
    }

    private static func trimLetterbox(_ image: NSImage) -> NSImage {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return image }
        let w = cg.width, h = cg.height
        guard w >= 64, h >= 64 else { return image }
        let rep = NSBitmapImageRep(cgImage: cg)
        let maxTrim = Int(Double(h) * 0.18)
        let xs = [w / 8, w / 4, w / 2, (w * 3) / 4, (w * 7) / 8]

        func isMonochromeRow(_ y: Int) -> Bool {
            var r0: CGFloat = 0, g0: CGFloat = 0, b0: CGFloat = 0
            for (idx, x) in xs.enumerated() {
                guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { return false }
                let r = c.redComponent, g = c.greenComponent, b = c.blueComponent
                if abs(r - g) > 0.03 || abs(g - b) > 0.03 { return false }
                if idx == 0 {
                    r0 = r; g0 = g; b0 = b
                } else if abs(r - r0) > 0.03 || abs(g - g0) > 0.03 || abs(b - b0) > 0.03 {
                    return false
                }
            }
            return true
        }

        var trimBottom = 0
        for y in stride(from: h - 1, through: max(0, h - maxTrim), by: -1) {
            if isMonochromeRow(y) { trimBottom += 1 } else { break }
        }
        var trimTop = 0
        for y in 0..<maxTrim {
            if isMonochromeRow(y) { trimTop += 1 } else { break }
        }

        let newHeight = h - trimBottom - trimTop
        if (trimBottom > 4 || trimTop > 4), newHeight > h / 2,
           let cropped = cg.cropping(to: CGRect(x: 0, y: trimTop, width: w, height: newHeight)) {
            return NSImage(cgImage: cropped, size: NSSize(width: w, height: newHeight))
        }
        return image
    }
}

/// Reusable square cover artwork thumbnail with continuous superellipse clipping and graceful gradient fallback.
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
        CastNXArtworkImageCache.image(at: coverURL) != nil
            || CastNXArtworkImageCache.image(at: bannerURL) != nil
    }

    public var body: some View {
        let palette = CastNXGameArtPalette.palette(for: titleID)
        let resolvedImage = CastNXArtworkImageCache.image(at: coverURL)
            ?? CastNXArtworkImageCache.trimmedBannerImage(at: bannerURL)

        ZStack {
            LinearGradient(
                colors: palette.artGradientColors,
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            if let nsImage = resolvedImage {
                GeometryReader { proxy in
                    Image(nsImage: nsImage)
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
