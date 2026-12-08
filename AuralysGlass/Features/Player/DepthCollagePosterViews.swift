import SwiftUI
import UIKit

enum DepthLayoutPreset: String, CaseIterable, Identifiable {
    case viralFloat = "Viral 3D"
    case diagonalCascade = "Diagonal"
    case crownArc = "Crown Arc"
    case dualSide = "Sisi"

    var id: String { rawValue }
}

struct DepthCardItem: Identifiable, Equatable {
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

    static func buildDefaults(tracks: [Track], preset: DepthLayoutPreset) -> [DepthCardItem] {
        let safe = Array(tracks.prefix(5))
        guard !safe.isEmpty else { return [] }
        let slots: [(Double, Double, Double, Double, Double, Double)]
        switch preset {
        case .viralFloat:
            switch safe.count {
            case 1: slots = [(0.50, 0.44, 1.12, 4, -10, -4)]
            case 2: slots = [(0.24, 0.34, 0.98, 5, 16, -7.5), (0.77, 0.31, 0.98, 4, -16, 7)]
            case 3: slots = [(0.22, 0.35, 0.96, 4, 16, -7), (0.78, 0.31, 0.98, 5, -16, 6.5), (0.21, 0.75, 0.92, -4, 14, -9.5)]
            case 4: slots = [(0.22, 0.30, 0.92, 5, 16, -7.5), (0.78, 0.27, 0.92, 5, -16, 7), (0.21, 0.72, 0.90, -4, 15, -6.5), (0.79, 0.70, 0.90, -4, -15, 6.5)]
            default: slots = [(0.50, 0.19, 0.78, 8, 0, 0), (0.20, 0.35, 0.86, 4, 18, -8.5), (0.80, 0.33, 0.86, 4, -18, 8), (0.20, 0.74, 0.86, -4, 16, -7), (0.80, 0.73, 0.86, -4, -16, 7)]
            }
        case .diagonalCascade:
            switch safe.count {
            case 1: slots = [(0.50, 0.45, 1.10, 6, 12, -6)]
            case 2: slots = [(0.27, 0.29, 0.96, 6, 15, -9), (0.74, 0.67, 0.96, -5, -15, 8)]
            case 3: slots = [(0.23, 0.24, 0.90, 6, 16, -10), (0.76, 0.46, 0.92, 2, -16, 8), (0.24, 0.74, 0.90, -6, 15, -8)]
            case 4: slots = [(0.22, 0.22, 0.86, 6, 17, -11), (0.76, 0.36, 0.88, 4, -17, 9), (0.24, 0.61, 0.88, -3, 16, -9), (0.78, 0.77, 0.86, -6, -16, 10)]
            default: slots = [(0.21, 0.20, 0.80, 7, 17, -11), (0.77, 0.28, 0.82, 5, -17, 9), (0.21, 0.50, 0.82, 0, 16, -7), (0.79, 0.60, 0.82, -3, -16, 8), (0.25, 0.80, 0.80, -6, 15, -10)]
            }
        case .crownArc:
            switch safe.count {
            case 1: slots = [(0.50, 0.32, 1.06, 8, 0, 0)]
            case 2: slots = [(0.25, 0.29, 0.96, 6, 16, -11), (0.75, 0.29, 0.96, 6, -16, 11)]
            case 3: slots = [(0.20, 0.34, 0.90, 5, 18, -13), (0.50, 0.21, 0.92, 8, 0, 0), (0.80, 0.34, 0.90, 5, -18, 13)]
            case 4: slots = [(0.19, 0.42, 0.85, 4, 19, -15), (0.37, 0.22, 0.86, 7, 10, -6), (0.63, 0.22, 0.86, 7, -10, 6), (0.81, 0.42, 0.85, 4, -19, 15)]
            default: slots = [(0.18, 0.48, 0.80, 3, 20, -16), (0.29, 0.25, 0.82, 6, 12, -9), (0.50, 0.18, 0.82, 8, 0, 0), (0.71, 0.25, 0.82, 6, -12, 9), (0.82, 0.48, 0.80, 3, -20, 16)]
            }
        case .dualSide:
            switch safe.count {
            case 1: slots = [(0.74, 0.44, 1.05, 4, -16, 6)]
            case 2: slots = [(0.21, 0.48, 0.98, 2, 18, -6), (0.79, 0.48, 0.98, 2, -18, 6)]
            case 3: slots = [(0.20, 0.32, 0.92, 4, 18, -6), (0.20, 0.70, 0.90, -4, 17, -4), (0.80, 0.48, 0.96, 2, -18, 6)]
            case 4: slots = [(0.20, 0.30, 0.88, 4, 18, -5), (0.20, 0.69, 0.88, -4, 17, -4), (0.80, 0.30, 0.88, 4, -18, 5), (0.80, 0.69, 0.88, -4, -17, 4)]
            default: slots = [(0.19, 0.25, 0.80, 5, 18, -6), (0.19, 0.54, 0.80, 0, 18, -4), (0.19, 0.81, 0.78, -5, 17, -5), (0.81, 0.34, 0.86, 4, -18, 6), (0.81, 0.70, 0.86, -4, -18, 5)]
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

struct PosterEmojiItem: Identifiable, Equatable {
    let id: String
    let emoji: String
    var x: Double
    var y: Double
    var scale: Double
    var rotation: Double
    var inFrontOfSubject: Bool
}

/// Crisp 4-point specular optical star glint placed on the top-left glass corner of each 3D floating card.
struct FourPointStarGlintView: View {
    let size: CGFloat
    let intensity: Double

    var body: some View {
        ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        colors: [.white.opacity(0.92 * intensity), .white.opacity(0.32 * intensity), .clear],
                        center: .center,
                        startRadius: 0,
                        endRadius: size * 0.42
                    )
                )
                .frame(width: size * 0.85, height: size * 0.85)

            ForEach([0.0, 90.0], id: \.self) { angle in
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [.clear, .white.opacity(0.95 * intensity), .clear],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: size, height: max(1.2, size * 0.055))
                    .rotationEffect(.degrees(angle + 16))
            }

            ForEach([45.0, 135.0], id: \.self) { angle in
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [.clear, .white.opacity(0.55 * intensity), .clear],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: size * 0.56, height: max(0.9, size * 0.036))
                    .rotationEffect(.degrees(angle + 16))
            }
        }
        .allowsHitTesting(false)
    }
}

