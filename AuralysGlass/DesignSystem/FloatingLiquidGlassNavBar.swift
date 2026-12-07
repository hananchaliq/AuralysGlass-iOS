import SwiftUI

private struct NavTrackWidthKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        let next = nextValue()
        if next > 10 { value = next }
    }
}

/// 3-Layer iOS 26/27 Optical Liquid Glass Bottom Dock (1:1 port of `liquid-nav` + Reference Video):
/// - Layer 1a (Sibling behind): Live hardware CoreAnimation `HardwareGlassBackdrop` (`blur: 7px`, live feed visible!)
/// - Layer 1b + Layer 2 (Pure SwiftUI): `rgba(22,22,28,38%)` tint + depth + `152deg` 1px Apple rim + resting pill + 4 vector tabs
/// - Layer 3 (Metal `.layerEffect(auroraLiquidLoupe)` on the pure-SwiftUI navbar container):
///   114x80 overflowing Snell's Law + RGB Chromatic Aberration loupe ON TOP of the rim, icons & labels — zero UIKit conflict!
struct FloatingLiquidGlassBottomDock: View {
    @Binding var selectedTab: AppTab
    let physics: LiquidLoupePhysics
    let onExpandPlayer: () -> Void

    @Environment(AudioPlayerEngine.self) private var player
    @Environment(LiquidGlassConfig.self) private var glassConfig

    private let tabs = AppTab.allCases

