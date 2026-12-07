// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 S2Arm contributors
//
// Modified for CastNX (2026):
//   - Adapted from S2Arm's `LauncherTheme.swift` and `LauncherStyles.swift` to drive all colors,
//     spacing, radii, and window metrics from CastNX's generated `DesignTokens` (`design/tokens.json`).
//   - Added CastNX warm-titanium primary button, glass secondary button, pill, and platform accents.

import CastNXCore
import SwiftUI

public extension TokenRGBA {
    var swiftUIColor: Color {
        Color(.sRGB, red: red, green: green, blue: blue, opacity: alpha)
    }
}

public enum CastNXCopy {
    /// UI descriptions omit trailing full stops; log lines and data strings keep original bytes.
    public static func note(_ text: String) -> String {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasSuffix("。") || (value.hasSuffix(".") && !value.hasSuffix("...")) {
            return String(value.dropLast())
        }
        return value
    }
}

/// CastNX design system backed by `design/tokens.json` (`DesignTokens`).
public enum CastNXTheme {
    // MARK: - Colors
    public static let canvas = DesignTokens.Colors.canvas.swiftUIColor
    public static let surface = DesignTokens.Colors.surface.swiftUIColor
    public static let surfaceHover = DesignTokens.Colors.surfaceHover.swiftUIColor
    public static let surfaceSelected = DesignTokens.Colors.surfaceSelected.swiftUIColor
    public static let surfaceElevated = surfaceSelected
    public static let surfacePopover = DesignTokens.Colors.surfacePopover.swiftUIColor
    public static let surfaceModal = DesignTokens.Colors.surfaceModal.swiftUIColor
    public static let border = DesignTokens.Colors.border.swiftUIColor
    public static let focusBorder = DesignTokens.Colors.focusBorder.swiftUIColor

    public static let primary = DesignTokens.Colors.primary.swiftUIColor
    public static let primaryInk = DesignTokens.Colors.primaryInk.swiftUIColor
    public static let secondary = DesignTokens.Colors.secondary.swiftUIColor
    public static let secondaryHover = DesignTokens.Colors.secondaryHover.swiftUIColor

    public static let textPrimary = DesignTokens.Colors.textPrimary.swiftUIColor
    public static let textSecondary = DesignTokens.Colors.textSecondary.swiftUIColor
    public static let textTertiary = DesignTokens.Colors.textTertiary.swiftUIColor

    public static let platformMac = DesignTokens.Colors.platformMac.swiftUIColor
    public static let platformIOS = DesignTokens.Colors.platformIOS.swiftUIColor
    public static let platformAndroid = DesignTokens.Colors.platformAndroid.swiftUIColor
    public static let platformWindows = DesignTokens.Colors.platformWindows.swiftUIColor

    public static let stateOk = DesignTokens.Colors.stateOk.swiftUIColor
    public static let stateWarn = DesignTokens.Colors.stateWarn.swiftUIColor
    public static let stateError = DesignTokens.Colors.stateError.swiftUIColor
    public static let badgeSwitch2 = DesignTokens.Colors.badgeSwitch2.swiftUIColor

    // Legacy P0 aliases kept for compatibility
    public static let accent = platformMac
    public static let success = stateOk
    public static let warning = stateWarn

    public static func color(for target: PlatformTarget) -> Color {
        switch target {
        case .macOS: return platformMac
        case .iOS: return platformIOS
        case .android: return platformAndroid
        case .windowsX64: return platformWindows
        }
    }

    // MARK: - Spacing & Radii
    public enum Space {
        public static let xSmall: CGFloat = CGFloat(DesignTokens.Spacing.xSmall)
        public static let small: CGFloat = CGFloat(DesignTokens.Spacing.small)
        public static let medium: CGFloat = CGFloat(DesignTokens.Spacing.medium)
        public static let large: CGFloat = CGFloat(DesignTokens.Spacing.large)
        public static let xLarge: CGFloat = CGFloat(DesignTokens.Spacing.xLarge)
        public static let section: CGFloat = CGFloat(DesignTokens.Spacing.section)
        public static let page: CGFloat = CGFloat(DesignTokens.Spacing.page)
    }

