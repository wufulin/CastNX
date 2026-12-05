import SwiftUI

/// Baseline design tokens for CastNX Launcher (dark-first surface hierarchy aligned with docs/02-ui-ux-design-spec.md).
public enum CastNXTheme {
    public static let canvas = Color(red: 0.06, green: 0.07, blue: 0.09)
    public static let surface = Color(red: 0.11, green: 0.12, blue: 0.15)
    public static let surfaceElevated = Color(red: 0.15, green: 0.17, blue: 0.21)
    public static let border = Color.white.opacity(0.09)
    public static let textPrimary = Color.white.opacity(0.95)
    public static let textSecondary = Color.white.opacity(0.62)
    public static let accent = Color(red: 0.36, green: 0.56, blue: 1.00)
    public static let success = Color(red: 0.22, green: 0.80, blue: 0.53)
    public static let warning = Color(red: 0.96, green: 0.72, blue: 0.25)

    public static let cornerRadiusCard: CGFloat = 14
    public static let cornerRadiusBadge: CGFloat = 8
    public static let spacingSection: CGFloat = 20
    public static let spacingCard: CGFloat = 12
}
