import SwiftUI

/// Pixel-matched Interactive Liquid Glass Bottom Dock:
/// - Floating Glass Mini-Player with Marquee Title, Synced Heart, Luminous White Circular Play/Pause, & Next
/// - Unified 4-Tab Floating Liquid Glass Pill (`Beranda`, `Cari`, `Pustaka`, `Kamu`)
/// - Real-time Finger-Drag Scrubbing Glass Lens: press & slide smoothly across tabs with velocity stretch,
///   optical glow, and crisp haptic ticks on every tab crossing (120fps ProMotion).
struct FloatingLiquidGlassBottomDock: View {
    @Binding var selectedTab: AppTab
    let onExpandPlayer: () -> Void

    @Environment(AudioPlayerEngine.self) private var player

    @State private var isPressingDock = false
    @State private var dragLensIndex: CGFloat? = nil
    @State private var lastHoveredTab: AppTab? = nil

    private let tabs = AppTab.allCases

    private var activeIndex: CGFloat {
        if let dragLensIndex {
            return dragLensIndex
        }
        return CGFloat(tabs.firstIndex(of: selectedTab) ?? 0)
    }

    var body: some View {
        AdaptiveGlassContainer(spacing: 10) {
            VStack(spacing: 10) {
                if let track = player.currentTrack {
                    GlassMiniPlayerBar(track: track, onTapExpand: onExpandPlayer)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                interactiveFourTabGlassPill
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 6)
        }
        .animation(AuralysTheme.glassSpring, value: player.currentTrack?.id)
    }

    private var interactiveFourTabGlassPill: some View {
        GeometryReader { geo in
            let horizontalPadding: CGFloat = 6
            let usableWidth = max(1, geo.size.width - horizontalPadding * 2)
            let slotWidth = usableWidth / CGFloat(tabs.count)
            let lensWidth = slotWidth + (isPressingDock ? 8 : 0)
            let lensCenterX = horizontalPadding + slotWidth * (activeIndex + 0.5)

            ZStack(alignment: .leading) {
                // Sliding Luminous Optical Liquid Glass Lens
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(isPressingDock ? 0.30 : 0.22),
                                Color.white.opacity(isPressingDock ? 0.14 : 0.09)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .overlay(
                        Capsule()
                            .strokeBorder(
                                LinearGradient(
                                    colors: [
                                        Color.white.opacity(isPressingDock ? 0.65 : 0.36),
                                        AuralysTheme.accentCyan.opacity(isPressingDock ? 0.35 : 0.14),
                                        Color.white.opacity(0.08)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: isPressingDock ? 1.2 : 0.8
                            )
                    )
                    .shadow(
                        color: AuralysTheme.accentCyan.opacity(isPressingDock ? 0.28 : 0.08),
                        radius: isPressingDock ? 14 : 6,
                        y: 2
                    )
                    .frame(width: lensWidth, height: isPressingDock ? 56 : 52)
                    .position(x: lensCenterX, y: geo.size.height / 2)
                    .animation(
                        isPressingDock
                            ? .interactiveSpring(response: 0.16, dampingFraction: 0.84)
                            : AuralysTheme.navLensSpring,
                        value: activeIndex
                    )
                    .animation(.spring(response: 0.24, dampingFraction: 0.72), value: isPressingDock)

                // 4 Crisp Tab Labels & Icons
                HStack(spacing: 0) {
                    ForEach(Array(tabs.enumerated()), id: \.element.id) { idx, tab in
                        let distance = abs(activeIndex - CGFloat(idx))
                        let highlightAmount = max(0, 1.0 - distance)
                        let isSelected = (lastHoveredTab ?? selectedTab) == tab

                        VStack(spacing: 3) {
                            Image(systemName: isSelected ? tab.iconName : tab.unselectedIconName)
                                .font(.system(size: 19, weight: isSelected ? .semibold : .regular))
                                .scaleEffect(1.0 + highlightAmount * (isPressingDock ? 0.14 : 0.04))

                            Text(tab.title)
                                .font(.system(size: 10.5, weight: isSelected ? .semibold : .medium))
                                .lineLimit(1)
                        }
                        .foregroundStyle(isSelected ? Color.white : Color.white.opacity(0.64))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel(tab.title)
                        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : [.isButton])
                    }
                }
                .padding(.horizontal, horizontalPadding)
            }
            .contentShape(Capsule())
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .onChanged { value in
                        if !isPressingDock {
                            isPressingDock = true
                            lastHoveredTab = selectedTab
                        }
                        let rawSlot = ((value.location.x - horizontalPadding) / slotWidth) - 0.5
                        let clampedContinuous = min(max(rawSlot, 0), CGFloat(tabs.count - 1))
                        dragLensIndex = clampedContinuous

                        let nearestIdx = Int(clampedContinuous.rounded())
                        let safeIdx = min(max(nearestIdx, 0), tabs.count - 1)
                        let hoveredTab = tabs[safeIdx]
                        if hoveredTab != lastHoveredTab {
                            lastHoveredTab = hoveredTab
                            Haptics.selection()
                            selectedTab = hoveredTab
                        }
                    }
                    .onEnded { value in
                        let rawSlot = ((value.location.x - horizontalPadding) / slotWidth) - 0.5
                        let nearestIdx = Int(min(max(rawSlot, 0), CGFloat(tabs.count - 1)).rounded())
                        let targetTab = tabs[min(max(nearestIdx, 0), tabs.count - 1)]
                        if targetTab != selectedTab {
                            Haptics.selection()
                            selectedTab = targetTab
                        }
                        withAnimation(AuralysTheme.navLensSpring) {
                            dragLensIndex = nil
                            isPressingDock = false
                            lastHoveredTab = nil
                        }
                    }
            )
        }
        .frame(height: 64)
        .liquidGlass(.capsule, interactive: true)
    }
}

struct GlassMiniPlayerBar: View {
    let track: Track
    let onTapExpand: () -> Void

    @Environment(AudioPlayerEngine.self) private var player
    @State private var swipeOffsetX: CGFloat = 0

    private var progress: Double {
        guard player.duration > 0 else { return 0 }
        return min(max(player.currentTime / player.duration, 0), 1)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 11) {
                CachedArtworkView(url: track.thumbnailURL, cornerRadius: 10, maxPixelSize: 160)
                    .frame(width: 44, height: 44)

                VStack(alignment: .leading, spacing: 2) {
                    MarqueeText(
                        text: track.title,
                        font: .subheadline.weight(.semibold),
                        color: .white
                    )

                    Text(track.artist)
                        .font(.caption)
                        .foregroundStyle(AuralysTheme.textSecondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                // Heart (Like Synced) + Solid White Play Circle + Next (Matches Screenshot 1:1)
                HStack(spacing: 6) {
                    Button {
                        Haptics.light()
                        Task { await player.toggleLike(for: track) }
                    } label: {
                        Image(systemName: player.isLiked(track.id) ? "heart.fill" : "heart")
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(player.isLiked(track.id) ? AuralysTheme.accentRose : .white.opacity(0.92))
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
                                .fill(Color.white)
                                .frame(width: 38, height: 38)

                            if player.isBuffering {
                                ProgressView()
                                    .tint(.black)
                                    .scaleEffect(0.75)
                            } else {
                                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundStyle(.black)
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
                            .foregroundStyle(.white)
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
                    Capsule().fill(Color.white.opacity(0.12))
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [Color.white, AuralysTheme.accentCyan],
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
        .liquidGlass(.rounded(28), interactive: true)
    }
}