    public enum Radii {
        public static let badge: CGFloat = CGFloat(DesignTokens.Radii.badge)
        public static let control: CGFloat = CGFloat(DesignTokens.Radii.control)
        public static let button: CGFloat = CGFloat(DesignTokens.Radii.button)
        public static let card: CGFloat = CGFloat(DesignTokens.Radii.card)
        public static let tile: CGFloat = CGFloat(DesignTokens.Radii.tile)
        public static let modal: CGFloat = CGFloat(DesignTokens.Radii.modal)
        public static let emptyCard: CGFloat = CGFloat(DesignTokens.Radii.emptyCard)
        public static let window: CGFloat = CGFloat(DesignTokens.Radii.window)
    }

    public enum Metrics {
        public static let defaultWindowWidth: CGFloat = CGFloat(DesignTokens.Window.defaultWidth)
        public static let defaultWindowHeight: CGFloat = CGFloat(DesignTokens.Window.defaultHeight)
        public static let minWindowWidth: CGFloat = CGFloat(DesignTokens.Window.minWidth)
        public static let minWindowHeight: CGFloat = CGFloat(DesignTokens.Window.minHeight)
        public static let topBarHeight: CGFloat = CGFloat(DesignTokens.Window.topBarHeight)
        public static let tileWidth: CGFloat = CGFloat(DesignTokens.Window.tileWidth)
        public static let tileHeight: CGFloat = CGFloat(DesignTokens.Window.tileHeight)
        public static let tileSelectedScale: CGFloat = CGFloat(DesignTokens.Window.tileSelectedScale)
        public static let modalWidth: CGFloat = CGFloat(DesignTokens.Window.modalWidth)
        public static let emptyCardWidth: CGFloat = CGFloat(DesignTokens.Window.emptyCardWidth)
        public static let sideInfoWidth: CGFloat = CGFloat(DesignTokens.Window.sideInfoWidth)
        public static let preflightOverlayWidth: CGFloat = CGFloat(DesignTokens.Window.preflightOverlayWidth)
    }

    public enum Focus {
        public static let lineWidth: CGFloat = 2
        public static let outset: CGFloat = 3
        public static let rowRadius: CGFloat = 8
    }

    public static let cornerRadiusCard: CGFloat = Radii.card
    public static let cornerRadiusBadge: CGFloat = Radii.badge
    public static let spacingSection: CGFloat = Space.xLarge
    public static let spacingCard: CGFloat = Space.medium
}

// MARK: - CastNX Button Styles

public enum CastNXButtonSize {
    case small    // height 30, radius 9
    case medium   // height 38, radius 10
    case hero     // height 44, radius 12

    var height: CGFloat {
        switch self {
        case .small: return 30
        case .medium: return 38
        case .hero: return 44
        }
    }

    var horizontalPadding: CGFloat {
        switch self {
        case .small: return 12
        case .medium: return 16
        case .hero: return 22
        }
    }

    var cornerRadius: CGFloat {
        switch self {
        case .small: return 9
        case .medium: return 10
        case .hero: return 12
        }
    }

    var font: Font {
        switch self {
        case .small: return .manrope(12.5, .bold)
        case .medium: return .manrope(13, .bold)
        case .hero: return .manrope(14, .heavy)
        }
    }
}

public struct CastNXPrimaryButtonStyle: ButtonStyle {
    public var size: CastNXButtonSize
    @Environment(\.isEnabled) private var isEnabled

