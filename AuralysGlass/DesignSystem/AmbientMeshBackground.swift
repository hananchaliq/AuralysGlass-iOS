import SwiftUI
import UIKit

/// Hardware-accelerated Ambient Background for Full-Screen Player & Collection Headers.
/// Uses native iOS 18+ `MeshGradient` GPU shader (120fps, zero Gaussian blur lag) with a lightweight
/// rasterized gradient fallback on iOS 17.
struct AmbientMeshBackground: View {
    let artworkURL: URL?
    var intensity: Double = 0.90
    var isBreathing: Bool = false

    @State private var palette: AmbientPalette = .defaultAurora
    @State private var blurredArtwork: UIImage?
    private let isStaticPreview = ProcessInfo.processInfo.arguments.contains("--preview-demo")

    var body: some View {
        ZStack {
            AuralysTheme.obsidianBase

            // Vivid blurred album cover photo layer (so Full Player is never a flat plain canvas!)
            if let blurredArtwork {
                GeometryReader { geo in
                    Image(uiImage: blurredArtwork)
                        .resizable()
                        .scaledToFill()
                        .frame(width: geo.size.width * 1.24, height: geo.size.height * 1.24)
                        .position(x: geo.size.width / 2, y: geo.size.height / 2)
                        .blur(radius: 44)
                        .saturation(1.55)
                        .opacity(0.62 * intensity)
                }
                .clipped()
                .drawingGroup()
                .allowsHitTesting(false)
            }

            if #available(iOS 18.0, *) {
                if isBreathing && !isStaticPreview {
                    TimelineView(.animation(minimumInterval: 1.0 / 24.0)) { context in
                        let t = context.date.timeIntervalSinceReferenceDate * 0.45
                        let cx = Float(0.50 + 0.14 * sin(t))
                        let cy = Float(0.42 + 0.09 * cos(t * 0.83))
                        let rx = Float(0.50 + 0.08 * cos(t * 0.65))
                        meshCanvas(center: SIMD2<Float>(cx, cy), topMidX: rx)
                    }
                } else {
                    meshCanvas(center: SIMD2<Float>(0.52, 0.44), topMidX: 0.5)
                }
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
    private func meshCanvas(center: SIMD2<Float>, topMidX: Float) -> some View {
        MeshGradient(
            width: 3,
            height: 3,
            points: [
                [0.0, 0.0], [topMidX, 0.0], [1.0, 0.0],
                [0.0, 0.48], center, [1.0, 0.50],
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
    }
}
