import SwiftUI
import UIKit

/// Hardware-accelerated Ambient Background for Full-Screen Player & Collection Headers.
/// Uses native iOS 18+ `MeshGradient` GPU shader (120fps, zero Gaussian blur lag) with a lightweight
/// rasterized gradient fallback on iOS 17.
struct AmbientMeshBackground: View {
    let artworkURL: URL?
    var intensity: Double = 0.90
    var isBreathing: Bool = false
    var beatEnergy: Double = 0.0

    @State private var palette: AmbientPalette = .defaultAurora
    @State private var blurredArtwork: UIImage?
    private let isStaticPreview = ProcessInfo.processInfo.arguments.contains("--preview-demo")

    private var reactiveEnergy: Double {
        isStaticPreview ? 0.0 : min(max(beatEnergy, 0.0), 1.0)
    }

    var body: some View {
        let liveIntensity = intensity * (1.0 + reactiveEnergy * 0.22)

        ZStack {
            AuralysTheme.obsidianBase

            // Vivid blurred album cover photo layer (static 44pt blur rasterized once per track; beat saturation/opacity composited cheaply outside)
            if let blurredArtwork {
                StaticBlurredArtworkLayer(image: blurredArtwork)
                    .equatable()
                    .saturation(1.55 + reactiveEnergy * 0.18)
                    .opacity(min(0.82, (0.60 + reactiveEnergy * 0.14) * intensity))
                    .allowsHitTesting(false)
            }

            if #available(iOS 18.0, *) {
                if isBreathing && !isStaticPreview {
                    TimelineView(.animation(minimumInterval: 1.0 / 24.0)) { context in
                        let t = context.date.timeIntervalSinceReferenceDate * 0.45
                        let cx = Float(0.50 + 0.14 * sin(t))
                        let cy = Float(0.42 + 0.09 * cos(t * 0.83))
                        let rx = Float(0.50 + 0.08 * cos(t * 0.65))
                        meshCanvas(center: SIMD2<Float>(cx, cy), topMidX: rx, glowIntensity: liveIntensity)
                    }
                } else {
                    meshCanvas(center: SIMD2<Float>(0.52, 0.44), topMidX: 0.5, glowIntensity: liveIntensity)
                }
            } else {
                ZStack {
                    RadialGradient(
                        colors: [palette.primary.opacity(min(0.95, 0.78 * liveIntensity)), .clear],
                        center: .topLeading,
                        startRadius: 20,
                        endRadius: 420
                    )
                    RadialGradient(
                        colors: [palette.secondary.opacity(min(0.88, 0.62 * liveIntensity)), .clear],
                        center: .center,
                        startRadius: 20,
                        endRadius: 380
                    )
                    RadialGradient(
                        colors: [palette.tertiary.opacity(min(0.84, 0.58 * liveIntensity)), .clear],
                        center: .bottomTrailing,
                        startRadius: 10,
                        endRadius: 360
                    )
                }
                .drawingGroup()
            }

            // Subtle living beat-reactive radial aura pulsing softly with audio energy
            if reactiveEnergy > 0.02 {
                RadialGradient(
                    colors: [
                        palette.primary.opacity(0.24 * reactiveEnergy * intensity),
                        palette.secondary.opacity(0.10 * reactiveEnergy * intensity),
                        .clear
                    ],
                    center: UnitPoint(x: 0.5, y: 0.36),
                    startRadius: 24,
                    endRadius: 320 + CGFloat(reactiveEnergy * 70)
                )
                .blendMode(.screen)
                .animation(.easeOut(duration: 0.14), value: reactiveEnergy)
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
            async let nextPaletteTask = ArtworkColorExtractor.shared.palette(for: artworkURL)
            async let artImgTask: UIImage? = {
                guard let artworkURL else { return nil }
                return await ImageCacheStore.shared.image(for: artworkURL, maxPixelSize: 320)
            }()
            let (nextPalette, artImg) = await (nextPaletteTask, artImgTask)
            withAnimation(.easeInOut(duration: 0.7)) {
                palette = nextPalette
                blurredArtwork = artImg
            }
        }
    }

    @available(iOS 18.0, *)
    private func meshCanvas(center: SIMD2<Float>, topMidX: Float, glowIntensity: Double) -> some View {
        MeshGradient(
            width: 3,
            height: 3,
            points: [
                [0.0, 0.0], [topMidX, 0.0], [1.0, 0.0],
                [0.0, 0.48], center, [1.0, 0.50],
                [0.0, 1.0], [0.5, 1.0], [1.0, 1.0]
            ],
            colors: [
                palette.primary.opacity(min(0.95, 0.85 * glowIntensity)),
                palette.secondary.opacity(min(0.90, 0.70 * glowIntensity)),
                AuralysTheme.obsidianBase,
                palette.tertiary.opacity(min(0.88, 0.75 * glowIntensity)),
                palette.primary.opacity(min(0.76, 0.58 * glowIntensity)),
                palette.secondary.opacity(min(0.72, 0.55 * glowIntensity)),
                AuralysTheme.obsidianBase,
                AuralysTheme.obsidianBase,
                AuralysTheme.obsidianBase
            ]
        )
    }
}

/// Equatable static blurred artwork layer so 20Hz `beatEnergy` ticks never re-run the 44pt Gaussian blur pass.
private struct StaticBlurredArtworkLayer: View, Equatable {
    let image: UIImage

    static func == (lhs: StaticBlurredArtworkLayer, rhs: StaticBlurredArtworkLayer) -> Bool {
        lhs.image === rhs.image
    }

    var body: some View {
        GeometryReader { geo in
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: geo.size.width * 1.24, height: geo.size.height * 1.24)
                .position(x: geo.size.width / 2, y: geo.size.height / 2)
                .blur(radius: 44)
        }
        .clipped()
        .drawingGroup()
    }
}
