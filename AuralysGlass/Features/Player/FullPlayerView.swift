import SwiftUI

private enum PlayerCenterMode: String, CaseIterable, Identifiable {
    case cover = "Cover"
    case lyrics = "Lirik"
    case chords = "Chord"

    var id: String { rawValue }
}

struct FullPlayerView: View {
    @Environment(AudioPlayerEngine.self) private var player
    @Environment(YTMusicAuthManager.self) private var authManager
    @Environment(OfflineDownloadManager.self) private var downloadManager
    @Environment(ListenTogetherManager.self) private var listenTogether
    @Environment(\.dismiss) private var dismiss

    @State private var centerMode: PlayerCenterMode = ProcessInfo.processInfo.arguments.contains("--preview-lyrics") ? .lyrics : .cover
    @State private var showQueueSheet = false
    @State private var showAudioFXSheet = false
    @State private var showStoryCardSheet = false
    @State private var showListenTogetherSheet = false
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

                    if let notice = player.sponsorBlockNotice {
                        Label(notice, systemImage: "forward.end.alt.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 6)
                            .background(AuralysTheme.accentMint, in: Capsule())
                            .transition(.move(edge: .top).combined(with: .opacity))
                            .padding(.bottom, 6)
                    }

                    // Auvalys 3-Mode Pill Switcher: Cover | Lirik Per-Kata | Chord Gitar
                    HStack(spacing: 4) {
                        ForEach(PlayerCenterMode.allCases) { mode in
                            let active = centerMode == mode
                            Button {
                                Haptics.selection()
                                withAnimation(AuralysTheme.glassSpring) {
                                    centerMode = mode
                                }
                            } label: {
                                Text(mode.rawValue)
                                    .font(.caption.weight(active ? .bold : .semibold))
                                    .foregroundStyle(active ? .black : .white.opacity(0.76))
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 6)
                                    .background(active ? Color.white : Color.clear, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(3)
                    .liquidGlass(.capsule)
                    .padding(.bottom, 6)

                    switch centerMode {
                    case .cover:
                        artworkHeroSection(track: track)
                            .transition(.opacity.combined(with: .scale(scale: 0.97)))
                    case .lyrics:
                        SyncedLyricsView(onOpenStoryCard: {
                            showStoryCardSheet = true
                        })
                        .transition(.opacity.combined(with: .scale(scale: 0.97)))
                    case .chords:
                        GuitarChordsView(track: track)
                            .transition(.opacity.combined(with: .scale(scale: 0.97)))
                    }

                    Spacer(minLength: 8)

                    VStack(spacing: 16) {
                        trackMetaHeader(track: track)
                        liquidGlassScrubber
                        primaryTransportControls
                        bottomUtilityGlassBar(track: track)
                    }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 16)
                }
            } else {
                VStack(spacing: 14) {
                    Image(systemName: "music.note")
                        .font(.largeTitle)
                        .foregroundStyle(AuralysTheme.textTertiary)
                    Text("Tidak ada lagu diputar")
                        .font(.headline)
                    Button("Tutup") { dismiss() }
                        .buttonStyle(.borderedProminent)
                }
            }
        }
        .animation(AuralysTheme.glassSpring, value: centerMode)
        .animation(AuralysTheme.glassSpring, value: player.sponsorBlockNotice)
        .sheet(isPresented: $showQueueSheet) {
            QueueSheetView()
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showStoryCardSheet) {
            if let track = player.currentTrack {
                LyricStoryCardSheet(track: track, lyrics: player.currentLyrics)
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
            }
        }
        .sheet(isPresented: $showListenTogetherSheet) {
            ListenTogetherSheet()
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showAudioFXSheet) {
            NavigationStack {
                AudioFXControlView()
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("Selesai") { showAudioFXSheet = false }
                                .fontWeight(.semibold)
                        }
                    }
            }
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
            .accessibilityLabel("Tutup pemutar")

            Spacer()

            // Codec + Tempo/Speed Badge (tappable to open Slowed/Sped Up FX!)
            Button {
                Haptics.light()
                showAudioFXSheet = true
            } label: {
                HStack(spacing: 6) {
                    Circle()
                        .fill(player.isPlayingOffline ? AuralysTheme.accentMint : AuralysTheme.accentCyan)
                        .frame(width: 6, height: 6)
                    let speedLabel = player.playbackRate == 1.0 ? "AD-FREE" : String(format: "%.2fx", player.playbackRate)
                    Text("\(player.activeStreamBadge) • \(speedLabel)")
                        .font(.system(size: 10.5, weight: .bold, design: .rounded))
                        .tracking(0.8)
                        .foregroundStyle(.white.opacity(0.94))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .liquidGlass(.capsule, interactive: true)
            }
            .buttonStyle(.plain)

            Spacer()

            Menu {
                Button {
                    showStoryCardSheet = true
                } label: {
                    Label("Poster & Story Lirik", systemImage: "photo.on.rectangle.angled")
                }

                Button {
                    showListenTogetherSheet = true
                } label: {
                    Label(
                        listenTogether.isActive ? "Dengar Bersama (\(listenTogether.roomCode))" : "Dengar Bersama (Ruang Sync)",
                        systemImage: "person.2.wave.2"
                    )
                }

                Button {
                    showAudioFXSheet = true
                } label: {
                    Label("EQ 5-Band, Tempo & Crossfade", systemImage: "slider.vertical.3")
                }

                Menu("Timer Tidur") {
                    Button("15 Menit") { player.setSleepTimer(minutes: 15) }
                    Button("30 Menit") { player.setSleepTimer(minutes: 30) }
                    Button("45 Menit") { player.setSleepTimer(minutes: 45) }
                    Button("60 Menit") { player.setSleepTimer(minutes: 60) }
                    if player.sleepTimerRemainingSeconds != nil {
                        Button("Matikan Timer", role: .destructive) {
                            player.setSleepTimer(minutes: nil)
                        }
                    }
                }

                if downloadManager.isDownloaded(track.id) {
                    Button(role: .destructive) {
                        Task { await downloadManager.delete(trackID: track.id) }
                    } label: {
                        Label("Hapus File Offline", systemImage: "trash")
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
                        Label("Unduh Offline", systemImage: "arrow.down.circle")
                    }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .liquidGlass(.circle, interactive: true)
            }
            .accessibilityLabel("Opsi pemutar")
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 8)
    }

    // MARK: - Edge-to-Edge Square Cropped Artwork Hero

    private func artworkHeroSection(track: Track) -> some View {
        GeometryReader { geo in
            let side = max(140, min(geo.size.width - 48, geo.size.height - 16, 356))
            VStack {
                Spacer(minLength: 0)
                CachedArtworkView(url: track.highResArtworkURL, cornerRadius: 24, maxPixelSize: 800)
                    .frame(width: side, height: side)
                    .scaleEffect(player.isPlaying ? 1.0 : 0.89)
                    .shadow(color: .black.opacity(player.isPlaying ? 0.52 : 0.28), radius: player.isPlaying ? 30 : 16, y: 14)
                    .animation(AuralysTheme.artworkSpring, value: player.isPlaying)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: - Title (Marquee), Artist & Like Button

    private func trackMetaHeader(track: Track) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                MarqueeText(
                    text: track.title,
                    font: .system(size: 22, weight: .bold, design: .rounded),
                    color: .white
                )
                .frame(height: 28)

                Text(track.artist)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(AuralysTheme.textSecondary)
                    .lineLimit(1)

                if let error = player.playbackError {
                    Button {
                        Haptics.medium()
                        player.retryCurrentTrack()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.clockwise")
                                .font(.caption2.weight(.bold))
                            Text("\(error) • Ketuk untuk coba lagi")
                                .font(.caption)
                                .lineLimit(2)
                        }
                        .foregroundStyle(AuralysTheme.accentRose)
                    }
                    .buttonStyle(.plain)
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
            .accessibilityLabel(player.isLiked(track.id) ? "Batal sukai lagu" : "Sukai lagu di YouTube Music")
        }
    }

    // MARK: - Interactive Glass Scrubber

    private var liquidGlassScrubber: some View {
        VStack(spacing: 8) {
            GeometryReader { geo in
                let barHeight: CGFloat = isDraggingScrubber ? 11 : 5.5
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
            .animation(.easeOut(duration: 0.14), value: isDraggingScrubber)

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
            .accessibilityLabel("Acak")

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
            .accessibilityLabel("Lagu sebelumnya")

            Spacer()

            Button {
                Haptics.medium()
                player.togglePlayPause()
            } label: {
                ZStack {
                    Circle()
                        .fill(Color.white)
                        .frame(width: 72, height: 72)

                    if player.isBuffering {
                        ProgressView()
                            .tint(.black)
                            .scaleEffect(1.1)
                    } else {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 28, weight: .bold))
                            .foregroundStyle(.black)
                            .offset(x: player.isPlaying ? 0 : 2)
                            .contentTransition(.symbolEffect(.replace))
                    }
                }
                .shadow(color: .white.opacity(0.22), radius: 14)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(player.isPlaying ? "Jeda" : "Putar")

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
            .accessibilityLabel("Lagu berikutnya")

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
            .accessibilityLabel("Mode ulangi")
        }
    }

    // MARK: - Bottom Liquid Glass Utility Pill

    private func bottomUtilityGlassBar(track: Track) -> some View {
        AdaptiveGlassContainer(spacing: 10) {
            HStack(spacing: 6) {
                Button {
                    Haptics.selection()
                    withAnimation(AuralysTheme.glassSpring) {
                        centerMode = (centerMode == .lyrics) ? .cover : .lyrics
                    }
                } label: {
                    Image(systemName: centerMode == .lyrics ? "quote.bubble.fill" : "quote.bubble")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(centerMode == .lyrics ? AuralysTheme.accentCyan : .white.opacity(0.88))
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Lirik karaoke")

                Button {
                    Haptics.light()
                    showStoryCardSheet = true
                } label: {
                    Image(systemName: "sparkles.rectangle.stack")
                        .font(.system(size: 17.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.88))
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Buat Poster Story Lirik")

                Button {
                    Haptics.light()
                    showListenTogetherSheet = true
                } label: {
                    Image(systemName: listenTogether.isActive ? "person.2.wave.2.fill" : "person.2.wave.2")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(listenTogether.isActive ? AuralysTheme.accentMint : .white.opacity(0.88))
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Dengar Bersama")

                Button {
                    Haptics.light()
                    showAudioFXSheet = true
                } label: {
                    Image(systemName: "slider.vertical.3")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle((player.playbackRate != 1.0 || player.eqPreset != .flat) ? AuralysTheme.accentCyan : .white.opacity(0.88))
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Ekualiser & Tempo FX")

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
                                .foregroundStyle(downloadManager.isDownloaded(track.id) ? AuralysTheme.accentMint : .white.opacity(0.88))
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Unduh offline")

                Button {
                    Haptics.light()
                    showQueueSheet = true
                } label: {
                    Image(systemName: "list.bullet")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.88))
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Antrean putar")
            }
            .padding(.horizontal, 10)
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
