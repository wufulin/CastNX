// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 S2Arm contributors
//
// Modified for CastNX (2026):
//   - Adapted from S2Arm's `Typography.swift` to load the bundled SIL OFL 1.1
//     `Manrope-Variable.ttf` resource via `Bundle.module` instead of a base64 Swift blob.
//   - Bound progress bar and type helpers to CastNX's `DesignTokens` / `CastNXTheme`.

import CastNXCore
import CoreText
import Foundation
import SwiftUI

/// Loads the bundled Manrope variable font (`wght` axis 200–800) with CoreText caching,
/// falling back cleanly to the macOS system font when the resource is unavailable.
public enum CastNXTypography {
    private static nonisolated(unsafe) let manropeDescriptor: CTFontDescriptor? = loadBundledManrope()

    public static var isBundledManropeLoaded: Bool {
        manropeDescriptor != nil
    }

    private static func loadBundledManrope() -> CTFontDescriptor? {
        let resourceName = (DesignTokens.Typography.bundledVariableFont as NSString).deletingPathExtension
        let resourceExt = (DesignTokens.Typography.bundledVariableFont as NSString).pathExtension
        guard let url = Bundle.module.url(forResource: resourceName, withExtension: resourceExt)
                ?? Bundle.module.url(forResource: resourceName, withExtension: resourceExt, subdirectory: "Fonts"),
              let data = try? Data(contentsOf: url) else {
            return nil
        }
        return CTFontManagerCreateFontDescriptorFromData(data as CFData)
    }

    private static func weightAxisValue(_ weight: Font.Weight) -> CGFloat {
        switch weight {
        case .ultraLight: return 200
        case .thin, .light: return 300
        case .medium: return 500
        case .semibold: return 600
        case .bold: return 700
        case .heavy, .black: return 800
        default: return 400
        }
    }

    private struct FaceKey: Hashable {
        let sizeTenths: Int
        let weightValue: Int
    }

    private struct CachedFace {
        let ctFont: CTFont?
        let font: Font
    }

    private static let lock = NSLock()
    private static nonisolated(unsafe) var cache: [FaceKey: CachedFace] = [:]

    private static func face(size: CGFloat, weight: Font.Weight) -> CachedFace {
        let axis = weightAxisValue(weight)
        let key = FaceKey(sizeTenths: Int((size * 10).rounded()), weightValue: Int(axis))
        lock.lock()
        defer { lock.unlock() }
        if let hit = cache[key] {
            return hit
        }
        let ct: CTFont?
        if let base = manropeDescriptor {
            let variation = CTFontDescriptorCreateCopyWithAttributes(
                base,
                [kCTFontVariationAttribute: [0x7767_6874: axis]] as CFDictionary
            )
            ct = CTFontCreateWithFontDescriptor(variation, size, nil)
        } else {
            ct = nil
        }
        let built = CachedFace(ctFont: ct, font: ct.map { Font($0) } ?? .system(size: size, weight: weight))
        cache[key] = built
        return built
    }

    public static func font(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        face(size: size, weight: weight).font
    }

    public static func ctFont(size: CGFloat, weight: Font.Weight = .regular) -> CTFont? {
        face(size: size, weight: weight).ctFont
    }
}

public extension Font {
    /// Manrope interface typeface (bundled SIL OFL 1.1 variable font with PingFang SC CJK fallback).
    static func manrope(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        CastNXTypography.font(size: size, weight: weight)
    }

    /// Monospaced face for TitleIDs, file paths, and build logs.
    static func castMono(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
}

/// Determinate or indeterminate calm barber-pole progress bar adapted from S2Arm's `LauncherProgressBar`.
public struct CastNXProgressBar: View {
    public var value: Double?
    public var height: CGFloat
    public var isFailed: Bool

    public init(value: Double?, height: CGFloat = 6, isFailed: Bool = false) {
        self.value = value
        self.height = height
        self.isFailed = isFailed
    }

    public var body: some View {
        ZStack(alignment: .leading) {
            Capsule().fill(Color.white.opacity(0.08))
            if let value {
                GeometryReader { proxy in
                    let clamped = min(max(value, 0), 1)
                    let width = clamped > 0 ? max(height, proxy.size.width * clamped) : 0
                    Capsule()
                        .fill(barFill)
                        .frame(width: width)
                        .animation(.easeOut(duration: 0.28), value: clamped)
                }
            } else {
                Capsule().fill(CastNXTheme.platformMac.opacity(0.16))
                TimelineView(.animation) { context in
                    Canvas { canvas, size in
                        let period: CGFloat = 24
                        let stripe: CGFloat = 10
                        let phase = CGFloat(
                            context.date.timeIntervalSinceReferenceDate
                                .truncatingRemainder(dividingBy: 1.2) / 1.2
                        ) * period
                        var x = -period + phase
                        while x < size.width + period {
                            var path = Path()
                            path.move(to: CGPoint(x: x, y: size.height))
                            path.addLine(to: CGPoint(x: x + size.height, y: 0))
                            path.addLine(to: CGPoint(x: x + size.height + stripe, y: 0))
                            path.addLine(to: CGPoint(x: x + stripe, y: size.height))
                            path.closeSubpath()
                            canvas.fill(path, with: .color(CastNXTheme.platformMac.opacity(0.45)))
                            x += period
                        }
                    }
                }
            }
        }
        .frame(height: height)
        .clipShape(Capsule())
        .accessibilityElement()
        .accessibilityValue(value.map { "\(Int(($0 * 100).rounded()))%" } ?? "进行中")
    }

    private var barFill: AnyShapeStyle {
        if isFailed {
            return AnyShapeStyle(CastNXTheme.stateError)
        }
        return AnyShapeStyle(
            LinearGradient(
                colors: [CastNXTheme.platformMac, CastNXTheme.platformAndroid],
                startPoint: .leading,
                endPoint: .trailing
            )
        )
    }
}
