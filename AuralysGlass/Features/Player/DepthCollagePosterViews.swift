import SwiftUI
import UIKit

enum DepthLayoutPreset: String, CaseIterable, Identifiable {
    case viralFloat = "Viral 3D"
    case diagonalCascade = "Diagonal"
    case crownArc = "Crown Arc"
    case dualSide = "Sisi Kiri-Kanan"

    var id: String { rawValue }
}

struct DepthCardItem: Identifiable, Equatable, Sendable {
    let id: String
    let track: Track
    var x: Double // 0..1
    var y: Double // 0..1
    var scale: Double // 0.65..1.35
    var tiltX: Double // -26..26
    var tiltY: Double // -28..28
    var rotateZ: Double // -22..22
    var progressRatio: Double
    var liked: Bool

    /// Balanced 1–5 card layouts matching viral 3D depth posters while keeping generous TOP-CENTER breathing room
    /// for the glossy transparent+fog Aurora app icon watermark!
    static func buildDefaults(tracks: [Track], preset: DepthLayoutPreset) -> [DepthCardItem] {
        let safe = Array(tracks.prefix(5))
        guard !safe.isEmpty else { return [] }
        let slots: [(Double, Double, Double, Double, Double, Double)]
        switch preset {
        case .viralFloat:
            switch safe.count {
            case 1: slots = [(0.50, 0.48, 1.12, 4, -10, -4)]
            case 2: slots = [(0.24, 0.38, 0.98, 5, 16, -7.5), (0.76, 0.36, 0.98, 4, -16, 7)]
            case 3: slots = [(0.23, 0.37, 0.94, 4, 16, -7), (0.77, 0.34, 0.96, 5, -16, 6.5), (0.24, 0.75, 0.92, -4, 14, -8.5)]
            case 4: slots = [(0.23, 0.34, 0.90, 5, 16, -7.5), (0.77, 0.32, 0.90, 5, -16, 7), (0.22, 0.73, 0.88, -4, 15, -6.5), (0.78, 0.72, 0.88, -4, -15, 6.5)]
            default: slots = [(0.50, 0.27, 0.78, 8, 0, 0), (0.20, 0.42, 0.84, 4, 18, -8.5), (0.80, 0.40, 0.84, 4, -18, 8), (0.21, 0.76, 0.84, -4, 16, -7), (0.79, 0.75, 0.84, -4, -16, 7)]
            }
        case .diagonalCascade:
            switch safe.count {
            case 1: slots = [(0.50, 0.48, 1.10, 6, 12, -6)]
            case 2: slots = [(0.27, 0.34, 0.96, 6, 15, -9), (0.73, 0.68, 0.96, -5, -15, 8)]
            case 3: slots = [(0.24, 0.30, 0.90, 6, 16, -10), (0.76, 0.50, 0.92, 2, -16, 8), (0.25, 0.76, 0.90, -6, 15, -8)]
            case 4: slots = [(0.23, 0.28, 0.86, 6, 17, -11), (0.76, 0.41, 0.86, 4, -17, 9), (0.24, 0.63, 0.86, -3, 16, -9), (0.77, 0.78, 0.85, -6, -16, 10)]
            default: slots = [(0.22, 0.27, 0.78, 7, 17, -11), (0.77, 0.35, 0.80, 5, -17, 9), (0.22, 0.53, 0.80, 0, 16, -7), (0.78, 0.64, 0.80, -3, -16, 8), (0.26, 0.82, 0.78, -6, 15, -10)]
            }
        case .crownArc:
            switch safe.count {
            case 1: slots = [(0.50, 0.36, 1.06, 8, 0, 0)]
            case 2: slots = [(0.25, 0.36, 0.96, 6, 16, -11), (0.75, 0.36, 0.96, 6, -16, 11)]
            case 3: slots = [(0.235, 0.63, 0.92, 4, 18, -11), (0.50, 0.35, 0.94, 7, 0, 0), (0.765, 0.64, 0.92, 4, -18, 11)]
            case 4: slots = [(0.22, 0.52, 0.82, 4, 19, -14), (0.37, 0.31, 0.82, 7, 10, -6), (0.63, 0.31, 0.82, 7, -10, 6), (0.78, 0.52, 0.82, 4, -19, 14)]
            default: slots = [(0.215, 0.57, 0.76, 3, 20, -15), (0.31, 0.34, 0.78, 6, 12, -9), (0.50, 0.28, 0.78, 8, 0, 0), (0.69, 0.34, 0.78, 6, -12, 9), (0.785, 0.57, 0.76, 3, -20, 15)]
            }
        case .dualSide:
            switch safe.count {
            case 1: slots = [(0.73, 0.48, 1.04, 4, -16, 6)]
            case 2: slots = [(0.22, 0.50, 0.98, 2, 18, -6), (0.78, 0.50, 0.98, 2, -18, 6)]
            case 3: slots = [(0.21, 0.36, 0.90, 4, 18, -6), (0.21, 0.72, 0.90, -4, 17, -4), (0.79, 0.52, 0.94, 2, -18, 6)]
            case 4: slots = [(0.21, 0.35, 0.86, 4, 18, -5), (0.21, 0.72, 0.86, -4, 17, -4), (0.79, 0.35, 0.86, 4, -18, 5), (0.79, 0.72, 0.86, -4, -17, 4)]
            default: slots = [(0.20, 0.30, 0.78, 5, 18, -6), (0.20, 0.57, 0.78, 0, 18, -4), (0.20, 0.83, 0.76, -5, 17, -5), (0.80, 0.39, 0.84, 4, -18, 6), (0.80, 0.72, 0.84, -4, -18, 5)]
            }
        }
        return safe.enumerated().map { idx, t in
            let s = slots[min(idx, slots.count - 1)]
            return DepthCardItem(
                id: "card_\(t.id)_\(idx)",
                track: t,
                x: s.0,
                y: s.1,
                scale: s.2,
                tiltX: s.3,
                tiltY: s.4,
                rotateZ: s.5,
                progressRatio: 0.28 + Double((idx * 17) % 45) / 100.0,
                liked: idx % 2 == 1
            )
        }
    }
}

