import SwiftUI

/// Layer 2 Pure Visual Dock captured at 2x Retina into Metal `foregroundTex`:
/// - Renders ONLY the crisp foreground controls (Mini-Player top white progress line, artwork,
///   marquee title, artist, heart, solid white Play/Pause circle, next button, Borderless Resting Pill,
///   and 4 exact `AuroraTabIcon` vector tabs & labels).
/// - Contains ZERO glass fill, blur, or rim — `MetalLiquidDockView` renders the real 220%-saturated
///   curved-edge glass behind it and the crystal-clear overflowing `114x80` Liquid Loupe on top!
struct LiquidDockVisualLayer: View {
    let physics: LiquidLoupePhysics
    let safeAreaBottom: CGFloat
    let miniSwipeOffsetX: CGFloat

    @Environment(AudioPlayerEngine.self) private var player
    @Environment(LiquidGlassConfig.self) private var glassConfig

    private let tabs = AppTab.allCases

    var body: some View {
        GeometryReader { geo in
            let dockW = LiquidLoupePhysics.dockWidth(forContainerWidth: geo.size.width)
            let bottomM = LiquidLoupePhysics.bottomMargin(safeAreaBottom: safeAreaBottom)

            VStack(spacing: LiquidLoupePhysics.dockGap) {
                if let track = player.currentTrack {
                    miniPlayerVisual(track: track, width: dockW)
                        .offset(x: miniSwipeOffsetX * 0.3)
                }

                navbarVisual(dockWidth: dockW)
            }
            .padding(.bottom, bottomM)
            .frame(width: geo.size.width, height: geo.size.height, alignment: .bottom)
        }
        .allowsHitTesting(false)
    }

    // MARK: - Mini-Player Layer 2 Visuals (Matches Reference Video frame_020 & Approved Preview)

