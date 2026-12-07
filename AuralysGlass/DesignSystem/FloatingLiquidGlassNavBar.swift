import SwiftUI

private struct NavBarFrameKey: PreferenceKey {
    static let defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if next != .zero { value = next }
    }
}

private struct NavTrackFrameKey: PreferenceKey {
    static let defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if next != .zero { value = next }
    }
}

private struct MiniPlayerFrameKey: PreferenceKey {
    static let defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if next != .zero { value = next }
    }
}

/// Layer 2 Foreground of the 3-Layer iOS 26/27 Optical Liquid Glass Dock:
/// - Layer 1 (Metal `auroraGlassDockBackdrop`): Real GPU `blur(7px) saturate(220%)` + `38%` dark tint + `152deg` 1px rim
/// - Layer 2 (This View): Borderless resting pill + 4 exact vector tabs (`Beranda`, `Cari`, `Pustaka`, `Kamu`) + Mini-Player controls
/// - Layer 3 (Metal `auroraLiquidLoupe` on RootTabContainerView): 114x80 overflowing Snell's Law + RGB Chromatic Aberration Loupe ON TOP!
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
                    .background(
                        GeometryReader { geo in
                            Color.clear.preference(
                                key: MiniPlayerFrameKey.self,
                                value: geo.frame(in: .named("AuroraRootSpace"))
                            )
                        }
                    )
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            interactiveFourTabBar
                .frame(maxWidth: 368)
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 6)
        .onChange(of: player.currentTrack?.id) { _, newID in
            if newID == nil {
                physics.updateMiniPlayerGeometry(.zero)
            }
        }
        .onPreferenceChange(NavBarFrameKey.self) { barRect in
            let trackRect = physics.trackFrame == .zero ? barRect.insetBy(dx: 4, dy: 3) : physics.trackFrame
            physics.updateTrackGeometry(track: trackRect, navBar: barRect)
        }
        .onPreferenceChange(NavTrackFrameKey.self) { trackRect in
            let barRect = physics.navBarFrame == .zero ? trackRect.insetBy(dx: -4, dy: -3) : physics.navBarFrame
            physics.updateTrackGeometry(track: trackRect, navBar: barRect)
        }
        .onPreferenceChange(MiniPlayerFrameKey.self) { miniRect in
            physics.updateMiniPlayerGeometry(miniRect)
        }
        .animation(AuralysTheme.glassSpring, value: player.currentTrack?.id)
    }

    // MARK: - 62pt Floating Capsule Bar + 56pt Interactive Track (1:1 from liquid-nav)

    private var interactiveFourTabBar: some View {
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
            // Exact 56pt Track (`width: min(360, 100vw - 36)`, `height: 56`)
            GeometryReader { trackGeo in
                let tabW = max(1, trackGeo.size.width / CGFloat(tabs.count))

                ZStack(alignment: .leading) {
                    // Soft, clean, borderless resting active pill (melts seamlessly into the Liquid Loupe!)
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

                    // 4 Crisp Navigation Items (Custom vector icons matching liquid-nav & video 1:1)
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
                    GeometryReader { innerGeo in
                        Color.clear.preference(
                            key: NavTrackFrameKey.self,
                            value: innerGeo.frame(in: .named("AuroraRootSpace"))
                        )
                    }
                )
            }
            .frame(height: 56)
            .padding(.horizontal, 4)
        }
        .frame(height: 62)
        .background(
            GeometryReader { barGeo in
                Color.clear.preference(
                    key: NavBarFrameKey.self,
                    value: barGeo.frame(in: .named("AuroraRootSpace"))
                )
            }
        )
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
        .offset(x: swipeOffsetX * 0.3)
        .contentShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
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