struct PosterEmojiItem: Identifiable, Equatable, Sendable {
    let id: String
    let emoji: String
    var x: Double
    var y: Double
    var scale: Double
    var rotation: Double
    var inFrontOfSubject: Bool
}

/// True Photographic Anamorphic Optical Lens Flare (razor-thin tapered straight light needles + airy circular mist core,
/// composited via `.plusLighter` — ZERO chunky Gemini star diamond!).
struct OpticalLensFlareView: View {
    let size: CGFloat
    let intensity: Double

    var body: some View {
        ZStack {
            // Soft misty circular optical bloom
            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            .white.opacity(0.96 * intensity),
                            .white.opacity(0.42 * intensity),
                            .white.opacity(0.12 * intensity),
                            .clear
                        ],
                        center: .center,
                        startRadius: 0,
                        endRadius: size * 0.24
                    )
                )
                .frame(width: size * 0.48, height: size * 0.48)

            // Primary razor-thin long optical star-filter needle (+18°)
            Capsule()
                .fill(
                    LinearGradient(
                        colors: [.clear, .white.opacity(0.32 * intensity), .white.opacity(0.98 * intensity), .white.opacity(0.32 * intensity), .clear],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .frame(width: size * 1.12, height: max(1.1, size * 0.014))
                .rotationEffect(.degrees(18))

            // Secondary perpendicular razor-thin needle (-72°)
            Capsule()
                .fill(
                    LinearGradient(
                        colors: [.clear, .white.opacity(0.28 * intensity), .white.opacity(0.92 * intensity), .white.opacity(0.28 * intensity), .clear],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .frame(width: size * 0.88, height: max(1.0, size * 0.012))
                .rotationEffect(.degrees(108))

            // Whisper-faint diagonal micro-glint rays
            ForEach([63.0, 153.0], id: \.self) { deg in
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [.clear, .white.opacity(0.38 * intensity), .clear],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: size * 0.44, height: max(0.85, size * 0.009))
                    .rotationEffect(.degrees(deg))
            }
        }
        .frame(width: size, height: size)
        .allowsHitTesting(false)
    }
}