    var body: some View {
        VStack(spacing: 10) {
            if let track = player.currentTrack {
                GlassMiniPlayerBar(track: track, onTapExpand: onExpandPlayer)
                    .frame(maxWidth: 368)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            liquidGlassNavbar
                .frame(maxWidth: 368)
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 6)
        .animation(AuralysTheme.glassSpring, value: player.currentTrack?.id)
    }

    // MARK: - 3-Layer Optical Liquid Glass Navbar

    private var liquidGlassNavbar: some View {
        let hBleed = LiquidLoupePhysics.horizontalBleed
        let vBleed = LiquidLoupePhysics.verticalBleed

        return ZStack {
            // Layer 1a (OUTSIDE .layerEffect!): Real Live Hardware CoreAnimation Blur + Drop Shadows
            HardwareGlassBackdrop(blurRadius: glassConfig.barBlur, overLight: glassConfig.overLight)
                .clipShape(Capsule())
                .frame(height: LiquidLoupePhysics.barHeight)
                .shadow(
                    color: Color.black.opacity(glassConfig.overLight ? 0.16 : 0.50),
                    radius: 23,
                    x: 0,
                    y: 12
                )
                .shadow(
                    color: Color.black.opacity(glassConfig.overLight ? 0.08 : 0.30),
                    radius: 7,
                    x: 0,
                    y: 4
                )
                .allowsHitTesting(false)

            // Layer 1b + Layer 2 + Layer 3 (PURE SWIFTUI ONLY -> Zero platform-view conflict!)
            // Bleed padding gives the overflowing 114x80 Metal Liquid Loupe room above/below the 62pt bar!
            pureSwiftUIOverlayAndTabs
                .frame(height: LiquidLoupePhysics.barHeight)
                .padding(.horizontal, hBleed)
                .padding(.vertical, vBleed)
                .layerEffect(
                    ShaderLibrary.auroraLiquidLoupe(
                        .float2(
                            Float(physics.loupeCenterInNavContainer.x),
                            Float(physics.loupeCenterInNavContainer.y)
                        ),
                        .float2(
                            Float(physics.loupeScale.width),
                            Float(physics.loupeScale.height)
                        ),
                        .float(Float(glassConfig.bezelWidth)),
                        .float(Float(glassConfig.refraction)),
                        .float(Float(glassConfig.chromatic)),
                        .float(Float(physics.clampedMorph)),
                        .float(glassConfig.overLight ? 1.0 : 0.0)
                    ),
                    maxSampleOffset: CGSize(width: 80, height: 80),
                    isEnabled: physics.clampedMorph > 0.003
                )
                .padding(.horizontal, -hBleed)
                .padding(.vertical, -vBleed)
        }
        .frame(height: LiquidLoupePhysics.barHeight)
        .onPreferenceChange(NavTrackWidthKey.self) { width in
            physics.updateTrackWidth(width)
        }
    }

    private var pureSwiftUIOverlayAndTabs: some View {
        let inactiveColor = glassConfig.overLight
            ? Color(red: 15.0 / 255.0, green: 23.0 / 255.0, blue: 42.0 / 255.0).opacity(0.56)
            : Color.white.opacity(0.64)
        let activeColor = glassConfig.overLight
            ? Color(red: 11.0 / 255.0, green: 13.0 / 255.0, blue: 20.0 / 255.0)
            : Color.white
        let restPillColor = glassConfig.overLight
            ? Color.white.opacity(0.56)
            : Color.white.opacity(0.16)

        return ZStack {
            // Layer 1b: Exact `liquid-nav` tintOpacity (38%), top-to-bottom depth & crisp 152deg 1px rim
            LiquidBarGlassOverlay(
                shape: Capsule(),
                tintOpacity: glassConfig.tintOpacity / 100.0,
                overLight: glassConfig.overLight
            )
            .allowsHitTesting(false)

            // Layer 2: Exact 56pt Track (`4pt` inset left/right, `3pt` top/bottom)
            GeometryReader { trackGeo in
                let tabW = max(1, trackGeo.size.width / CGFloat(tabs.count))

                ZStack(alignment: .leading) {
                    // Borderless resting active pill (melts smoothly into the overflowing Liquid Loupe!)
                    Capsule()
                        .fill(restPillColor)
                        .frame(width: tabW, height: trackGeo.size.height)
                        .scaleEffect(
                            x: physics.restPillScale.width,
                            y: physics.restPillScale.height,
                            anchor: .center
                        )
                        .offset(x: physics.pos)
                        .opacity(physics.restPillOpacity)
                        .allowsHitTesting(false)

                    // 4 Crisp Navigation Items (Exact custom vector icons ported from liquid-nav)
                    HStack(spacing: 0) {
                        ForEach(Array(tabs.enumerated()), id: \.element.id) { idx, tab in
                            let isHighlighted = (physics.hoveredIndex ?? physics.activeIndex) == idx
                            let isLensHover = physics.hoveredIndex == idx
                            let fgColor = isHighlighted ? activeColor : inactiveColor

                            VStack(spacing: 2.5) {
                                AuroraTabIcon(
                                    tab: tab,
                                    isActive: isHighlighted,
                                    tint: fgColor
                                )

                                Text(glassConfig.label(for: idx))
                                    .font(.system(size: 10.75, weight: isHighlighted ? .semibold : .medium))
                                    .tracking(-0.1)
                                    .foregroundStyle(fgColor)
                                    .lineLimit(1)
                            }
                            .scaleEffect(isLensHover ? 1.06 : 1.0)
                            .animation(.spring(response: 0.22, dampingFraction: 0.78), value: isLensHover)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .contentShape(Rectangle())
                            .accessibilityElement(children: .combine)
                            .accessibilityLabel(glassConfig.label(for: idx))
                            .accessibilityAddTraits(isHighlighted ? [.isButton, .isSelected] : [.isButton])
                        }
                    }
                }
                .contentShape(Capsule())
                .gesture(
                    DragGesture(minimumDistance: 0, coordinateSpace: .local)
                        .onChanged { value in
                            physics.handleDragChanged(localX: value.location.x) { hoveredIdx in
                                Haptics.selection()
                                if tabs.indices.contains(hoveredIdx) && selectedTab != tabs[hoveredIdx] {
                                    selectedTab = tabs[hoveredIdx]
                                }
                            }
                        }
                        .onEnded { value in
                            physics.handleDragEnded(localX: value.location.x) { targetIdx in
                                if tabs.indices.contains(targetIdx) {
                                    if selectedTab != tabs[targetIdx] {
                                        Haptics.selection()
                                        selectedTab = tabs[targetIdx]
                                    } else {
                                        Haptics.light()
                                    }
                                }
                            }
                        }
                )
                .background(
                    Color.clear.preference(key: NavTrackWidthKey.self, value: trackGeo.size.width)
                )
            }
            .frame(height: 56)
            .padding(.horizontal, LiquidLoupePhysics.barHorizontalInset)
        }
    }
}

/// Exact CSS `.ios-bar-glass` surface: tintOpacity (`rgba(22,22,28,0.38)`), top-to-bottom glass depth,
/// subtle inner shadow, and crisp 1px `152deg` diagonal Apple specular rim.
struct LiquidBarGlassOverlay<S: InsettableShape>: View {
    let shape: S
    let tintOpacity: Double
    let overLight: Bool

