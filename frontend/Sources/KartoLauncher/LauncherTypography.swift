// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Karto Contributors

import KartoCore
import CoreText
import Foundation
import os
import SwiftUI

/// Loads and caches the bundled SIL OFL 1.1 `Manrope-Variable.ttf` font via CoreText
/// with variable weight (`wght` 200–800) support and system PingFang SC CJK fallback.
public enum KartoTypography {
    private struct CacheKey: Hashable, Sendable {
        let deciPoints: Int
        let weightAxis: Int
    }

    private struct ImmutableDescriptor: @unchecked Sendable {
        let value: CTFontDescriptor
    }

    private struct ImmutableFont: @unchecked Sendable {
        let value: CTFont
    }

    private struct FontStore: Sendable {
        var faces: [CacheKey: ImmutableFont] = [:]
    }

    private static let baseDescriptor: ImmutableDescriptor? = resolveBundledDescriptor().map(ImmutableDescriptor.init)
    private static let lock = OSAllocatedUnfairLock(initialState: FontStore())

    public static var isBundledManropeLoaded: Bool {
        baseDescriptor != nil
    }

    public static func ctFont(size: CGFloat, weight: Font.Weight = .regular) -> CTFont? {
        guard let descriptor = baseDescriptor else { return nil }
        let axis = mappedWeightAxis(weight)
        let key = CacheKey(deciPoints: Int((size * 10).rounded()), weightAxis: axis)

        let boxed: ImmutableFont = lock.withLock { store in
            if let cached = store.faces[key] {
                return cached
            }
            // OpenType 'wght' axis tag = 0x77676874
            let variationAttrs: CFDictionary = [
                kCTFontVariationAttribute: [0x7767_6874: CGFloat(axis)],
            ] as CFDictionary
            let varied = CTFontDescriptorCreateCopyWithAttributes(descriptor.value, variationAttrs)
            let created = ImmutableFont(value: CTFontCreateWithFontDescriptor(varied, size, nil))
            store.faces[key] = created
            return created
        }
        return boxed.value
    }

    public static func font(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        if let resolved = ctFont(size: size, weight: weight) {
            return Font(resolved)
        }
        return .system(size: size, weight: weight)
    }

    private static func resolveBundledDescriptor() -> CTFontDescriptor? {
        let file = DesignTokens.Typography.bundledVariableFont as NSString
        let name = file.deletingPathExtension
        let ext = file.pathExtension
        let bundle = KartoLauncherResources.bundle
        guard let url = bundle.url(forResource: name, withExtension: ext, subdirectory: "Fonts")
                ?? bundle.url(forResource: name, withExtension: ext) else {
            return nil
        }
        guard let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor],
              let primary = descriptors.first else {
            return nil
        }
        return primary
    }

    private static func mappedWeightAxis(_ weight: Font.Weight) -> Int {
        switch weight {
        case .ultraLight: return 200
        case .thin, .light: return 300
        case .regular: return 400
        case .medium: return 500
        case .semibold: return 600
        case .bold: return 700
        case .heavy, .black: return 800
        default: return 400
        }
    }
}

public extension Font {
    /// Bundled Manrope variable UI font with tabular-friendly numerals and CJK fallback.
    static func manrope(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        KartoTypography.font(size: size, weight: weight)
    }

    /// Monospaced system font for TitleIDs, file paths, checksums, and build logs.
    static func castMono(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
}

/// Determinate or indeterminate Karto progress bar using a smooth platform-gradient fill
/// or luminous sliding sweep capsule.
public struct KartoProgressBar: View {
    public var value: Double?
    public var height: CGFloat
    public var isFailed: Bool

    public init(value: Double?, height: CGFloat = 6, isFailed: Bool = false) {
        self.value = value
        self.height = height
        self.isFailed = isFailed
    }

    public var body: some View {
        GeometryReader { proxy in
            let totalWidth = max(proxy.size.width, 1)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.white.opacity(0.08))

                if let value {
                    let fraction = min(max(value, 0), 1)
                    let fillWidth = fraction > 0 ? max(height, totalWidth * fraction) : 0
                    Capsule()
                        .fill(activeFill)
                        .frame(width: fillWidth)
                        .animation(.easeOut(duration: 0.24), value: fraction)
                } else {
                    IndeterminateSweepCapsule(trackWidth: totalWidth, accent: KartoTheme.platformMac)
                }
            }
        }
        .frame(height: height)
        .clipShape(Capsule())
        .accessibilityElement()
        .accessibilityValue(value.map { "\(Int(($0 * 100).rounded()))%" } ?? "进行中")
    }

    private var activeFill: AnyShapeStyle {
        if isFailed {
            return AnyShapeStyle(KartoTheme.stateError)
        }
        return AnyShapeStyle(
            LinearGradient(
                colors: [KartoTheme.platformMac, KartoTheme.platformAndroid],
                startPoint: .leading,
                endPoint: .trailing
            )
        )
    }
}

private struct IndeterminateSweepCapsule: View {
    let trackWidth: CGFloat
    let accent: Color

    var body: some View {
        TimelineView(.animation) { context in
            let cycle = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.5) / 1.5
            let pillWidth = max(48, trackWidth * 0.28)
            let travel = trackWidth + pillWidth
            let offsetX = (CGFloat(cycle) * travel) - pillWidth

            Capsule()
                .fill(
                    LinearGradient(
                        colors: [accent.opacity(0.05), accent.opacity(0.68), accent.opacity(0.05)],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .frame(width: pillWidth)
                .offset(x: offsetX)
        }
    }
}
