import SwiftUI

/// Signature iOS 27 Liquid Glass Floating Bottom Dock:
/// - Morphing Liquid Glass Mini-Player hovering above the tab bar
/// - Floating Liquid Glass Pill TabBar (Home, Explore, Library) with fluid selection lens
/// - Detached Liquid Glass Circular Search Orb on the trailing edge
struct FloatingLiquidGlassBottomDock: View {
    @Binding var selectedTab: AppTab
    let onExpandPlayer: () -> Void

    @Environment(AudioPlayerEngine.self) private var player
    @Namespace private var tabSelectionNamespace

    private let primaryTabs: [AppTab] = [.home, .explore, .library]

    var body: some View {
        AdaptiveGlassContainer(spacing: 12) {
            VStack(spacing: 10) {
                if let track = player.currentTrack {
                    GlassMiniPlayerBar(track: track, onTapExpand: onExpandPlayer)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                HStack(spacing: 12) {
                    // Main Liquid Glass Pill Tab Bar
                    HStack(spacing: 4) {
                        ForEach(primaryTabs) { tab in
                            tabButton(for: tab)
                        }
                    }
                    .padding(6)
                    .liquidGlass(.capsule, interactive: true)

                    // Detached Liquid Glass Circular Search Orb (iOS 26/27 signature)
                    Button {
                        Haptics.selection()
                        withAnimation(AuralysTheme.glassSpring) {
                            selectedTab = .search
                        }
                    } label: {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 20, weight: selectedTab == .search ? .bold : .semibold))
                            .foregroundStyle(selectedTab == .search ? AuralysTheme.accentCyan : AuralysTheme.textPrimary)
                            .frame(width: 60, height: 60)
                            .background {
                                if selectedTab == .search {
                                    Circle()
                                        .fill(AuralysTheme.accentCyan.opacity(0.18))
                                        .padding(6)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                    .liquidGlass(.circle, interactive: true, tint: selectedTab == .search ? AuralysTheme.accentCyan : nil)
                    .accessibilityLabel("Search music")
                    .accessibilityAddTraits(selectedTab == .search ? .isSelected : [])
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 6)
        }
        .animation(AuralysTheme.glassSpring, value: player.currentTrack?.id)
    }

    @ViewBuilder
    private func tabButton(for tab: AppTab) -> some View {
        let isSelected = selectedTab == tab

        Button {
            Haptics.selection()
            withAnimation(AuralysTheme.glassSpring) {
                selectedTab = tab
            }
        } label: {
            VStack(spacing: 3) {
                Image(systemName: isSelected ? tab.iconName : tab.unselectedIconName)
                    .font(.system(size: 18, weight: isSelected ? .semibold : .medium))
                    .symbolEffect(.bounce, value: isSelected)

                Text(tab.title)
                    .font(.system(size: 10.5, weight: isSelected ? .semibold : .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(isSelected ? AuralysTheme.textPrimary : AuralysTheme.textSecondary)
            .frame(maxWidth: .infinity)
            .frame(height: 48)
            .background {
                if isSelected {
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(0.24),
                                    Color.white.opacity(0.10)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .overlay(
                            Capsule()
                                .strokeBorder(Color.white.opacity(0.28), lineWidth: 0.7)
                        )
                        .matchedGeometryEffect(id: "liquidTabLens", in: tabSelectionNamespace)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tab.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct GlassMiniPlayerBar: View {
    let track: Track
    let onTapExpand: () -> Void

    @Environment(AudioPlayerEngine.self) private var player

    private var progress: Double {
        guard player.duration > 0 else { return 0 }
        return min(max(player.currentTime / player.duration, 0), 1)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                CachedArtworkView(url: track.thumbnailURL, cornerRadius: 12)
                    .frame(width: 44, height: 44)
                    .shadow(color: .black.opacity(0.35), radius: 6, y: 3)

                VStack(alignment: .leading, spacing: 2) {
                    Text(track.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AuralysTheme.textPrimary)
                        .lineLimit(1)

                    HStack(spacing: 5) {
                        if player.isPlayingOffline {
                            Image(systemName: "arrow.down.circle.fill")
                                .font(.caption2)
                                .foregroundStyle(AuralysTheme.accentMint)
                        }
                        Text(track.artist)
                            .font(.caption)
                            .foregroundStyle(AuralysTheme.textSecondary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 4)

                HStack(spacing: 4) {
                    Button {
                        Haptics.light()
                        player.togglePlayPause()
                    } label: {
                        Group {
                            if player.isBuffering {
                                ProgressView()
                                    .tint(.white)
                                    .scaleEffect(0.85)
                            } else {
                                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                    .font(.system(size: 19, weight: .semibold))
                                    .contentTransition(.symbolEffect(.replace))
                            }
                        }
                        .foregroundStyle(AuralysTheme.textPrimary)
                        .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(player.isPlaying ? "Pause" : "Play")

                    Button {
                        Haptics.light()
                        player.skipNext()
                    } label: {
                        Image(systemName: "forward.fill")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(AuralysTheme.textPrimary)
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Next track")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            // Luminous thin progress hairline
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.12))
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [AuralysTheme.accentCyan, AuralysTheme.accentIndigo],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: max(4, geo.size.width * progress))
                }
            }
            .frame(height: 2.5)
            .padding(.horizontal, 18)
            .padding(.bottom, 4)
        }
        .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .onTapGesture {
            Haptics.light()
            onTapExpand()
        }
        .gesture(
            DragGesture(minimumDistance: 20)
                .onEnded { value in
                    if value.translation.height < -24 {
                        Haptics.light()
                        onTapExpand()
                    }
                }
        )
        .liquidGlass(.rounded(24), interactive: true)
    }
}