    var body: some View {
        let baseTint: Color = overLight
            ? Color(red: 246.0 / 255.0, green: 248.0 / 255.0, blue: 252.0 / 255.0).opacity(tintOpacity)
            : Color(red: 22.0 / 255.0, green: 22.0 / 255.0, blue: 28.0 / 255.0).opacity(tintOpacity)

        ZStack {
            shape.fill(baseTint)

            // `.ios-bar-glass::before` subtle top-to-bottom depth
            shape.fill(
                LinearGradient(
                    stops: overLight
                        ? [
                            .init(color: Color.white.opacity(0.24), location: 0.0),
                            .init(color: Color.white.opacity(0.04), location: 0.40),
                            .init(color: Color.black.opacity(0.04), location: 0.85),
                            .init(color: Color.white.opacity(0.12), location: 1.0)
                        ]
                        : [
                            .init(color: Color.white.opacity(0.08), location: 0.0),
                            .init(color: Color.white.opacity(0.01), location: 0.35),
                            .init(color: Color.black.opacity(0.08), location: 0.78),
                            .init(color: Color.white.opacity(0.04), location: 1.0)
                        ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )

            // `.ios-bar-glass::after` crisp 1px 152deg diagonal Apple specular rim
            shape.strokeBorder(
                LinearGradient(
                    stops: overLight
                        ? [
                            .init(color: Color.white.opacity(0.96), location: 0.0),
                            .init(color: Color.white.opacity(0.40), location: 0.22),
                            .init(color: Color(red: 15.0 / 255.0, green: 23.0 / 255.0, blue: 42.0 / 255.0).opacity(0.18), location: 0.46),
                            .init(color: Color.white.opacity(0.25), location: 0.68),
                            .init(color: Color.white.opacity(0.92), location: 1.0)
                        ]
                        : [
                            .init(color: Color.white.opacity(0.56), location: 0.0),
                            .init(color: Color.white.opacity(0.28), location: 0.26),
                            .init(color: Color.white.opacity(0.22), location: 0.50),
                            .init(color: Color.white.opacity(0.28), location: 0.74),
                            .init(color: Color.white.opacity(0.52), location: 1.0)
                        ],
                    startPoint: UnitPoint(x: 0.26, y: 0.0),
                    endPoint: UnitPoint(x: 0.74, y: 1.0)
                ),
                lineWidth: 1.0
            )
        }
    }
}

struct GlassMiniPlayerBar: View {
    let track: Track
    let onTapExpand: () -> Void

    @Environment(AudioPlayerEngine.self) private var player
    @Environment(LiquidGlassConfig.self) private var glassConfig
    @State private var swipeOffsetX: CGFloat = 0

    private var progress: Double {
        guard player.duration > 0 else { return 0 }
        return min(max(player.currentTime / player.duration, 0), 1)
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
        let primaryFG: Color = glassConfig.overLight
            ? Color(red: 11.0 / 255.0, green: 13.0 / 255.0, blue: 20.0 / 255.0)
            : .white
        let secondaryFG: Color = glassConfig.overLight
            ? Color(red: 15.0 / 255.0, green: 23.0 / 255.0, blue: 42.0 / 255.0).opacity(0.65)
            : AuralysTheme.textSecondary

        VStack(spacing: 0) {
            HStack(spacing: 11) {
                CachedArtworkView(url: track.thumbnailURL, cornerRadius: 10, maxPixelSize: 160)
                    .frame(width: 44, height: 44)

                VStack(alignment: .leading, spacing: 2) {
                    MarqueeText(
                        text: track.title,
                        font: .subheadline.weight(.semibold),
                        color: primaryFG
                    )

                    Text(track.artist)
                        .font(.caption)
                        .foregroundStyle(secondaryFG)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                // Heart (Like Synced) + Solid White Play Circle + Next (Exact Match to Reference SS #1)
                HStack(spacing: 6) {
                    Button {
                        Haptics.light()
                        Task { await player.toggleLike(for: track) }
                    } label: {
                        Image(systemName: player.isLiked(track.id) ? "heart.fill" : "heart")
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(player.isLiked(track.id) ? AuralysTheme.accentRose : primaryFG.opacity(0.92))
                            .frame(width: 36, height: 40)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(player.isLiked(track.id) ? "Batal suka" : "Sukai lagu")

                    Button {
                        Haptics.medium()
                        player.togglePlayPause()
                    } label: {
                        ZStack {
                            Circle()
                                .fill(glassConfig.overLight ? Color.black : Color.white)
                                .frame(width: 38, height: 38)

                            if player.isBuffering {
                                ProgressView()
                                    .tint(glassConfig.overLight ? .white : .black)
                                    .scaleEffect(0.75)
                            } else {
                                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundStyle(glassConfig.overLight ? .white : .black)
                                    .offset(x: player.isPlaying ? 0 : 1)
                            }
                        }
                        .frame(width: 42, height: 42)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(player.isPlaying ? "Jeda" : "Putar")

                    Button {
                        Haptics.light()
                        player.skipNext()
                    } label: {
                        Image(systemName: "forward.fill")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(primaryFG)
                            .frame(width: 34, height: 40)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Lagu berikutnya")
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)
            .padding(.bottom, 6)

            // Ultra-thin luminous progress line
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(primaryFG.opacity(0.14))
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [primaryFG, AuralysTheme.accentCyan],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: max(4, geo.size.width * progress))
                }
            }
            .frame(height: 2)
            .padding(.horizontal, 18)
            .padding(.bottom, 4)
        }
        .frame(height: 62)
        .background {
            ZStack {
                HardwareGlassBackdrop(blurRadius: glassConfig.barBlur, overLight: glassConfig.overLight)
                    .clipShape(shape)
                LiquidBarGlassOverlay(
                    shape: shape,
                    tintOpacity: glassConfig.tintOpacity / 100.0,
                    overLight: glassConfig.overLight
                )
            }
        }
        .shadow(
            color: Color.black.opacity(glassConfig.overLight ? 0.14 : 0.44),
            radius: 20,
            x: 0,
            y: 10
        )
        .shadow(
            color: Color.black.opacity(glassConfig.overLight ? 0.08 : 0.24),
            radius: 6,
            x: 0,
            y: 3
        )
        .offset(x: swipeOffsetX * 0.3)
        .contentShape(shape)
        .onTapGesture {
            Haptics.light()
            onTapExpand()
        }
        .gesture(
            DragGesture(minimumDistance: 20)
                .onChanged { value in
                    if abs(value.translation.width) > abs(value.translation.height) {
                        swipeOffsetX = value.translation.width
                    }
                }
                .onEnded { value in
                    if value.translation.height < -28 {
                        Haptics.light()
                        onTapExpand()
                    } else if value.translation.width < -52 {
                        Haptics.light()
                        player.skipNext()
                    } else if value.translation.width > 52 {
                        Haptics.light()
                        player.skipPrevious()
                    }
                    withAnimation(AuralysTheme.navLensSpring) {
                        swipeOffsetX = 0
                    }
                }
        )
    }
}
