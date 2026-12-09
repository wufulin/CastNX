// SPDX-License-Identifier: MIT
// Copyright (c) 2026 CastNX Contributors

import CastNXCore
import SwiftUI

public extension TokenRGBA {
    var swiftUIColor: Color {
        Color(.sRGB, red: red, green: green, blue: blue, opacity: alpha)
    }
}

/// Visual theme layer mapping CastNX's generated `DesignTokens` (`design/tokens.json`)
/// to SwiftUI colors, radii, spacing, and desktop window metrics.
public enum CastNXTheme {
    // Surfaces & borders
    public static let canvas = DesignTokens.Colors.canvas.swiftUIColor
    public static let surface = DesignTokens.Colors.surface.swiftUIColor
    public static let surfaceHover = DesignTokens.Colors.surfaceHover.swiftUIColor
    public static let surfaceSelected = DesignTokens.Colors.surfaceSelected.swiftUIColor
    public static let surfacePopover = DesignTokens.Colors.surfacePopover.swiftUIColor
    public static let surfaceModal = DesignTokens.Colors.surfaceModal.swiftUIColor
    public static let border = DesignTokens.Colors.border.swiftUIColor
    public static let focusBorder = DesignTokens.Colors.focusBorder.swiftUIColor

    // Actions
    public static let primary = DesignTokens.Colors.primary.swiftUIColor
    public static let primaryInk = DesignTokens.Colors.primaryInk.swiftUIColor
    public static let secondary = DesignTokens.Colors.secondary.swiftUIColor
    public static let secondaryHover = DesignTokens.Colors.secondaryHover.swiftUIColor

    // Typography ink
    public static let textPrimary = DesignTokens.Colors.textPrimary.swiftUIColor
    public static let textSecondary = DesignTokens.Colors.textSecondary.swiftUIColor
    public static let textTertiary = DesignTokens.Colors.textTertiary.swiftUIColor

    // Platform accents
    public static let platformMac = DesignTokens.Colors.platformMac.swiftUIColor
    public static let platformIOS = DesignTokens.Colors.platformIOS.swiftUIColor
    public static let platformAndroid = DesignTokens.Colors.platformAndroid.swiftUIColor
    public static let platformWindows = DesignTokens.Colors.platformWindows.swiftUIColor

    // Status & hardware tags
    public static let stateOk = DesignTokens.Colors.stateOk.swiftUIColor
    public static let stateWarn = DesignTokens.Colors.stateWarn.swiftUIColor
    public static let stateError = DesignTokens.Colors.stateError.swiftUIColor
    public static let badgeSwitch2 = DesignTokens.Colors.badgeSwitch2.swiftUIColor

    public static func accent(for platform: PlatformTarget) -> Color {
        switch platform {
        case .macOS: return platformMac
        case .android: return platformAndroid
        case .iOS: return platformIOS
        case .windowsX64: return platformWindows
        }
    }

    public enum Spacing {
        public static let xSmall = CGFloat(DesignTokens.Spacing.xSmall)
        public static let small = CGFloat(DesignTokens.Spacing.small)
        public static let medium = CGFloat(DesignTokens.Spacing.medium)
        public static let large = CGFloat(DesignTokens.Spacing.large)
        public static let xLarge = CGFloat(DesignTokens.Spacing.xLarge)
        public static let section = CGFloat(DesignTokens.Spacing.section)
        public static let page = CGFloat(DesignTokens.Spacing.page)
    }

    public enum Radii {
        public static let badge = CGFloat(DesignTokens.Radii.badge)
        public static let control = CGFloat(DesignTokens.Radii.control)
        public static let button = CGFloat(DesignTokens.Radii.button)
        public static let card = CGFloat(DesignTokens.Radii.card)
        public static let tile = CGFloat(DesignTokens.Radii.tile)
        public static let modal = CGFloat(DesignTokens.Radii.modal)
        public static let emptyCard = CGFloat(DesignTokens.Radii.emptyCard)
        public static let window = CGFloat(DesignTokens.Radii.window)
    }

