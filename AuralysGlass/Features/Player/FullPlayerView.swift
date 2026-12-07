import SwiftUI

struct FullPlayerView: View {
    @Environment(AudioPlayerEngine.self) private var player
    @Environment(YTMusicAuthManager.self) private var authManager
    @Environment(OfflineDownloadManager.self) private var downloadManager
    @Environment(\.dismiss) private var dismiss

    @State private var showLyrics = ProcessInfo.processInfo.arguments.contains("--preview-lyrics")
    @State private var showQueueSheet = false
    @State private var isDraggingScrubber = false
    @State private var dragProgress: Double = 0

    private var displayedTime: Double {
        isDraggingScrubber ? dragProgress * max(player.duration, 1) : player.currentTime
    }

    private var progressRatio: Double {
        guard player.duration > 0 else { return 0 }
        return isDraggingScrubber ? dragProgress : min(max(player.currentTime / player.duration, 0), 1)
    }

    var body: some View {
        ZStack {
            AmbientMeshBackground(artworkURL: player.currentTrack?.highResArtworkURL, intensity: 1.0)

            if let track = player.currentTrack {
                VStack(spacing: 0) {
                    topBar(track: track)

                    if showLyrics {
                        SyncedLyricsView()
                            .transition(.opacity.combined(with: .scale(scale: 0.97)))
                    } else {
                        artworkHeroSection(track: track)
                            .transition(.opacity.combined(with: .scale(scale: 0.97)))
                    }

                    Spacer(minLength: 10)

                    VStack(spacing: 18) {
                        trackMetaHeader(track: track)
                        liquidGlassScrubber
                        primaryTransportControls
                        bottomUtilityGlassBar(track: track)
                    }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 18)
                }
            } else {
                VStack(spacing: 14) {
                    Image(systemName: "music.note")
                        .font(.largeTitle)
                        .foregroundStyle(AuralysTheme.textTertiary)
                    Text("No Track Playing")
                        .font(.headline)
                    Button("Close") { dismiss() }
                        .buttonStyle(.borderedProminent)
                }
            }
        }
        .animation(AuralysTheme.glassSpring, value: showLyrics)
        .sheet(isPresented: $showQueueSheet) {
            QueueSheetView()
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .preferredColorScheme(.dark)
    }

    // MARK: - Top Bar

    private func topBar(track: Track) -> some View {
        HStack {
            Button {
                Haptics.light()
                dismiss()
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .liquidGlass(.circle, interactive: true)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss player")

            Spacer()

            // Ad-free & Codec quality badge
            HStack(spacing: 6) {
                Circle()
                    .fill(player.isPlayingOffline ? AuralysTheme.accentMint : AuralysTheme.accentCyan)
                    .frame(width: 6, height: 6)
                Text("\(player.activeStreamBadge) • AD-FREE")
                    .font(.system(size: 10.5, weight: .bold, design: .rounded))
                    .tracking(0.8)
                    .foregroundStyle(.white.opacity(0.92))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .liquidGlass(.capsule)

            Spacer()

            Menu {
                Menu("Sleep Timer") {
                    Button("15 Minutes") { player.setSleepTimer(minutes: 15) }
                    Button("30 Minutes") { player.setSleepTimer(minutes: 30) }
                    Button("45 Minutes") { player.setSleepTimer(minutes: 45) }
                    Button("60 Minutes") { player.setSleepTimer(minutes: 60) }
                    if player.sleepTimerRemainingSeconds != nil {
                        Button("Turn Off Timer", role: .destructive) {
                            player.setSleepTimer(minutes: nil)
                        }
                    }
                }

                if downloadManager.isDownloaded(track.id) {
                    Button(role: .destructive) {
                        Task { await downloadManager.delete(trackID: track.id) }
                    } label: {
                        Label("Delete Offline Copy", systemImage: "trash")
                    }
                } else {
                    Button {
                        Task {
                            await downloadManager.download(
                                track: track,
                                session: authManager.session,
                                quality: player.preferredQuality
                            )
                        }
                    } label: {
                        Label("Download Offline", systemImage: "arrow.down.circle")
                    }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .liquidGlass(.circle, interactive: true)
            }
            .accessibilityLabel("Player options")
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 8)
    }

    // MARK: - Artwork Hero

    private func artworkHeroSection(track: Track) -> some View {
        GeometryReader { geo in
            let side = max(120, min(geo.size.width - 48, geo.size.height - 16, 360))
            VStack {
                Spacer(minLength: 0)
                CachedArtworkView(url: track.highResArtworkURL, cornerRadius: 28)
                    .frame(width: side, height: side)
                    .scaleEffect(player.isPlaying ? 1.0 : 0.89)
                    .shadow(color: .black.opacity(player.isPlaying ? 0.55 : 0.30), radius: player.isPlaying ? 34 : 18, y: 18)
                    .animation(AuralysTheme.artworkSpring, value: player.isPlaying)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: - Track Title, Artist & Synced Like Button

    private func trackMetaHeader(track: Track) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(track.title)
                    .font(.system(size: 23, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(1)

                Text(track.artist)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(AuralysTheme.textSecondary)
                    .lineLimit(1)

                if let error = player.playbackError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(AuralysTheme.accentRose)
                        .lineLimit(2)
                }
            }

            Spacer(minLength: 8)

            Button {
                Haptics.medium()
                Task { await player.toggleLike(for: track) }
            } label: {
                Image(systemName: player.isLiked(track.id) ? "heart.fill" : "heart")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(player.isLiked(track.id) ? AuralysTheme.accentRose : .white)
                    .symbolEffect(.bounce, value: player.isLiked(track.id))
                    .frame(width: 46, height: 46)
                    .liquidGlass(.circle, interactive: true)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(player.isLiked(track.id) ? "Unlike song" : "Like song on YouTube Music")
        }
    }

    // MARK: - Interactive Glass Scrubber

    private var liquidGlassScrubber: some View {
        VStack(spacing: 8) {
            GeometryReader { geo in
                let barHeight: CGFloat = isDraggingScrubber ? 11 : 6
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.20))
                        .frame(height: barHeight)

                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [Color.white, AuralysTheme.accentCyan],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: max(barHeight, geo.size.width * progressRatio), height: barHeight)
                        .shadow(color: AuralysTheme.accentCyan.opacity(0.45), radius: 8)
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            if !isDraggingScrubber {
                                Haptics.light()
                                isDraggingScrubber = true
                            }
                            let ratio = min(max(value.location.x / max(geo.size.width, 1), 0), 1)
                            dragProgress = ratio
                        }
                        .onEnded { value in
                            let ratio = min(max(value.location.x / max(geo.size.width, 1), 0), 1)
                            isDraggingScrubber = false
                            player.seek(to: ratio * max(player.duration, 1))
                        }
                )
            }
            .frame(height: 26)
            .animation(.easeOut(duration: 0.16), value: isDraggingScrubber)

            HStack {
                Text(formatTime(displayedTime))
                Spacer()
                if let sleep = player.sleepTimerRemainingSeconds {
                    Label(formatTime(Double(sleep)), systemImage: "moon.zzz.fill")
                        .foregroundStyle(AuralysTheme.accentCyan)
                    Spacer()
                }
                Text("-\(formatTime(max(player.duration - displayedTime, 0)))")
            }
            .font(.caption.monospacedDigit().weight(.medium))
            .foregroundStyle(AuralysTheme.textSecondary)
        }
    }