    public init(size: CastNXButtonSize = .medium) {
        self.size = size
    }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(size.font)
            .foregroundStyle(isEnabled ? CastNXTheme.primaryInk : CastNXTheme.textTertiary)
            .padding(.horizontal, size.horizontalPadding)
            .frame(height: size.height)
            .background(
                RoundedRectangle(cornerRadius: size.cornerRadius, style: .continuous)
                    .fill(
                        isEnabled
                            ? (configuration.isPressed ? Color.white : CastNXTheme.primary)
                            : Color.white.opacity(0.08)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: size.cornerRadius, style: .continuous)
                    .stroke(isEnabled ? Color.clear : Color.white.opacity(0.12), lineWidth: 1)
            )
            .scaleEffect(configuration.isPressed && isEnabled ? 0.985 : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

public struct CastNXSecondaryButtonStyle: ButtonStyle {
    public var size: CastNXButtonSize
    @Environment(\.isEnabled) private var isEnabled

    public init(size: CastNXButtonSize = .medium) {
        self.size = size
    }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(size.font)
            .foregroundStyle(CastNXTheme.textPrimary)
            .padding(.horizontal, size.horizontalPadding)
            .frame(height: size.height)
            .background(
                RoundedRectangle(cornerRadius: size.cornerRadius, style: .continuous)
                    .fill(configuration.isPressed ? CastNXTheme.secondaryHover : CastNXTheme.secondary)
            )
            .overlay(
                RoundedRectangle(cornerRadius: size.cornerRadius, style: .continuous)
                    .stroke(Color.white.opacity(0.16), lineWidth: 1)
            )
            .opacity(isEnabled ? 1.0 : 0.38)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

public struct CastNXPillButtonStyle: ButtonStyle {
    public var highlighted: Bool

    public init(highlighted: Bool = false) {
        self.highlighted = highlighted
    }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.manrope(12.5, .semibold))
            .foregroundStyle(CastNXTheme.textPrimary)
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(
                Capsule()
                    .fill(
                        highlighted
                            ? Color.black.opacity(configuration.isPressed ? 0.56 : 0.44)
                            : Color.black.opacity(configuration.isPressed ? 0.50 : 0.36)
                    )
            )
            .overlay(
                Capsule()
                    .stroke(
                        highlighted ? CastNXTheme.primary.opacity(0.36) : Color.white.opacity(0.16),
                        lineWidth: 1
                    )
            )
    }
}

/// Deterministic poster/backdrop palette derived from TitleID when no extracted cover image exists yet.
public struct CastNXGameArtPalette: Sendable {
    public let artGradientColors: [Color]
    public let backdropGlowPrimary: Color
    public let backdropGlowSecondary: Color

    public static func palette(for titleID: String) -> CastNXGameArtPalette {
        let presets: [CastNXGameArtPalette] = [
            CastNXGameArtPalette(
                artGradientColors: [Color(red: 0.075, green: 0.306, blue: 0.290), Color(red: 0.059, green: 0.090, blue: 0.165), Color(red: 0.118, green: 0.227, blue: 0.373)],
                backdropGlowPrimary: Color(red: 0.176, green: 0.659, blue: 0.510).opacity(0.46),
                backdropGlowSecondary: Color(red: 0.086, green: 0.243, blue: 0.424).opacity(0.36)
            ),
            CastNXGameArtPalette(
                artGradientColors: [Color(red: 0.118, green: 0.275, blue: 0.125), Color(red: 0.259, green: 0.125, blue: 0.024), Color(red: 0.047, green: 0.078, blue: 0.063)],
                backdropGlowPrimary: Color(red: 0.706, green: 0.510, blue: 0.157).opacity(0.44),
                backdropGlowSecondary: Color(red: 0.110, green: 0.345, blue: 0.188).opacity(0.35)
            ),
            CastNXGameArtPalette(
                artGradientColors: [Color(red: 0.498, green: 0.114, blue: 0.114), Color(red: 0.118, green: 0.227, blue: 0.541), Color(red: 0.035, green: 0.051, blue: 0.086)],
                backdropGlowPrimary: Color(red: 0.863, green: 0.227, blue: 0.227).opacity(0.44),
                backdropGlowSecondary: Color(red: 0.145, green: 0.388, blue: 0.922).opacity(0.32)
            ),
            CastNXGameArtPalette(
                artGradientColors: [Color(red: 0.192, green: 0.180, blue: 0.506), Color(red: 0.059, green: 0.090, blue: 0.165), Color(red: 0.486, green: 0.176, blue: 0.071)],
                backdropGlowPrimary: Color(red: 0.388, green: 0.400, blue: 0.945).opacity(0.42),
                backdropGlowSecondary: Color(red: 0.761, green: 0.255, blue: 0.047).opacity(0.30)
            ),
            CastNXGameArtPalette(
                artGradientColors: [Color(red: 0.533, green: 0.075, blue: 0.216), Color(red: 0.192, green: 0.063, blue: 0.184), Color(red: 0.035, green: 0.035, blue: 0.043)],
                backdropGlowPrimary: Color(red: 0.745, green: 0.094, blue: 0.235).opacity(0.46),
                backdropGlowSecondary: Color(red: 0.298, green: 0.114, blue: 0.584).opacity(0.28)
            ),
        ]
        var hash: UInt64 = 1469598103934665603
        for byte in titleID.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1099511628211
        }
        return presets[Int(hash % UInt64(presets.count))]
    }
}