/// Canonical 210×332 Clean Minimalist Translucent Frosted Apple Liquid Glass Aurora Music Card
/// Scaled cleanly via `.scaleEffect(cardWidth / 210.0)` with genuine `.ultraThinMaterial` frosted glass backdrop blur!
struct DepthLiquidMusicCard: View {
    let card: DepthCardItem
    let artwork: UIImage?
    let baseRGB: (r: CGFloat, g: CGFloat, b: CGFloat)
    let liquidIntensity: Double
    let glintIntensity: Double
    let cardWidth: CGFloat
    let isSelected: Bool
    var floatAltitude: Double = 0.0
    var totalTiltY: Double = 0.0
    var glintSlide: Double = 0.0

    private static let canonicalW: CGFloat = 210
    private static let canonicalH: CGFloat = 332

    private var totalDur: Double { max(60, card.track.durationSeconds) }
    private var elapsed: Double { totalDur * card.progressRatio }
    private var remain: Double { max(0, totalDur - elapsed) }

    private static let pad: CGFloat = 14
    private static let cornerR: CGFloat = 22
    private static let artSide: CGFloat = 182

    var body: some View {
        let scaleFactor = cardWidth / Self.canonicalW
        let tiltRad = totalTiltY * Double.pi / 180.0
        let ambOpacity = min(max(0.42 - floatAltitude * 0.07, 0.25), 0.50)
        let ambRadius = CGFloat(20.0 + floatAltitude * 4.0)
        let ambX = CGFloat(-sin(tiltRad) * 14.0)
        let ambY = CGFloat(13.0 + floatAltitude * 4.0)
        let contactOpacity = min(max(0.18 - floatAltitude * 0.03, 0.10), 0.24)
        let contactX = CGFloat(-sin(tiltRad) * 4.0)

        ZStack(alignment: .topLeading) {
            cardContentVStack
                .padding(Self.pad)
                .frame(width: Self.canonicalW, height: Self.canonicalH, alignment: .top)
                .background { cardGlassBackground }
                .overlay { cardGlassOverlays }
                .shadow(color: .black.opacity(ambOpacity), radius: ambRadius, x: ambX, y: ambY)
                .shadow(color: .black.opacity(contactOpacity), radius: 5, x: contactX, y: 4)

            if glintIntensity > 0.04 {
                OpticalLensFlareView(size: 134, intensity: glintIntensity)
                    .offset(x: -54 + CGFloat(glintSlide * 90.0), y: -54 + CGFloat(abs(glintSlide) * 18.0))
            }
        }
        .frame(width: Self.canonicalW, height: Self.canonicalH)
        .scaleEffect(scaleFactor)
        .frame(width: cardWidth, height: cardWidth * (Self.canonicalH / Self.canonicalW))
    }

    @ViewBuilder
    private var cardContentVStack: some View {
        VStack(alignment: .leading, spacing: 0) {
            cardHeaderRow
            Spacer().frame(height: 6)
            cardArtworkBlock
            Spacer().frame(height: 11)
            cardTrackMetaRow
            Spacer().frame(height: 9)
            cardScrubberBlock
            Spacer().frame(height: 12)
            cardTransportRow
        }
    }

    @ViewBuilder
    private var cardHeaderRow: some View {
        HStack(spacing: 4) {
            Image("AuroraCardIcon")
                .resizable()
                .scaledToFit()
                .frame(width: 12, height: 12)
            Text("Aurora")
                .font(.system(size: 8.3, weight: .semibold))
                .foregroundStyle(.white.opacity(0.94))
            Spacer()
            Image(systemName: "ellipsis")
                .font(.system(size: 8.5, weight: .bold))
                .foregroundStyle(.white.opacity(0.84))
        }
        .frame(height: 14)
    }