    public enum Metrics {
        public static let defaultWindowWidth = CGFloat(DesignTokens.Window.defaultWidth)
        public static let defaultWindowHeight = CGFloat(DesignTokens.Window.defaultHeight)
        public static let minWindowWidth = CGFloat(DesignTokens.Window.minWidth)
        public static let minWindowHeight = CGFloat(DesignTokens.Window.minHeight)
        public static let topBarHeight = CGFloat(DesignTokens.Window.topBarHeight)
        public static let tileWidth = CGFloat(DesignTokens.Window.tileWidth)
        public static let tileHeight = CGFloat(DesignTokens.Window.tileHeight)
        public static let tileSelectedScale = CGFloat(DesignTokens.Window.tileSelectedScale)
        public static let modalWidth = CGFloat(DesignTokens.Window.modalWidth)
        public static let emptyCardWidth = CGFloat(DesignTokens.Window.emptyCardWidth)
        public static let sideInfoWidth = CGFloat(DesignTokens.Window.sideInfoWidth)
        public static let preflightOverlayWidth = CGFloat(DesignTokens.Window.preflightOverlayWidth)
    }
}

public enum CastNXButtonSize: Sendable {
    case small
    case medium
    case large

    var fontSize: CGFloat {
        switch self {
        case .small: return 12
        case .medium: return 13.5
        case .large: return 14.5
        }
    }

    var horizontalPadding: CGFloat {
        switch self {
        case .small: return 12
        case .medium: return 16
        case .large: return 22
        }
    }

    var verticalPadding: CGFloat {
        switch self {
        case .small: return 6.5
        case .medium: return 9.5
        case .large: return 12
        }
    }

    var cornerRadius: CGFloat {
        switch self {
        case .small: return CastNXTheme.Radii.control
        case .medium, .large: return CastNXTheme.Radii.button
        }
    }
}

/// Primary warm-titanium CTA button style (single primary action per screen).
public struct CastNXPrimaryButtonStyle: ButtonStyle {
    private let size: CastNXButtonSize

    public init(size: CastNXButtonSize = .medium) {
        self.size = size
    }

    public func makeBody(configuration: Configuration) -> some View {
        CastNXPrimaryButtonBody(configuration: configuration, size: size)
    }
}

private struct CastNXPrimaryButtonBody: View {
    let configuration: ButtonStyle.Configuration
    let size: CastNXButtonSize
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovered = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size.cornerRadius, style: .continuous)
        configuration.label
            .font(.manrope(size.fontSize, .heavy))
            .foregroundStyle(CastNXTheme.primaryInk)
            .padding(.horizontal, size.horizontalPadding)
            .padding(.vertical, size.verticalPadding)
            .background(
                shape.fill(CastNXTheme.primary.opacity(backgroundOpacity))
            )
            .overlay(
                shape.stroke(Color.white.opacity(hovered ? 0.35 : 0.0), lineWidth: 1)
            )
            .shadow(color: .black.opacity(isEnabled ? 0.32 : 0), radius: 12, y: 4)
            .scaleEffect(configuration.isPressed ? 0.985 : 1.0)
            .opacity(isEnabled ? 1.0 : 0.42)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .animation(.easeOut(duration: 0.14), value: hovered)
            .onHover { hovered = $0 }
    }

    private var backgroundOpacity: Double {
        if configuration.isPressed { return 0.84 }
        return hovered ? 1.0 : 0.95
    }
}

/// Translucent dark-glass secondary button style.
public struct CastNXSecondaryButtonStyle: ButtonStyle {
    private let size: CastNXButtonSize

    public init(size: CastNXButtonSize = .medium) {
        self.size = size
    }

    public func makeBody(configuration: Configuration) -> some View {
        CastNXSecondaryButtonBody(configuration: configuration, size: size)
    }
}

