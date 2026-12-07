import SwiftUI

/// Auvalys Signature In-App Floating Dynamic Island Capsule:
/// - Sits sleekly at the top of the screen while music plays & shows real-time active karaoke lyrics + animated waveform!
/// - Tap to smoothly morph into an interactive Liquid Glass mini-card with instant Play/Pause, Skip, Lyrics, and Expand!
struct DynamicIslandLyricsPill: View {
    let onExpandPlayer: () -> Void

    @Environment(AudioPlayerEngine.self) private var player
    @State private var isExpanded = false
    @State private var offsetY: CGFloat = 0

    var body: some View {
        if player.dynamicIslandLyricsEnabled,
           let track = player.currentTrack,
           !player.isPlayerExpanded {
            VStack(spacing: 0) {
                if isExpanded {
                    expandedCard(track: track)
                } else {
                    compactCapsule(track: track)
                }
            }
            .offset(y: offsetY)
            .gesture(
                DragGesture(minimumDistance: 12)
                    .onChanged { value in
                        offsetY = max(-10, min(420, offsetY + value.translation.height * 0.25))
                    }
            )
            .animation(.spring(response: 0.34, dampingFraction: 0.80), value: isExpanded)
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }

    private func compactCapsule(track: Track) -> some View {
        Button {
            Haptics.light()
            isExpanded = true
        } label: {
            HStack(spacing: 8) {
                CachedArtworkView(url: track.thumbnailURL, cornerRadius: 10, maxPixelSize: 80)
                    .frame(width: 22, height: 22)

                Text(player.activeLyricLineText ?? track.title)
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.95))
                    .lineLimit(1)
                    .frame(maxWidth: 185, alignment: .leading)

                LiveMiniSpectrumBars(isPlaying: player.isPlaying)
                    .frame(width: 16, height: 12)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                Capsule()
                    .fill(Color(red: 14.0 / 255.0, green: 14.0 / 255.0, blue: 20.0 / 255.0).opacity(0.88))
            )
            .overlay(
                Capsule()
                    .strokeBorder(
                        LinearGradient(
                            colors: [Color.white.opacity(0.45), AuralysTheme.accentCyan.opacity(0.30), Color.white.opacity(0.20)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.9
                    )
            )
            .shadow(color: .black.opacity(0.48), radius: 14, y: 6)
        }
        .buttonStyle(.plain)
    }

    private func expandedCard(track: Track) -> some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                CachedArtworkView(url: track.thumbnailURL, cornerRadius: 12, maxPixelSize: 160)
                    .frame(width: 42, height: 42)
                    .onTapGesture {
                        isExpanded = false
                        onExpandPlayer()
                    }

                VStack(alignment: .leading, spacing: 2) {
                    Text(track.title)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(player.activeLyricLineText ?? track.artist)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(player.activeLyricLineText != nil ? AuralysTheme.accentCyan : AuralysTheme.textSecondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .onTapGesture {
                    isExpanded = false
                    onExpandPlayer()
                }

                Button {
                    Haptics.light()
                    isExpanded = false
                } label: {
                    Image(systemName: "chevron.up")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white.opacity(0.7))
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
            }

            // Progress bar
            let prog = player.duration > 0 ? min(max(player.currentTime / player.duration, 0), 1) : 0
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.16))
                    Capsule()
                        .fill(LinearGradient(colors: [.white, AuralysTheme.accentCyan], startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(4, geo.size.width * prog))
                }
            }
            .frame(height: 3)

            // Quick transport row
            HStack(spacing: 22) {
                Button {
                    Haptics.light()
                    player.skipPrevious()
                } label: {
                    Image(systemName: "backward.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 30)
                }
                .buttonStyle(.plain)

                Button {
                    Haptics.medium()
                    player.togglePlayPause()
                } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(.black)
                        .frame(width: 34, height: 34)
                        .background(Color.white, in: Circle())
                }
                .buttonStyle(.plain)

                Button {
                    Haptics.light()
                    player.skipNext()
                } label: {
                    Image(systemName: "forward.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 30)
                }
                .buttonStyle(.plain)

                Spacer()

                Button {
                    Haptics.light()
                    isExpanded = false
                    onExpandPlayer()
                } label: {
                    Text("Buka")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(AuralysTheme.accentCyan)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .frame(maxWidth: 344)
        .background(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(Color(red: 16.0 / 255.0, green: 16.0 / 255.0, blue: 22.0 / 255.0).opacity(0.94))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(Color.white.opacity(0.24), lineWidth: 0.9)
        )
        .shadow(color: .black.opacity(0.55), radius: 22, y: 10)
    }
}

/// Lightweight 4-bar live audio spectrum indicator (zero audio-tap overhead)
struct LiveMiniSpectrumBars: View {
    let isPlaying: Bool
    @State private var phase = false

    var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(0..<4, id: \.self) { idx in
                let activeH: CGFloat = {
                    switch idx {
                    case 0: return phase ? 11 : 4
                    case 1: return phase ? 5 : 12
                    case 2: return phase ? 12 : 6
                    default: return phase ? 4 : 9
                    }
                }()
                Capsule()
                    .fill(AuralysTheme.accentCyan)
                    .frame(width: 2.4, height: isPlaying ? activeH : 3.5)
                    .animation(
                        isPlaying
                            ? .easeInOut(duration: 0.38 + Double(idx) * 0.08).repeatForever(autoreverses: true)
                            : .easeOut(duration: 0.2),
                        value: phase
                    )
            }
        }
        .onAppear {
            if isPlaying { phase = true }
        }
        .onChange(of: isPlaying) { _, playing in
            phase = playing
        }
    }
}