    @ViewBuilder
    private var cardArtworkBlock: some View {
        HStack {
            Spacer(minLength: 0)
            Group {
                if let artwork {
                    Image(uiImage: artwork)
                        .resizable()
                        .scaledToFill()
                } else {
                    Color.white.opacity(0.14)
                        .overlay(
                            Image(systemName: "music.note")
                                .font(.system(size: 28))
                                .foregroundStyle(.white.opacity(0.74))
                        )
                }
            }
            .frame(width: Self.artSide, height: Self.artSide)
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.26), lineWidth: 0.65)
            )
            .shadow(color: .black.opacity(0.26), radius: 8, y: 4)
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private var cardTrackMetaRow: some View {
        HStack(alignment: .center, spacing: 6) {
            VStack(alignment: .leading, spacing: 1.5) {
                Text(card.track.title)
                    .font(.system(size: 12.2, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(card.track.artist)
                    .font(.system(size: 8.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.78))
                    .lineLimit(1)
            }
            Spacer(minLength: 2)
            Image(systemName: card.liked ? "heart.fill" : "heart")
                .font(.system(size: 13.0, weight: .medium))
                .foregroundStyle(.white.opacity(card.liked ? 0.94 : 0.84))
        }
        .frame(height: 27)
    }

    @ViewBuilder
    private var cardScrubberBlock: some View {
        let barW = Self.canonicalW - Self.pad * 2
        let fillW = max(6, barW * CGFloat(card.progressRatio))
        VStack(spacing: 3.5) {
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.26)).frame(height: 2.3)
                Capsule().fill(Color.white.opacity(0.96)).frame(width: fillW, height: 2.3)
                Circle().fill(Color.white)
                    .frame(width: 5.5, height: 5.5)
                    .offset(x: max(0, fillW - 2.75))
            }
            .frame(width: barW, height: 7)

            HStack {
                Text(Self.fmt(elapsed))
                Spacer()
                Text("-\(Self.fmt(remain))")
            }
            .font(.system(size: 6.5, weight: .medium, design: .monospaced))
            .foregroundStyle(.white.opacity(0.74))
        }
        .frame(height: 18)
    }

    @ViewBuilder
    private var cardTransportRow: some View {
        HStack(spacing: 28) {
            Spacer(minLength: 0)
            Image(systemName: "backward.fill")
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(.white.opacity(0.96))
            Image(systemName: "pause.fill")
                .font(.system(size: 19.5, weight: .bold))
                .foregroundStyle(.white)
            Image(systemName: "forward.fill")
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(.white.opacity(0.96))
            Spacer(minLength: 0)
        }
        .shadow(color: .black.opacity(0.20), radius: 4, y: 1.5)
        .frame(height: 28)
    }

    @ViewBuilder
    private var cardGlassBackground: some View {
        let topAlpha = 0.15 + (1.0 - liquidIntensity) * 0.30
        let botAlpha = 0.24 + (1.0 - liquidIntensity) * 0.30
        let topColor = Color(red: baseRGB.r, green: baseRGB.g, blue: baseRGB.b).opacity(topAlpha)
        let botColor = Color(red: baseRGB.r * 0.84, green: baseRGB.g * 0.84, blue: baseRGB.b * 0.86).opacity(botAlpha)
        ZStack {
            RoundedRectangle(cornerRadius: Self.cornerR, style: .continuous)
                .fill(.ultraThinMaterial)
                .opacity(0.58 + 0.42 * liquidIntensity)

            RoundedRectangle(cornerRadius: Self.cornerR, style: .continuous)
                .fill(LinearGradient(colors: [topColor, botColor], startPoint: .topLeading, endPoint: .bottomTrailing))

            RoundedRectangle(cornerRadius: Self.cornerR, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [.clear, .black.opacity(0.18)],
                        startPoint: UnitPoint(x: 0.5, y: 0.62),
                        endPoint: .bottom
                    )
                )

            RoundedRectangle(cornerRadius: Self.cornerR, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            .white.opacity(0.36 * liquidIntensity),
                            .white.opacity(0.11 * liquidIntensity),
                            .clear,
                            .white.opacity(0.14 * liquidIntensity)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
        }
    }

    @ViewBuilder
    private var cardGlassOverlays: some View {
        ZStack {
            RoundedRectangle(cornerRadius: Self.cornerR - 1.5, style: .continuous)
                .strokeBorder(Color.white.opacity(0.18 * liquidIntensity), lineWidth: 2.0)
                .padding(1.5)

            RoundedRectangle(cornerRadius: Self.cornerR, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            .white.opacity(0.68 + 0.24 * liquidIntensity),
                            .white.opacity(0.30),
                            .white.opacity(0.54)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: isSelected ? 2.2 : 1.4
                )

            if isSelected {
                RoundedRectangle(cornerRadius: Self.cornerR + 3, style: .continuous)
                    .stroke(AuralysTheme.accentCyan, style: StrokeStyle(lineWidth: 1.8, dash: [6, 4]))
            }
        }
    }

    private static func fmt(_ sec: Double) -> String {
        let total = max(0, Int(sec.rounded(.down)))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

/// Complete Interactive 3D Translucent Depth Collage Poster Canvas:
/// - Genuine `.ultraThinMaterial` frosted translucent 3D minimalist Aurora Liquid Glass cards
/// - Real feathered Subject Drop/Contact Shadow projected behind foreground cutout & in front of 3D cards
/// - Subtle living depth parallax across background, 3D music cards, and foreground subject cutout
/// - Permanent unremovable glossy Transparent+Fog Aurora App Icon Watermark at TOP-CENTER
struct DepthCollagePosterCanvas: View {
    let aspect: LyricStoryAspect
    let customBG: UIImage?
    let subjectCutout: UIImage?
    let cards: [DepthCardItem]
    let emojis: [PosterEmojiItem]
    let artworks: [String: UIImage]
    let dominantColors: [String: (r: CGFloat, g: CGFloat, b: CGFloat)]
    let cardTheme: PosterCardTheme
    let bgBlur: Double
    let liquidIntensity: Double
    let glintIntensity: Double
    let subjectDepthShadow: Double
    let subjectPopOut: Bool
    let animPhase: Double
    var isLiveMotion: Bool = false
    let selectedItemId: String?
    let interactive: Bool
    let onSelect: (String?) -> Void
    let onDragCard: (String, Double, Double) -> Void
    let onDragEmoji: (String, Double, Double) -> Void

    @State private var dragStartItemPos: (id: String, isEmoji: Bool, x: Double, y: Double)?

    private func cardRGB(for trackId: String) -> (r: CGFloat, g: CGFloat, b: CGFloat) {
        if cardTheme == .auto, let sampled = dominantColors[trackId] {
            return sampled
        }
        return DepthPosterCoreRenderer.themeBaseRGB(theme: cardTheme, artwork: nil)
    }

    var body: some View {
        GeometryReader { geo in
            let W = geo.size.width
            let H = geo.size.height
            let baseCardFrac: Double = aspect == .square1x1 ? 0.27 : (aspect == .feed4x5 ? 0.32 : 0.38)
            let baseCardW = W * CGFloat(baseCardFrac)
            let theta = min(max(animPhase, 0.0), 1.0) * Double.pi * 2.0
            let liveFactor: Double = isLiveMotion ? 1.0 : 0.0
            let bgScale: CGFloat = isLiveMotion ? 1.024 : 1.0
            let bgTx: CGFloat = isLiveMotion ? CGFloat(-sin(theta) * 3.0) * (W / 390.0) : 0
            let bgTy: CGFloat = isLiveMotion ? CGFloat(-cos(theta) * 3.0) * (H / 844.0) : 0
            let fgScale: CGFloat = isLiveMotion ? CGFloat(1.016 + 0.010 * sin(theta)) : 1.0
            let fgTx: CGFloat = isLiveMotion ? CGFloat(sin(theta) * 4.0) * (W / 390.0) : 0
            let fgTy: CGFloat = isLiveMotion ? CGFloat(cos(theta) * 5.0) * (H / 844.0) : 0
            let fgRotDeg: Double = isLiveMotion ? (sin(theta) * 0.35) : 0.0

            ZStack {
                // 1. Background Photo + Subtle Opposite Micro-Parallax when Live
                if let customBG {
                    Color.clear
                        .overlay {
                            Image(uiImage: customBG)
                                .resizable()
                                .scaledToFill()
                                .scaleEffect(bgScale)
                                .offset(x: bgTx, y: bgTy)
                                .blur(radius: CGFloat(bgBlur * 0.35))
                        }
                        .clipped()
                } else {
                    LinearGradient(
                        colors: [
                            Color(red: 0.44, green: 0.54, blue: 0.72),
                            Color(red: 0.58, green: 0.64, blue: 0.76),
                            Color(red: 0.24, green: 0.29, blue: 0.39)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }

                // Airy daylight vignette
                LinearGradient(
                    colors: [.black.opacity(0.09), .clear, .black.opacity(0.22)],
                    startPoint: .top,
                    endPoint: .bottom
                )

                // 2. Behind-Subject Emoji Stickers
                emojiLayer(inFront: false, W: W, H: H, phaseRad: theta, liveAmp: liveFactor)

                // 3. 1–5 Floating 3D Translucent Liquid Glass Music Cards
                ForEach(Array(cards.enumerated()), id: \.element.id) { idx, card in
                    floatingCardView(idx: idx, card: card, W: W, H: H, baseCardW: baseCardW, theta: theta)
                }

                // 4. Real Subject Drop/Contact Shadow + Foreground AI Subject Cutout (Living Depth Parallax)
                if subjectPopOut, let subjectCutout {
                    let shadowAlpha = min(max(0.42 * subjectDepthShadow, 0.0), 0.50)
                    let shadowOffX = 8.0 * (W / 390.0) * 0.65
                    let shadowOffY = 12.0 * (H / 844.0) * 0.65
                    let shadowBlur = max(4.0, 22.0 * (W / 1080.0))

                    // 4a. Real feathered contact/drop shadow projected onto 3D cards behind the subject
                    if shadowAlpha > 0.01 {
                        Color.clear
                            .overlay {
                                Image(uiImage: subjectCutout)
                                    .resizable()
                                    .scaledToFill()
                                    .colorMultiply(.black)
                                    .scaleEffect(fgScale)
                                    .rotationEffect(.degrees(fgRotDeg))
                                    .offset(x: fgTx + shadowOffX, y: fgTy + shadowOffY)
                                    .blur(radius: shadowBlur)
                                    .opacity(shadowAlpha)
                            }
                            .clipped()
                            .allowsHitTesting(false)
                    }

                    // 4b. Sharp Foreground AI Cutout
                    Color.clear
                        .overlay {
                            Image(uiImage: subjectCutout)
                                .resizable()
                                .scaledToFill()
                                .scaleEffect(fgScale)
                                .rotationEffect(.degrees(fgRotDeg))
                                .offset(x: fgTx, y: fgTy)
                        }
                        .clipped()
                        .allowsHitTesting(false)
                }

                // 5. Front-of-Subject Emoji Stickers
                emojiLayer(inFront: true, W: W, H: H, phaseRad: theta, liveAmp: liveFactor)

                // 6. Permanent Unremovable Aurora App Icon Watermark at TOP-CENTER
                let wmMaxW = W * 0.22
                let wmMaxH = H * 0.088
                let wmActualH = min(wmMaxW * (365.0 / 512.0), wmMaxH)
                let wmCenterY = max(wmActualH * 0.5 + H * 0.024, H * 0.068)
                Image("AuroraWatermark")
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: wmMaxW, maxHeight: wmMaxH)
                    .opacity(0.96)
                    .position(x: W * 0.5, y: wmCenterY)
                    .allowsHitTesting(false)
            }
            .coordinateSpace(name: "depthCanvas")
            .contentShape(Rectangle())
            .onChange(of: interactive) { _, isActive in
                if !isActive { dragStartItemPos = nil }
            }
            .highPriorityGesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .named("depthCanvas"))
                    .onChanged { value in
                        guard interactive else { return }

                        if dragStartItemPos == nil {
                            let sx = Double(value.startLocation.x / max(1, W))
                            let sy = Double(value.startLocation.y / max(1, H))

                            if let hitEm = emojis.reversed().first(where: { hypot($0.x - sx, $0.y - sy) < 0.11 }) {
                                dragStartItemPos = (hitEm.id, true, hitEm.x, hitEm.y)
                                onSelect(hitEm.id)
                            } else if let hitCard = cards.reversed().first(where: {
                                let cardWFrac = baseCardFrac * $0.scale
                                let cardHFrac = cardWFrac * (664.0 / 420.0) * Double(W / max(1, H))
                                return abs($0.x - sx) <= cardWFrac * 0.58 && abs($0.y - sy) <= cardHFrac * 0.58
                            }) {
                                dragStartItemPos = (hitCard.id, false, hitCard.x, hitCard.y)
                                onSelect(hitCard.id)
                            } else {
                                onSelect(nil)
                                return
                            }
                        }

                        guard let start = dragStartItemPos else { return }
                        guard hypot(value.translation.width, value.translation.height) > 2.0 else { return }
                        let dx = Double(value.translation.width / max(1, W))
                        let dy = Double(value.translation.height / max(1, H))
                        let nx = min(max(0.06, start.x + dx), 0.94)
                        let ny = min(max(0.08, start.y + dy), 0.94)
                        if start.isEmoji {
                            onDragEmoji(start.id, nx, ny)
                        } else {
                            onDragCard(start.id, nx, ny)
                        }
                    }
                    .onEnded { _ in
                        dragStartItemPos = nil
                    }
            )
        }
    }

    @ViewBuilder
    private func floatingCardView(
        idx: Int,
        card: DepthCardItem,
        W: CGFloat,
        H: CGFloat,
        baseCardW: CGFloat,
        theta: Double
    ) -> some View {
        let normX = min(max(card.x, 0.06), 0.94)
        let normY = min(max(card.y, 0.08), 0.94)
        let edgeMarginX = min(normX, 1.0 - normX)
        let edgeMarginY = min(normY, 1.0 - normY)
        let dampX = min(max((edgeMarginX - 0.14) / 0.12, 0.25), 1.0)
        let dampY = min(max((edgeMarginY - 0.14) / 0.12, 0.35), 1.0)

        let idxD = Double(idx)
        let bobNorm = isLiveMotion ? sin(theta + idxD * 1.65) : 0.0
        let altitude = -bobNorm
        let floatY = CGFloat(isLiveMotion ? (bobNorm * 13.0 * Double(H / 844.0) * dampY) : 0.0)
        let floatX = CGFloat(isLiveMotion ? (cos(theta + idxD * 1.25) * 4.5 * Double(W / 390.0) * dampX) : 0.0)
        let floatTiltY = isLiveMotion ? (sin(theta + idxD * 1.15) * 5.2) : 0.0
        let floatTiltX = isLiveMotion ? (cos(theta + idxD * 0.95) * 3.8) : 0.0
        let floatRotZ = isLiveMotion ? (sin(theta + idxD * 1.40) * 1.6) : 0.0
        let twinkle = isLiveMotion ? (0.84 + 0.16 * sin(theta * 2.0 + idxD * 1.9)) : 1.0
        let glintSlide = isLiveMotion ? (0.065 * sin(theta + idxD * 1.35)) : 0.0
        let totalTiltY = card.tiltY + floatTiltY

        DepthLiquidMusicCard(
            card: card,
            artwork: artworks[card.track.id],
            baseRGB: cardRGB(for: card.track.id),
            liquidIntensity: liquidIntensity,
            glintIntensity: glintIntensity * twinkle,
            cardWidth: baseCardW * CGFloat(card.scale),
            isSelected: interactive && selectedItemId == card.id,
            floatAltitude: altitude,
            totalTiltY: totalTiltY,
            glintSlide: glintSlide
        )
        .rotationEffect(.degrees(card.rotateZ + floatRotZ))
        .rotation3DEffect(.degrees(totalTiltY), axis: (x: 0, y: 1, z: 0), perspective: 0.50)
        .rotation3DEffect(.degrees(card.tiltX + floatTiltX), axis: (x: 1, y: 0, z: 0), perspective: 0.50)
        .position(x: W * CGFloat(normX) + floatX, y: H * CGFloat(normY) + floatY)
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private func emojiLayer(inFront: Bool, W: CGFloat, H: CGFloat, phaseRad: Double, liveAmp: Double) -> some View {
        ForEach(emojis.filter { $0.inFrontOfSubject == inFront }) { em in
            let bob = CGFloat(sin(phaseRad + em.x * 6.0) * 3.0 * liveAmp)
            Text(em.emoji)
                .font(.system(size: W * 0.098 * CGFloat(em.scale)))
                .rotationEffect(.degrees(em.rotation))
                .shadow(color: .black.opacity(0.32), radius: 6, y: 3)
                .padding(4)
                .overlay(
                    Group {
                        if interactive && selectedItemId == em.id {
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(AuralysTheme.accentCyan, style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
                        }
                    }
                )
                .position(x: W * CGFloat(em.x), y: H * CGFloat(em.y) + bob)
                .allowsHitTesting(false)
        }
    }
}
