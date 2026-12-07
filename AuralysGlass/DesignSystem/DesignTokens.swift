import SwiftUI
import UIKit

enum AuralysTheme {
    // MARK: - Core OLED & Glass Palette
    static let obsidianBase = Color(red: 0.035, green: 0.039, blue: 0.067)
    static let deepSurface = Color(red: 0.075, green: 0.082, blue: 0.135)
    static let accentCyan = Color(red: 0.45, green: 0.85, blue: 1.00)
    static let accentIndigo = Color(red: 0.44, green: 0.42, blue: 0.98)
    static let accentRose = Color(red: 1.00, green: 0.36, blue: 0.56)
    static let accentMint = Color(red: 0.28, green: 0.90, blue: 0.65)

    static let textPrimary = Color.white
    static let textSecondary = Color.white.opacity(0.72)
    static let textTertiary = Color.white.opacity(0.48)

    // MARK: - Spacing Scale (4/8pt rhythm)
    static let spacingXS: CGFloat = 4
    static let spacingSM: CGFloat = 8
    static let spacingMD: CGFloat = 16
    static let spacingLG: CGFloat = 24
    static let spacingXL: CGFloat = 32

    // MARK: - Bottom Safe Clearance (Floating Liquid Glass Navbar + MiniPlayer)
    static let bottomContentInsetWithMiniPlayer: CGFloat = 168
    static let bottomContentInsetTabOnly: CGFloat = 104

    // MARK: - Motion Springs
    static let glassSpring = Animation.spring(response: 0.38, dampingFraction: 0.78)
    static let artworkSpring = Animation.spring(response: 0.46, dampingFraction: 0.74)
    static let lyricSpring = Animation.spring(response: 0.42, dampingFraction: 0.84)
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
