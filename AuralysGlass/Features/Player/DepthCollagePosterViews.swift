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

/// Canonical 210×332 Translucent Frosted Apple Liquid Glass × Spotify Flagship Music Card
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

    private static let canonicalW: CGFloat = 210
    private static let canonicalH: CGFloat = 332
    private static let spotifyEmerald = Color(red: 0.118, green: 0.843, blue: 0.376)

    private var totalDur: Double { max(60, card.track.durationSeconds) }
    private var elapsed: Double { totalDur * card.progressRatio }
    private var remain: Double { max(0, totalDur - elapsed) }

    var body: some View {
        let scaleFactor = cardWidth / Self.canonicalW
        let pad: CGFloat = 15
        let cornerR: CGFloat = 22
        let artSide: CGFloat = 176
        let topAlpha = 0.24 + (1.0 - liquidIntensity) * 0.42
        let botAlpha = 0.38 + (1.0 - liquidIntensity) * 0.36

        ZStack(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 0) {
                // Header: [Real Glossy Aurora Icon + Aurora] ... [LOSSLESS frosted pill]
                HStack(spacing: 4) {
                    Image("AuroraCardIcon")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 13, height: 13)
                    Text("Aurora")
                        .font(.system(size: 8.6, weight: .bold))
                        .foregroundStyle(.white.opacity(0.95))
                    Spacer()
                    Text("LOSSLESS")
                        .font(.system(size: 5.5, weight: .bold))
                        .tracking(0.5)
                        .foregroundStyle(.white.opacity(0.92))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.white.opacity(0.16), in: Capsule())
                }
                .frame(height: 14)

                Spacer().frame(height: 5)

                // Rounded Square Cover Art (176×176) centered with Hairline Glass Specular Ring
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
                    .frame(width: artSide, height: artSide)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.28), lineWidth: 0.7)
                    )
                    .shadow(color: .black.opacity(0.32), radius: 8, y: 4)
                    Spacer(minLength: 0)
                }

                Spacer().frame(height: 7)

                // Spotify Track Header Row: Bold Title + Artist + Emerald Green Checkmark Pill
                HStack(alignment: .center, spacing: 6) {
                    VStack(alignment: .leading, spacing: 1.2) {
                        Text(card.track.title)
                            .font(.system(size: 12.2, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text(card.track.artist)
                            .font(.system(size: 8.6, weight: .medium))
                            .foregroundStyle(.white.opacity(0.80))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 2)
                    Image(systemName: card.liked ? "checkmark.circle.fill" : "plus.circle")
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(card.liked ? Self.spotifyEmerald : .white.opacity(0.86))
                }
                .frame(height: 26)

                Spacer().frame(height: 5)

                // Spotify Precision Scrubber + Crisp Solid Pure-White Thumb + Tabular Timestamps
                VStack(spacing: 3) {
                    let barW = Self.canonicalW - pad * 2
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.28)).frame(height: 3.0)
                        let fillW = max(6, barW * CGFloat(card.progressRatio))
                        Capsule().fill(Color.white).frame(width: fillW, height: 3.0)
                        Circle().fill(Color.white)
                            .frame(width: 7.5, height: 7.5)
                            .offset(x: max(0, fillW - 3.75))
                    }
                    .frame(width: barW, height: 8)

                    HStack {
                        Text(Self.fmt(elapsed))
                        Spacer()
                        Text("-\(Self.fmt(remain))")
                    }
                    .font(.system(size: 6.7, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.76))
                }
                .frame(height: 18)

                Spacer().frame(height: 5)

                // Spotify Signature 5-Control Transport Bar (Shuffle + |◄ + White Circle Pause + ►| + Repeat)
                HStack {
                    VStack(spacing: 1.5) {
                        Image(systemName: "shuffle")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(Self.spotifyEmerald)
                        Circle().fill(Self.spotifyEmerald).frame(width: 2.5, height: 2.5)
                    }
                    Spacer()
                    Image(systemName: "backward.end.fill")
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundStyle(.white)
                    Spacer()
                    Circle()
                        .fill(Color.white)
                        .frame(width: 28, height: 28)
                        .overlay(
                            Image(systemName: "pause.fill")
                                .font(.system(size: 12, weight: .black))
                                .foregroundStyle(Color(red: 0.08, green: 0.09, blue: 0.12))
                        )
                        .shadow(color: .black.opacity(0.24), radius: 5, y: 2)
                    Spacer()
                    Image(systemName: "forward.end.fill")
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundStyle(.white)
                    Spacer()
                    Image(systemName: "repeat")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(.white.opacity(0.76))
                }
                .frame(height: 29)

                Spacer().frame(height: 5)

                // Clean Spotify Spatial Audio Footer Strip
                HStack(spacing: 4) {
                    Circle().fill(Self.spotifyEmerald).frame(width: 3.5, height: 3.5)
                    Text("Aurora Spatial Audio")
                        .font(.system(size: 6.3, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.74))
                    Spacer()
                    Image(systemName: "line.3.horizontal")
                        .font(.system(size: 7.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.70))
                }
                .frame(height: 9)
            }
            .padding(pad)
            .frame(width: Self.canonicalW, height: Self.canonicalH, alignment: .top)
            .background {
                ZStack {
                    // Genuine translucent iOS frosted glass backdrop blur refracting the real sky/photo behind the card!
                    RoundedRectangle(cornerRadius: cornerR, style: .continuous)
                        .fill(.ultraThinMaterial)
                        .opacity(0.55 + 0.45 * liquidIntensity)

                    // Sheer luminous pastel cover-mist tint
                    RoundedRectangle(cornerRadius: cornerR, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color(red: baseRGB.r, green: baseRGB.g, blue: baseRGB.b).opacity(topAlpha),
                                    Color(red: baseRGB.r * 0.62, green: baseRGB.g * 0.62, blue: baseRGB.b * 0.66).opacity(botAlpha)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )

                    // Subtle bottom scrim for crisp Spotify button legibility over bright daylight clouds
                    RoundedRectangle(cornerRadius: cornerR, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [.clear, .black.opacity(0.24)],
                                startPoint: UnitPoint(x: 0.5, y: 0.56),
                                endPoint: .bottom
                            )
                        )

                    // Crystalline Apple Liquid Glass specular sheen sweep
                    RoundedRectangle(cornerRadius: cornerR, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    .white.opacity(0.38 * liquidIntensity),
                                    .white.opacity(0.12 * liquidIntensity),
                                    .clear,
                                    .white.opacity(0.14 * liquidIntensity)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                }
            }
            // Thick Apple Liquid Glass dual-rim specular bevel (inner frosted halo + outer luminous edge)
            .overlay(
                RoundedRectangle(cornerRadius: cornerR - 1.5, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.18 * liquidIntensity), lineWidth: 2.0)
                    .padding(1.5)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerR, style: .continuous)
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
            )
            .overlay(
                Group {
                    if isSelected {
                        RoundedRectangle(cornerRadius: cornerR + 3, style: .continuous)
                            .stroke(AuralysTheme.accentCyan, style: StrokeStyle(lineWidth: 1.8, dash: [6, 4]))
                    }
                }
            )
            // Dynamic Dual-Layer Feathered 3D Floating Shadow (shifts opposite tiltY & softens with levitation altitude!)
            .shadow(
                color: .black.opacity(min(max(0.42 - floatAltitude * 0.07, 0.25), 0.50)),
                radius: CGFloat(20.0 + floatAltitude * 4.0),
                x: CGFloat(-sin(totalTiltY * Double.pi / 180.0) * 14.0),
                y: CGFloat(13.0 + floatAltitude * 4.0)
            )
            .shadow(
                color: .black.opacity(min(max(0.18 - floatAltitude * 0.03, 0.10), 0.24)),
                radius: 5,
                x: CGFloat(-sin(totalTiltY * Double.pi / 180.0) * 4.0),
                y: 4
            )

            // True Photographic Anamorphic Optical Lens Flare on Top-Left Glass Shoulder (ZERO Gemini diamond!)
            if glintIntensity > 0.04 {
                OpticalLensFlareView(size: 134, intensity: glintIntensity)
                    .offset(x: -54, y: -54)
            }
        }
        .frame(width: Self.canonicalW, height: Self.canonicalH)
        .scaleEffect(scaleFactor)
        .frame(width: cardWidth, height: cardWidth * (Self.canonicalH / Self.canonicalW))
    }

    private static func fmt(_ sec: Double) -> String {
        let total = max(0, Int(sec.rounded(.down)))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

/// Complete Interactive 3D Translucent Depth Collage Poster Canvas:
/// - Genuine `.ultraThinMaterial` frosted translucent 3D Spotify Liquid Glass cards
/// - Photographic anamorphic optical lens flare
/// - Floating-Panels-Only 3D Live Photo Levitation (background photo, AI subject cutout & watermark stay 100% STATIC
///   so screen composition is NEVER distorted; ONLY the 1–5 3D glass panels gently float with dynamic soft shadows!)
/// - Grab-point-preserving relative DragGesture (zero teleporting!)
/// - Real Glossy Transparent+Fog Aurora App Icon Watermark at TOP-CENTER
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
    let showWatermark: Bool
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

            ZStack {
                // 1. Background Photo — 100% STATIC (ZERO zoom, ZERO drift, ZERO screen distortion!)
                if let customBG {
                    Color.clear
                        .overlay {
                            Image(uiImage: customBG)
                                .resizable()
                                .scaledToFill()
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
                    colors: [.black.opacity(0.10), .clear, .black.opacity(0.24)],
                    startPoint: .top,
                    endPoint: .bottom
                )

                // 2. Behind-Subject Emoji Stickers
                emojiLayer(inFront: false, W: W, H: H, phaseRad: theta, liveAmp: liveFactor)

                // 3. 1–5 Floating 3D Translucent Liquid Glass Spotify Music Cards (ONLY these animate!)
                ForEach(Array(cards.enumerated()), id: \.element.id) { idx, card in
                    let normX = min(max(card.x, 0.06), 0.94)
                    let normY = min(max(card.y, 0.08), 0.94)
                    let edgeMarginX = min(normX, 1.0 - normX)
                    let edgeMarginY = min(normY, 1.0 - normY)
                    let dampX = min(max((edgeMarginX - 0.14) / 0.12, 0.25), 1.0)
                    let dampY = min(max((edgeMarginY - 0.14) / 0.12, 0.35), 1.0)

                    let bobNorm = isLiveMotion ? sin(theta + Double(idx) * 1.65) : 0.0
                    let altitude = -bobNorm
                    let floatY = CGFloat(isLiveMotion ? (bobNorm * 20.0 * Double(H / 1920.0) * dampY) : 0.0)
                    let floatX = CGFloat(isLiveMotion ? (cos(theta + Double(idx) * 1.25) * 6.0 * Double(W / 1080.0) * dampX) : 0.0)
                    let floatTiltY = isLiveMotion ? (sin(theta + Double(idx) * 1.15) * 6.2) : 0.0
                    let floatTiltX = isLiveMotion ? (cos(theta + Double(idx) * 0.95) * 4.4) : 0.0
                    let floatRotZ = isLiveMotion ? (sin(theta + Double(idx) * 1.40) * 2.0) : 0.0
                    let twinkle = isLiveMotion ? (0.84 + 0.16 * sin(theta * 2.0 + Double(idx) * 1.9)) : 1.0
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
                        totalTiltY: totalTiltY
                    )
                    .rotationEffect(.degrees(card.rotateZ + floatRotZ))
                    .rotation3DEffect(.degrees(totalTiltY), axis: (x: 0, y: 1, z: 0), perspective: 0.50)
                    .rotation3DEffect(.degrees(card.tiltX + floatTiltX), axis: (x: 1, y: 0, z: 0), perspective: 0.50)
                    .position(x: W * CGFloat(normX) + floatX, y: H * CGFloat(normY) + floatY)
                    .allowsHitTesting(false)
                }

                // 4. Refined Apple Vision Foreground Subject Cutout — 100% STATIC (pixel-locked to background!)
                if subjectPopOut, let subjectCutout {
                    Color.clear
                        .overlay {
                            Image(uiImage: subjectCutout)
                                .resizable()
                                .scaledToFill()
                        }
                        .clipped()
                        .shadow(
                            color: .black.opacity(0.48 * subjectDepthShadow),
                            radius: CGFloat(13 * subjectDepthShadow),
                            y: CGFloat(5 * subjectDepthShadow)
                        )
                        .allowsHitTesting(false)
                }

                // 5. Front-of-Subject Emoji Stickers
                emojiLayer(inFront: true, W: W, H: H, phaseRad: theta, liveAmp: liveFactor)

                // 6. Real Transparent+Fog Aurora App Icon Watermark at TOP-CENTER (clamped for all aspects!)
                if showWatermark {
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