private struct CastNXSecondaryButtonBody: View {
    let configuration: ButtonStyle.Configuration
    let size: CastNXButtonSize
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovered = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size.cornerRadius, style: .continuous)
        configuration.label
            .font(.manrope(size.fontSize, .bold))
            .foregroundStyle(CastNXTheme.textPrimary)
            .padding(.horizontal, size.horizontalPadding)
            .padding(.vertical, size.verticalPadding)
            .background(
                shape.fill(hovered || configuration.isPressed ? CastNXTheme.secondaryHover : CastNXTheme.secondary)
            )
            .overlay(
                shape.stroke(hovered ? Color.white.opacity(0.22) : CastNXTheme.border, lineWidth: 1)
            )
            .scaleEffect(configuration.isPressed ? 0.985 : 1.0)
            .opacity(isEnabled ? 1.0 : 0.45)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .animation(.easeOut(duration: 0.14), value: hovered)
            .onHover { hovered = $0 }
    }
}

/// Top-bar 32pt capsule pill button style (concentric with macOS 26 26pt window radius at 10pt inset).
public struct CastNXPillButtonStyle: ButtonStyle {
    private let highlighted: Bool

    public init(highlighted: Bool = false) {
        self.highlighted = highlighted
    }

    public func makeBody(configuration: Configuration) -> some View {
        CastNXPillButtonBody(configuration: configuration, highlighted: highlighted)
    }
}

private struct CastNXPillButtonBody: View {
    let configuration: ButtonStyle.Configuration
    let highlighted: Bool
    @State private var hovered = false

    var body: some View {
        configuration.label
            .font(.manrope(12.5, highlighted ? .heavy : .semibold))
            .foregroundStyle(highlighted ? CastNXTheme.primaryInk : CastNXTheme.textPrimary)
            .padding(.horizontal, 13)
            .frame(height: 32)
            .background(
                Capsule().fill(pillFill)
            )
            .overlay(
                Capsule().stroke(
                    highlighted ? Color.clear : Color.white.opacity(hovered ? 0.24 : 0.14),
                    lineWidth: 1
                )
            )
            .scaleEffect(configuration.isPressed ? 0.98 : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .animation(.easeOut(duration: 0.14), value: hovered)
            .onHover { hovered = $0 }
    }

    private var pillFill: Color {
        if highlighted {
            return CastNXTheme.primary.opacity(configuration.isPressed ? 0.85 : (hovered ? 1.0 : 0.95))
        }
        return Color.black.opacity(hovered ? 0.48 : 0.34)
    }
}

/// Deterministic dark atmospheric color palette generated from a game's TitleID
/// for instant visual identity before artwork finishes downloading.
public struct CastNXCoverPalette: Sendable {
    public let leadingColor: Color
    public let trailingColor: Color
    public let ambientGlow: Color

    public static func forTitleID(_ titleID: String) -> CastNXCoverPalette {
        // 64-bit FNV-1a hash over normalized TitleID
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in titleID.uppercased().utf8 {
            hash ^= UInt64(byte)
            hash &*= 1_099_511_628_211
        }
        let hueA = Double(hash % 360) / 360.0
        let hueB = Double((hash / 7 + 44) % 360) / 360.0
        return CastNXCoverPalette(
            leadingColor: Color(hue: hueA, saturation: 0.46, brightness: 0.32),
            trailingColor: Color(hue: hueB, saturation: 0.52, brightness: 0.15),
            ambientGlow: Color(hue: hueA, saturation: 0.50, brightness: 0.42).opacity(0.36)
        )
    }
}

/// Formatting helpers for honest on-disk byte counts and path display.
public enum CastNXFormat {
    public static func bytes(_ count: UInt64) -> String {
        if count == 0 { return "0 B" }
        let units = ["B", "KB", "MB", "GB", "TB"]
        var value = Double(count)
        var idx = 0
        while value >= 1024.0 && idx < units.count - 1 {
            value /= 1024.0
            idx += 1
        }
        if idx == 0 {
            return "\(count) B"
        }
        return value >= 100 ? String(format: "%.0f %@", value, units[idx]) : String(format: "%.1f %@", value, units[idx])
    }

    public static func abbreviatedPath(_ path: String) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        if path == home { return "~" }
        if path.hasPrefix(home + "/") {
            return "~" + String(path.dropFirst(home.count))
        }
        return path
    }
}