/// Viral Reference-Faithful Floating 3D Liquid Glass Music Player Card (1–5 cards per poster).
struct DepthLiquidMusicCard: View {
    let card: DepthCardItem
    let artwork: UIImage?
    let theme: PosterCardTheme
    let liquidIntensity: Double
    let glintIntensity: Double
    let cardWidth: CGFloat
    let isSelected: Bool

    private var totalDur: Double { max(60, card.track.durationSeconds) }
    private var elapsed: Double { totalDur * card.progressRatio }
    private var remain: Double { max(0, totalDur - elapsed) }

    var body: some View {
        let cardHeight = cardWidth * (664.0 / 420.0)
        let pad = cardWidth * 0.076
        let cornerR = cardWidth * 0.105

        ZStack(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: cardWidth * 0.04) {
                // Header: [Aurora Icon + Aurora] ... [•••]
                HStack {
                    HStack(spacing: 3) {
                        AuroraTransparentWatermarkIcon(size: cardWidth * 0.068, monochrome: true)
                        Text("Aurora")
                            .font(.system(size: cardWidth * 0.045, weight: .bold, design: .default))
                            .foregroundStyle(.white.opacity(0.92))
                    }
                    Spacer()
                    Image(systemName: "ellipsis")
                        .font(.system(size: cardWidth * 0.045, weight: .bold))
                        .foregroundStyle(.white.opacity(0.76))
                }

                // Rounded Square Cover Art
                Group {
                    if let artwork {
                        Image(uiImage: artwork)
                            .resizable()
                            .scaledToFill()
                    } else {
                        Color.white.opacity(0.14)
                            .overlay(
                                Image(systemName: "music.note")
                                    .font(.system(size: cardWidth * 0.14))
                                    .foregroundStyle(.white.opacity(0.75))
                            )
                    }
                }
                .frame(width: cardWidth - pad * 2, height: cardWidth - pad * 2)
                .clipShape(RoundedRectangle(cornerRadius: cardWidth * 0.062, style: .continuous))
                .shadow(color: .black.opacity(0.32), radius: 6, y: 3)

                // Title + Artist + Heart
                HStack(alignment: .center, spacing: 4) {
                    VStack(alignment: .leading, spacing: 1.5) {
                        Text(card.track.title)
                            .font(.system(size: cardWidth * 0.066, weight: .bold, design: .default))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text(card.track.artist)
                            .font(.system(size: cardWidth * 0.045, weight: .medium))
                            .foregroundStyle(.white.opacity(0.72))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 2)
                    Image(systemName: card.liked ? "heart.fill" : "heart")
                        .font(.system(size: cardWidth * 0.056, weight: .semibold))
                        .foregroundStyle(card.liked ? AuralysTheme.accentRose : .white.opacity(0.88))
                }

                // Matte White Scrubber + Circular Dot + Timestamps
                VStack(spacing: 2.5) {
                    GeometryReader { geo in
                        let fillW = max(5, geo.size.width * card.progressRatio)
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.26))
                                .frame(height: max(2.2, cardWidth * 0.013))
                            Capsule().fill(Color.white)
                                .frame(width: fillW, height: max(2.2, cardWidth * 0.013))
                            Circle().fill(Color.white)
                                .frame(width: max(4.5, cardWidth * 0.030), height: max(4.5, cardWidth * 0.030))
                                .offset(x: max(0, fillW - max(2.2, cardWidth * 0.015)))
                        }
                        .frame(maxHeight: .infinity)
                    }
                    .frame(height: max(6, cardWidth * 0.034))

