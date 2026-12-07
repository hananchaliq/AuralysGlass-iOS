import SwiftUI
import UIKit

enum AuralysTheme {
    // MARK: - Pure OLED Pitch-Black & Aurora Palette (Matches Reference Screenshot)
    static let obsidianBase = Color(red: 0.020, green: 0.022, blue: 0.030)
    static let cardSurface = Color(red: 0.095, green: 0.098, blue: 0.118)
    static let cardSurfaceElevated = Color(red: 0.130, green: 0.134, blue: 0.160)
    static let deepSurface = Color(red: 0.075, green: 0.080, blue: 0.105)
    static let hairlineBorder = Color.white.opacity(0.08)

    static let accentCyan = Color(red: 0.42, green: 0.86, blue: 1.00)
    static let accentIndigo = Color(red: 0.56, green: 0.46, blue: 1.00)
    static let accentRose = Color(red: 1.00, green: 0.34, blue: 0.54)
    static let accentMint = Color(red: 0.28, green: 0.92, blue: 0.68)
    static let streakFlame = Color(red: 1.00, green: 0.44, blue: 0.22)

    static let textPrimary = Color.white
    static let textSecondary = Color.white.opacity(0.68)
    static let textTertiary = Color.white.opacity(0.45)

    // MARK: - Spacing Scale
    static let spacingXS: CGFloat = 4
    static let spacingSM: CGFloat = 8
    static let spacingMD: CGFloat = 16
    static let spacingLG: CGFloat = 24
    static let spacingXL: CGFloat = 32

    // MARK: - Bottom Safe Clearance (Unified 4-Tab Liquid Glass Dock + MiniPlayer)
    static let bottomContentInsetWithMiniPlayer: CGFloat = 166
    static let bottomContentInsetTabOnly: CGFloat = 96

    // MARK: - Responsive Spring Physics (120fps ProMotion Snappy)
    static let navLensSpring = Animation.interactiveSpring(response: 0.28, dampingFraction: 0.78, blendDuration: 0.08)
    static let glassSpring = Animation.spring(response: 0.34, dampingFraction: 0.82)
    static let artworkSpring = Animation.spring(response: 0.44, dampingFraction: 0.76)
    static let lyricSpring = Animation.spring(response: 0.38, dampingFraction: 0.84)
}

enum Haptics {
    @MainActor
    static func light() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    @MainActor
    static func medium() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    @MainActor
    static func selection() {
        UISelectionFeedbackGenerator().selectionChanged()
    }
}