    // MARK: - Primary Transport Controls

    private var primaryTransportControls: some View {
        HStack(spacing: 0) {
            Button {
                Haptics.selection()
                player.toggleShuffle()
            } label: {
                Image(systemName: "shuffle")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(player.isShuffleEnabled ? AuralysTheme.accentCyan : AuralysTheme.textSecondary)
                    .frame(width: 46, height: 46)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Shuffle")

            Spacer()

            Button {
                Haptics.light()
                player.skipPrevious()
            } label: {
                Image(systemName: "backward.fill")
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 56, height: 56)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Previous track")

            Spacer()

            Button {
                Haptics.medium()
                player.togglePlayPause()
            } label: {
                Group {
                    if player.isBuffering {
                        ProgressView()
                            .tint(.white)
                            .scaleEffect(1.25)
                    } else {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 30, weight: .bold))
                            .offset(x: player.isPlaying ? 0 : 2)
                            .contentTransition(.symbolEffect(.replace))
                    }
                }
                .foregroundStyle(.white)
                .frame(width: 78, height: 78)
                .liquidGlass(.circle, interactive: true)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(player.isPlaying ? "Pause" : "Play")

            Spacer()

            Button {
                Haptics.light()
                player.skipNext()
            } label: {
                Image(systemName: "forward.fill")
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 56, height: 56)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Next track")

            Spacer()

            Button {
                Haptics.selection()
                player.cycleRepeatMode()
            } label: {
                Image(systemName: player.repeatMode.iconName)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(player.repeatMode != .off ? AuralysTheme.accentCyan : AuralysTheme.textSecondary)
                    .frame(width: 46, height: 46)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Repeat mode")
        }
    }

    // MARK: - Bottom Liquid Glass Utility Pill

    private func bottomUtilityGlassBar(track: Track) -> some View {
        AdaptiveGlassContainer(spacing: 12) {
            HStack(spacing: 10) {
                Button {
                    Haptics.selection()
                    withAnimation(AuralysTheme.glassSpring) {
                        showLyrics.toggle()
                    }
                } label: {
                    Image(systemName: showLyrics ? "quote.bubble.fill" : "quote.bubble")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(showLyrics ? AuralysTheme.accentCyan : .white.opacity(0.86))
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Toggle synced lyrics")

                AirPlayRoutePickerView()
                    .frame(width: 46, height: 46)
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel("AirPlay output")

                Button {
                    Haptics.light()
                    Task {
                        if downloadManager.isDownloaded(track.id) {
                            await downloadManager.delete(trackID: track.id)
                        } else {
                            await downloadManager.download(
                                track: track,
                                session: authManager.session,
                                quality: player.preferredQuality
                            )
                        }
                    }
                } label: {
                    Group {
                        if downloadManager.isDownloading(track.id) {
                            ProgressView()
                                .tint(AuralysTheme.accentCyan)
                                .scaleEffect(0.85)
                        } else {
                            Image(systemName: downloadManager.isDownloaded(track.id) ? "arrow.down.circle.fill" : "arrow.down.circle")
                                .font(.system(size: 19, weight: .semibold))
                                .foregroundStyle(downloadManager.isDownloaded(track.id) ? AuralysTheme.accentMint : .white.opacity(0.86))
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Download offline")

                Button {
                    Haptics.light()
                    showQueueSheet = true
                } label: {
                    Image(systemName: "list.bullet")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.86))
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Show playing queue")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .liquidGlass(.capsule, interactive: true)
        }
    }

    private func formatTime(_ seconds: Double) -> String {
        guard seconds.isFinite && seconds >= 0 else { return "0:00" }
        let total = Int(seconds.rounded(.down))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