    private func miniPlayerVisual(track: Track, width: CGFloat) -> some View {
        let primaryFG: Color = glassConfig.overLight
            ? Color(red: 11.0 / 255.0, green: 13.0 / 255.0, blue: 20.0 / 255.0)
            : .white
        let secondaryFG: Color = glassConfig.overLight
            ? Color(red: 15.0 / 255.0, green: 23.0 / 255.0, blue: 42.0 / 255.0).opacity(0.68)
            : Color.white.opacity(0.72)

        let progress: Double = player.duration > 0
            ? min(max(player.currentTime / player.duration, 0), 1)
            : 0

        return ZStack(alignment: .top) {
            // Thin crisp white progress line along the TOP edge (exact match to Reference Video!)
            GeometryReader { barGeo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(primaryFG.opacity(0.14))
                    Capsule()
                        .fill(primaryFG.opacity(0.92))
                        .frame(width: max(6, barGeo.size.width * progress))
                }
            }
            .frame(height: 2.2)
            .padding(.horizontal, 26)
            .padding(.top, 2.5)

            // Artwork + Title/Artist + Heart + Luminous White Play/Pause + Next
            HStack(spacing: 10) {
                ZStack(alignment: .bottomTrailing) {
                    CachedArtworkView(url: track.thumbnailURL, cornerRadius: 10, maxPixelSize: 160)
                        .frame(width: 42, height: 42)
                    if player.isPlaying {
                        LiveAudioVisualizerBars(
                            isPlaying: player.isPlaying,
                            energy: player.audioEnergyLevel,
                            tint: AuralysTheme.accentCyan,
                            barWidth: 2.0,
                            maxHeight: 9
                        )
                        .padding(.horizontal, 4)
                        .padding(.vertical, 3)
                        .background(Color.black.opacity(0.62), in: Capsule())
                        .padding(2)
                    }
                }

                VStack(alignment: .leading, spacing: 2) {
                    MarqueeText(
                        text: track.title,
                        font: .system(size: 13.5, weight: .semibold),
                        color: primaryFG
                    )

                    Text(track.artist)
                        .font(.system(size: 11.5, weight: .regular))
                        .foregroundStyle(secondaryFG)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 5) {
                    Image(systemName: player.isLiked(track.id) ? "heart.fill" : "heart")
                        .font(.system(size: 17.5, weight: .medium))
                        .foregroundStyle(player.isLiked(track.id) ? AuralysTheme.accentRose : primaryFG.opacity(0.92))
                        .frame(width: 34, height: 40)

                    ZStack {
                        Circle()
                            .fill(glassConfig.overLight ? Color.black : Color.white)
                            .frame(width: 37, height: 37)

                        if player.isBuffering {
                            ProgressView()
                                .tint(glassConfig.overLight ? .white : .black)
                                .scaleEffect(0.72)
                        } else {
                            Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 15.5, weight: .bold))
                                .foregroundStyle(glassConfig.overLight ? .white : .black)
                                .offset(x: player.isPlaying ? 0 : 1)
                        }
                    }
                    .frame(width: 40, height: 40)

                    Image(systemName: "forward.fill")
                        .font(.system(size: 15.5, weight: .semibold))
                        .foregroundStyle(primaryFG)
                        .frame(width: 32, height: 40)
                }
            }
            .padding(.horizontal, 11)
            .frame(maxHeight: .infinity)
        }
        .frame(width: width, height: LiquidLoupePhysics.miniHeight)
        .scaleEffect(physics.miniPressScale)
        .clipShape(Capsule())
    }

    // MARK: - Bottom Navbar Layer 2 Visuals (Borderless Resting Pill + 4 Vector Tabs)

    private func navbarVisual(dockWidth: CGFloat) -> some View {
        let inactiveColor = glassConfig.overLight
            ? Color(red: 15.0 / 255.0, green: 23.0 / 255.0, blue: 42.0 / 255.0).opacity(0.56)
            : Color.white.opacity(0.58)
        let activeColor = glassConfig.overLight
            ? Color(red: 11.0 / 255.0, green: 13.0 / 255.0, blue: 20.0 / 255.0)
            : Color.white
        let restPillColor = glassConfig.overLight
            ? Color.white.opacity(0.54)
            : Color.white.opacity(0.12)

        let trackW = max(40, dockWidth - LiquidLoupePhysics.barHorizontalInset * 2)
        let tabW = max(1, trackW / CGFloat(tabs.count))

        return ZStack(alignment: .leading) {
            // Borderless resting active pill (melts smoothly into the overflowing Metal Liquid Loupe)
            Capsule()
                .fill(restPillColor)
                .frame(width: tabW, height: LiquidLoupePhysics.trackHeight)
                .scaleEffect(
                    x: physics.restPillScale.width,
                    y: physics.restPillScale.height,
                    anchor: .center
                )
                .offset(x: physics.pos)
                .opacity(physics.restPillOpacity)

            // 4 Crisp Navigation Items (Exact custom vector icons ported from liquid-nav)
            HStack(spacing: 0) {
                ForEach(Array(tabs.enumerated()), id: \.element.id) { idx, tab in
                    let isHighlighted = (physics.hoveredIndex ?? physics.activeIndex) == idx
                    let isLensHover = physics.hoveredIndex == idx
                    let isPopping = physics.tabTapBounceIndex == idx
                    let fgColor = isHighlighted ? activeColor : inactiveColor

                    VStack(spacing: 2.5) {
                        AuroraTabIcon(
                            tab: tab,
                            isActive: isHighlighted,
                            tint: fgColor
                        )
                        .scaleEffect(isPopping ? 1.16 : 1.0)
                        .animation(.spring(response: 0.22, dampingFraction: 0.56), value: isPopping)

                        Text(glassConfig.label(for: idx))
                            .font(.system(size: 10.75, weight: isHighlighted ? .semibold : .medium))
                            .tracking(-0.1)
                            .foregroundStyle(fgColor)
                            .lineLimit(1)
                    }
                    .scaleEffect(isLensHover ? 1.08 : 1.0)
                    .animation(.spring(response: 0.22, dampingFraction: 0.74), value: isLensHover)
                    .frame(width: tabW, height: LiquidLoupePhysics.trackHeight)
                }
            }
        }
        .frame(width: trackW, height: LiquidLoupePhysics.trackHeight)
        .padding(.horizontal, LiquidLoupePhysics.barHorizontalInset)
        .frame(width: dockWidth, height: LiquidLoupePhysics.barHeight)
        .clipShape(Capsule())
    }
}

/// Transparent Interactive Hit Overlay sitting directly above `MetalLiquidDockView`:
/// - Leaves all space outside the Mini-Player and Navbar pills 100% open for scrolling `NavigationStack`.
/// - Handles native Mini-Player tap-to-expand, horizontal track swipe, Heart, Play/Pause, Next,
///   and 120Hz continuous 4-tab `DragGesture` + full VoiceOver accessibility.
struct LiquidDockHitOverlay: View {
    @Binding var selectedTab: AppTab
    @Binding var miniSwipeOffsetX: CGFloat
    let physics: LiquidLoupePhysics
    let bridge: BackdropCaptureBridge
    let containerWidth: CGFloat
    let safeAreaBottom: CGFloat
    let onExpandPlayer: () -> Void

