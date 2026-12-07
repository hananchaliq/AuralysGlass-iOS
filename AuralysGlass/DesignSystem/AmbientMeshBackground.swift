import SwiftUI

/// Hardware-accelerated Ambient Background for Full-Screen Player & Collection Headers.
/// Uses native iOS 18+ `MeshGradient` GPU shader (120fps, zero Gaussian blur lag) with a lightweight
/// rasterized gradient fallback on iOS 17.
struct AmbientMeshBackground: View {
    let artworkURL: URL?
    var intensity: Double = 0.90

    @State private var palette: AmbientPalette = .defaultAurora

    var body: some View {
        ZStack {
            AuralysTheme.obsidianBase

            if #available(iOS 18.0, *) {
                MeshGradient(
                    width: 3,
                    height: 3,
                    points: [
                        [0.0, 0.0], [0.5, 0.0], [1.0, 0.0],
                        [0.0, 0.48], [0.52, 0.44], [1.0, 0.50],
                        [0.0, 1.0], [0.5, 1.0], [1.0, 1.0]
                    ],
                    colors: [
                        palette.primary.opacity(0.85 * intensity),
                        palette.secondary.opacity(0.70 * intensity),
                        AuralysTheme.obsidianBase,
                        palette.tertiary.opacity(0.75 * intensity),
                        palette.primary.opacity(0.58 * intensity),
                        palette.secondary.opacity(0.55 * intensity),
                        AuralysTheme.obsidianBase,
                        AuralysTheme.obsidianBase,
                        AuralysTheme.obsidianBase
                    ]
                )
            } else {
                ZStack {
                    RadialGradient(
                        colors: [palette.primary.opacity(0.78 * intensity), .clear],
                        center: .topLeading,
                        startRadius: 20,
                        endRadius: 420
                    )
                    RadialGradient(
                        colors: [palette.secondary.opacity(0.62 * intensity), .clear],
                        center: .center,
                        startRadius: 20,
                        endRadius: 380
                    )
                    RadialGradient(
                        colors: [palette.tertiary.opacity(0.58 * intensity), .clear],
                        center: .bottomTrailing,
                        startRadius: 10,
                        endRadius: 360
                    )
                }
                .drawingGroup()
            }

            // Contrast scrim for crisp typography
            LinearGradient(
                colors: [
                    Color.black.opacity(0.18),
                    Color.black.opacity(0.32),
                    AuralysTheme.obsidianBase.opacity(0.88)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .animation(.easeInOut(duration: 0.75), value: palette)
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .task(id: artworkURL) {
            let nextPalette = await ArtworkColorExtractor.shared.palette(for: artworkURL)
            withAnimation(.easeInOut(duration: 0.7)) {
                palette = nextPalette
            }
        }
    }
}
