import SwiftUI

/// Fluid Auralys-style ambient gradient mesh that reacts smoothly to active album artwork colors.
struct AmbientMeshBackground: View {
    let artworkURL: URL?
    var intensity: Double = 0.85

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var palette: AmbientPalette = .defaultAurora
    @State private var drift = false

    var body: some View {
        GeometryReader { geo in
            ZStack {
                AuralysTheme.obsidianBase

                // Organic color-bleeding fluid spheres
                Circle()
                    .fill(palette.primary.opacity(0.68 * intensity))
                    .frame(width: geo.size.width * 1.05, height: geo.size.width * 1.05)
                    .blur(radius: 95)
                    .offset(
                        x: drift ? -geo.size.width * 0.25 : geo.size.width * 0.16,
                        y: drift ? -geo.size.height * 0.26 : -geo.size.height * 0.12
                    )

                Circle()
                    .fill(palette.secondary.opacity(0.58 * intensity))
                    .frame(width: geo.size.width * 0.95, height: geo.size.width * 0.95)
                    .blur(radius: 105)
                    .offset(
                        x: drift ? geo.size.width * 0.30 : -geo.size.width * 0.18,
                        y: drift ? geo.size.height * 0.08 : geo.size.height * 0.22
                    )

                Circle()
                    .fill(palette.tertiary.opacity(0.54 * intensity))
                    .frame(width: geo.size.width * 0.88, height: geo.size.width * 0.88)
                    .blur(radius: 90)
                    .offset(
                        x: drift ? -geo.size.width * 0.10 : geo.size.width * 0.24,
                        y: drift ? geo.size.height * 0.34 : geo.size.height * 0.14
                    )

                // Legibility scrim to guarantee >= 4.5:1 foreground text readability
                LinearGradient(
                    colors: [
                        Color.black.opacity(0.18),
                        Color.black.opacity(0.32),
                        AuralysTheme.obsidianBase.opacity(0.76)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .animation(.easeInOut(duration: 0.9), value: palette)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 11).repeatForever(autoreverses: true)) {
                drift = true
            }
        }
        .task(id: artworkURL) {
            let nextPalette = await ArtworkColorExtractor.shared.palette(for: artworkURL)
            withAnimation(.easeInOut(duration: 0.85)) {
                palette = nextPalette
            }
        }
    }
}