    @Environment(AudioPlayerEngine.self) private var player
    @Environment(LiquidGlassConfig.self) private var glassConfig
    @GestureState private var isNavGestureActive = false
    @GestureState private var isMiniGestureActive = false

    private let tabs = AppTab.allCases

    var body: some View {
        let dockW = LiquidLoupePhysics.dockWidth(forContainerWidth: containerWidth)
        let trackW = max(40, dockW - LiquidLoupePhysics.barHorizontalInset * 2)
        let bottomM = LiquidLoupePhysics.bottomMargin(safeAreaBottom: safeAreaBottom)

        VStack(spacing: LiquidLoupePhysics.dockGap) {
            if let track = player.currentTrack {
                miniPlayerHitTarget(track: track, width: dockW)
            }

            navbarHitTarget(dockWidth: dockW, trackWidth: trackW)
        }
        .padding(.bottom, bottomM)
        .onAppear {
            physics.updateTrackWidth(trackW)
        }
        .onChange(of: trackW) { _, newWidth in
            physics.updateTrackWidth(newWidth)
        }
    }

    private func miniPlayerHitTarget(track: Track, width: CGFloat) -> some View {
        let stripH = LiquidLoupePhysics.stripHeight(safeAreaBottom: safeAreaBottom)
        let bottomM = LiquidLoupePhysics.bottomMargin(safeAreaBottom: safeAreaBottom)
        let miniCY = stripH - bottomM - LiquidLoupePhysics.barHeight - LiquidLoupePhysics.dockGap - LiquidLoupePhysics.miniHeight * 0.5
        let dockLeft = (containerWidth - width) * 0.5

        return HStack(spacing: 0) {
            // Left & center body: instant tactile press, tap to expand, swipe horizontally to skip, swipe up to expand
            Color.clear
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .updating($isMiniGestureActive) { _, state, _ in
                            state = true
                        }
                        .onChanged { value in
                            bridge.requestHighRefresh()
                            let touchPt = CGPoint(
                                x: dockLeft + value.location.x,
                                y: miniCY - LiquidLoupePhysics.miniHeight * 0.5 + value.location.y
                            )
                            if !physics.isMiniPlayerPressed {
                                physics.setMiniPlayerPressed(true, stripPoint: touchPt)
                            } else {
                                physics.updateTouchRipplePosition(touchPt)
                            }
                            if abs(value.translation.width) > 12 && abs(value.translation.width) > abs(value.translation.height) {
                                miniSwipeOffsetX = value.translation.width
                                bridge.miniSwipeOffsetX = value.translation.width
                            }
                        }
                        .onEnded { value in
                            physics.setMiniPlayerPressed(false)
                            let dx = value.translation.width
                            let dy = value.translation.height
                            if abs(dx) < 12 && abs(dy) < 12 {
                                Haptics.light()
                                onExpandPlayer()
                            } else if dy < -28 {
                                Haptics.light()
                                onExpandPlayer()
                            } else if dx < -52 {
                                Haptics.light()
                                player.skipNext()
                            } else if dx > 52 {
                                Haptics.light()
                                player.skipPrevious()
                            }
                            bridge.miniSwipeOffsetX = 0
                            withAnimation(.spring(response: 0.30, dampingFraction: 0.72)) {
                                miniSwipeOffsetX = 0
                            }
                        }
                )
                .onChange(of: isMiniGestureActive) { _, active in
                    if !active {
                        physics.setMiniPlayerPressed(false)
                        bridge.miniSwipeOffsetX = 0
                        if miniSwipeOffsetX != 0 {
                            withAnimation(.spring(response: 0.30, dampingFraction: 0.72)) {
                                miniSwipeOffsetX = 0
                            }
                        }
                    }
                }
                .accessibilityElement()
                .accessibilityLabel("\(track.title) oleh \(track.artist)")
                .accessibilityHint("Ketuk untuk membuka pemutar penuh")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction {
                    Haptics.light()
                    onExpandPlayer()
                }

            // Trailing action buttons aligned 1:1 over the Metal-rendered icons (with GPU touch ripples!)
            HStack(spacing: 5) {
                Button {
                    Haptics.light()
                    bridge.requestHighRefresh()
                    physics.triggerTouchRipple(atStripPoint: CGPoint(x: dockLeft + width - 98, y: miniCY), energy: 0.95)
                    Task { await player.toggleLike(for: track) }
                } label: {
                    Color.clear.frame(width: 34, height: 48)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(player.isLiked(track.id) ? "Batal suka" : "Sukai lagu")

                Button {
                    Haptics.medium()
                    bridge.requestHighRefresh()
                    physics.triggerTouchRipple(atStripPoint: CGPoint(x: dockLeft + width - 60, y: miniCY), energy: 1.0)
                    player.togglePlayPause()
                } label: {
                    Color.clear.frame(width: 40, height: 48)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(player.isPlaying ? "Jeda" : "Putar")

                Button {
                    Haptics.light()
                    bridge.requestHighRefresh()
                    physics.triggerTouchRipple(atStripPoint: CGPoint(x: dockLeft + width - 26, y: miniCY), energy: 0.95)
                    player.skipNext()
                } label: {
                    Color.clear.frame(width: 32, height: 48)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Lagu berikutnya")
            }
            .padding(.trailing, 11)
        }
        .frame(width: width, height: LiquidLoupePhysics.miniHeight)
        .clipShape(Capsule())
    }

    private func navbarHitTarget(dockWidth: CGFloat, trackWidth: CGFloat) -> some View {
        let tabW = max(1, trackWidth / CGFloat(tabs.count))
        let stripH = LiquidLoupePhysics.stripHeight(safeAreaBottom: safeAreaBottom)
        let bottomM = LiquidLoupePhysics.bottomMargin(safeAreaBottom: safeAreaBottom)
        let navCY = stripH - bottomM - LiquidLoupePhysics.barHeight * 0.5
        let trackLeft = (containerWidth - trackWidth) * 0.5

        return HStack(spacing: 0) {
            ForEach(Array(tabs.enumerated()), id: \.element.id) { idx, _ in
                let isHighlighted = (physics.hoveredIndex ?? physics.activeIndex) == idx
                Color.clear
                    .frame(width: tabW, height: LiquidLoupePhysics.trackHeight)
                    .contentShape(Rectangle())
                    .accessibilityElement()
                    .accessibilityLabel(glassConfig.label(for: idx))
                    .accessibilityAddTraits(isHighlighted ? [.isButton, .isSelected] : [.isButton])
                    .accessibilityAction {
                        if tabs.indices.contains(idx) {
                            Haptics.selection()
                            physics.triggerTabPop(idx)
                            selectedTab = tabs[idx]
                        }
                    }
            }
        }
        .frame(width: trackWidth, height: LiquidLoupePhysics.trackHeight)
        .contentShape(Capsule())
        .gesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .local)
                .updating($isNavGestureActive) { _, state, _ in
                    state = true
                }
                .onChanged { value in
                    bridge.requestHighRefresh()
                    let stripPt = CGPoint(
                        x: trackLeft + value.location.x,
                        y: navCY - LiquidLoupePhysics.trackHeight * 0.5 + value.location.y
                    )
                    if physics.touchRippleEnergy < 0.05 {
                        physics.triggerTouchRipple(atStripPoint: stripPt, energy: 1.0)
                    } else {
                        physics.updateTouchRipplePosition(stripPt)
                    }
                    physics.handleDragChanged(localX: value.location.x) { hoveredIdx in
                        Haptics.selection()
                        physics.triggerTabPop(hoveredIdx)
                        if tabs.indices.contains(hoveredIdx) && selectedTab != tabs[hoveredIdx] {
                            selectedTab = tabs[hoveredIdx]
                        }
                    }
                }
                .onEnded { value in
                    let stripPt = CGPoint(
                        x: trackLeft + value.location.x,
                        y: navCY - LiquidLoupePhysics.trackHeight * 0.5 + value.location.y
                    )
                    physics.triggerTouchRipple(atStripPoint: stripPt, energy: 0.85)
                    physics.handleDragEnded(localX: value.location.x) { targetIdx in
                        if tabs.indices.contains(targetIdx) {
                            physics.triggerTabPop(targetIdx)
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
        .onChange(of: isNavGestureActive) { _, active in
            if !active {
                physics.cancelActiveTouch()
            }
        }
        .padding(.horizontal, LiquidLoupePhysics.barHorizontalInset)
        .frame(width: dockWidth, height: LiquidLoupePhysics.barHeight)
    }
}