                    HStack {
                        Text(Self.fmt(elapsed))
                        Spacer()
                        Text("-\(Self.fmt(remain))")
                    }
                    .font(.system(size: cardWidth * 0.033, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.68))
                }

                // Transport Controls << || >>
                HStack(spacing: cardWidth * 0.14) {
                    Image(systemName: "backward.fill")
                    Image(systemName: "pause.fill")
                        .font(.system(size: cardWidth * 0.088, weight: .bold))
                    Image(systemName: "forward.fill")
                }
                .font(.system(size: cardWidth * 0.064, weight: .bold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)

                // Tiny Bottom Volume Bar (signature detail!)
                HStack(spacing: 4) {
                    Image(systemName: "speaker.fill")
                        .font(.system(size: cardWidth * 0.028))
                        .foregroundStyle(.white.opacity(0.55))
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.22))
                            .frame(height: max(1.6, cardWidth * 0.009))
                        Capsule().fill(Color.white.opacity(0.74))
                            .frame(width: (cardWidth - pad * 2 - 22) * 0.62, height: max(1.6, cardWidth * 0.009))
                    }
                    Image(systemName: "speaker.wave.3.fill")
                        .font(.system(size: cardWidth * 0.028))
                        .foregroundStyle(.white.opacity(0.55))
                }
            }
            .padding(pad)
            .frame(width: cardWidth, height: cardHeight, alignment: .top)
            .background {
                ZStack {
                    RoundedRectangle(cornerRadius: cornerR, style: .continuous)
                        .fill(theme.fillColor.opacity(0.66 + (1.0 - liquidIntensity) * 0.24))
                    RoundedRectangle(cornerRadius: cornerR, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    .white.opacity(0.32 * liquidIntensity),
                                    .white.opacity(0.06 * liquidIntensity),
                                    .clear,
                                    .white.opacity(0.12 * liquidIntensity)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: cornerR, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                .white.opacity(0.55 + 0.35 * liquidIntensity),
                                .white.opacity(0.22),
                                .white.opacity(0.40)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: isSelected ? 2.0 : 1.15
                    )
            )
            .overlay(
                Group {
                    if isSelected {
                        RoundedRectangle(cornerRadius: cornerR + 2, style: .continuous)
                            .stroke(AuralysTheme.accentCyan, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                    }
                }
            )
            .shadow(color: .black.opacity(0.44), radius: 14, y: 7)

            // Signature 4-point specular corner glint right on top-left curve!
            if glintIntensity > 0.02 {
                FourPointStarGlintView(size: cardWidth * 0.30, intensity: glintIntensity)
                    .offset(x: -cardWidth * 0.08, y: -cardWidth * 0.08)
            }
        }
    }

    private static func fmt(_ sec: Double) -> String {
        let total = max(0, Int(sec.rounded(.down)))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

/// Complete Interactive 3D Depth Collage Poster Canvas (1-5 Draggable Cards + Emoji + Apple Vision Subject Pop-Out)
struct DepthCollagePosterCanvas: View {
    let aspect: LyricStoryAspect
    let customBG: UIImage?
    let subjectCutout: UIImage?
    let cards: [DepthCardItem]
    let emojis: [PosterEmojiItem]
    let artworks: [String: UIImage]
    let cardTheme: PosterCardTheme
    let bgBlur: Double
    let liquidIntensity: Double
    let glintIntensity: Double
    let subjectDepthShadow: Double
    let subjectPopOut: Bool
    let animPhase: Double
    let selectedItemId: String?
    let interactive: Bool
    let onSelect: (String?) -> Void
    let onDragCard: (String, Double, Double) -> Void
    let onDragEmoji: (String, Double, Double) -> Void

    var body: some View {
        GeometryReader { geo in
            let W = geo.size.width
            let H = geo.size.height
            let baseCardW = aspect == .square1x1 ? W * 0.29 : (aspect == .feed4x5 ? W * 0.33 : W * 0.37)
            let phaseRad = animPhase * Double.pi * 2.0
            let clampedPhase = min(max(animPhase, 0.0), 1.0)
            let liveAmp: Double = sin(clampedPhase * Double.pi)

            ZStack {
                // 1. Background Photo or Moody Atmospheric Sky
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
                            Color(red: 0.30, green: 0.36, blue: 0.48),
                            Color(red: 0.56, green: 0.62, blue: 0.72),
                            Color(red: 0.18, green: 0.21, blue: 0.27)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }

                // Subtle edge vignette
                LinearGradient(
                    colors: [.black.opacity(0.16), .clear, .black.opacity(0.32)],
                    startPoint: .top,
                    endPoint: .bottom
                )

                // 2. Behind-Subject Emoji Stickers
                emojiLayer(inFront: false, W: W, H: H, phaseRad: phaseRad, liveAmp: liveAmp)

                // 3. 1-5 Floating 3D Liquid Glass Music Cards
                ForEach(Array(cards.enumerated()), id: \.element.id) { idx, card in
                    let floatY = sin(phaseRad + Double(idx) * 1.45) * 4.5 * liveAmp
                    let floatTiltY = cos(phaseRad + Double(idx) * 1.1) * 2.6 * liveAmp
                    let floatTiltX = sin(phaseRad + Double(idx) * 0.9) * 1.8 * liveAmp
                    let twinkle = liveAmp > 0 ? (0.78 + 0.22 * sin(phaseRad * 2.0 + Double(idx) * 1.9)) : 1.0

                    DepthLiquidMusicCard(
                        card: card,
                        artwork: artworks[card.track.id],
                        theme: cardTheme,
                        liquidIntensity: liquidIntensity,
                        glintIntensity: glintIntensity * twinkle,
                        cardWidth: baseCardW * CGFloat(card.scale),
                        isSelected: interactive && selectedItemId == card.id
                    )
                    .rotation3DEffect(.degrees(card.tiltX + floatTiltX), axis: (x: 1, y: 0, z: 0), perspective: 0.48)
                    .rotation3DEffect(.degrees(card.tiltY + floatTiltY), axis: (x: 0, y: 1, z: 0), perspective: 0.48)
                    .rotationEffect(.degrees(card.rotateZ))
                    .position(x: W * card.x, y: H * card.y + floatY)
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                guard interactive else { return }
                                onSelect(card.id)
                                let nx = min(max(0.06, Double(value.location.x / max(1, W))), 0.94)
                                let ny = min(max(0.06, Double(value.location.y / max(1, H))), 0.94)
                                onDragCard(card.id, nx, ny)
                            }
                    )
                }

                // 4. Apple Vision Foreground Subject Cutout (Pops cleanly IN FRONT of the 3D cards!)
                if subjectPopOut, let subjectCutout {
                    Color.clear
                        .overlay {
                            Image(uiImage: subjectCutout)
                                .resizable()
                                .scaledToFill()
                        }
                        .clipped()
                        .shadow(
                            color: .black.opacity(0.54 * subjectDepthShadow),
                            radius: CGFloat(14 * subjectDepthShadow),
                            y: CGFloat(5 * subjectDepthShadow)
                        )
                        .allowsHitTesting(false)
                }

                // 5. Front-of-Subject Emoji Stickers
                emojiLayer(inFront: true, W: W, H: H, phaseRad: phaseRad, liveAmp: liveAmp)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                if interactive { onSelect(nil) }
            }
        }
    }

    @ViewBuilder
    private func emojiLayer(inFront: Bool, W: CGFloat, H: CGFloat, phaseRad: Double, liveAmp: Double) -> some View {
        ForEach(emojis.filter { $0.inFrontOfSubject == inFront }) { em in
            let bob = sin(phaseRad + em.x * 6.0) * 3.0 * liveAmp
            Text(em.emoji)
                .font(.system(size: W * 0.095 * CGFloat(em.scale)))
                .rotationEffect(.degrees(em.rotation))
                .shadow(color: .black.opacity(0.35), radius: 6, y: 3)
                .padding(4)
                .overlay(
                    Group {
                        if interactive && selectedItemId == em.id {
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(AuralysTheme.accentCyan, style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
                        }
                    }
                )
                .position(x: W * em.x, y: H * em.y + bob)
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            guard interactive else { return }
                            onSelect(em.id)
                            let nx = min(max(0.05, Double(value.location.x / max(1, W))), 0.95)
                            let ny = min(max(0.05, Double(value.location.y / max(1, H))), 0.95)
                            onDragEmoji(em.id, nx, ny)
                        }
                )
        }
    }
}
