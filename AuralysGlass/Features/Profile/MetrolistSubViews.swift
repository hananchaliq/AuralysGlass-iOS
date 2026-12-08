import SwiftUI

// MARK: - 1. Riwayat Pemutaran (Listening History)

struct ListeningHistoryView: View {
    @Environment(AudioPlayerEngine.self) private var player
    @Environment(ListeningStatsManager.self) private var statsManager

    @State private var showClearAlert = false

    private var ytHistory: [Track] {
        player.combinedYTMusicHistory
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            LazyVStack(alignment: .leading, spacing: 12) {
                if !ytHistory.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Riwayat & Favorit YouTube Music")
                                    .font(.headline.weight(.bold))
                                    .foregroundStyle(.white)
                                Text("\(ytHistory.count) lagu tersinkron • Prioritas #1 Smart Shuffle")
                                    .font(.caption)
                                    .foregroundStyle(AuralysTheme.accentCyan)
                            }
                            Spacer()
                            Button {
                                Haptics.medium()
                                player.playShuffled(tracks: ytHistory, fromPlaylist: false)
                            } label: {
                                Label("Acak", systemImage: "shuffle")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(.black)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .background(Color.white, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }

                        ForEach(ytHistory.prefix(35)) { track in
                            TrackRowView(track: track) {
                                player.play(track: track, inQueue: ytHistory)
                            }
                        }
                    }
                    .padding(.bottom, 8)
                }

                if statsManager.history.isEmpty && ytHistory.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.system(size: 38))
                            .foregroundStyle(AuralysTheme.textTertiary)
                        Text("Belum ada riwayat pemutaran")
                            .font(.headline)
                            .foregroundStyle(.white)
                        Text("Masuk akun YouTube Music atau putar lagu di Aurora agar riwayat otomatis tersinkron di sini.")
                            .font(.caption)
                            .foregroundStyle(AuralysTheme.textSecondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 64)
                } else if !statsManager.history.isEmpty {
                    Text("Baru Diputar di Perangkat")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.top, 4)

                    let tracks = statsManager.history.map(\.track)
                    ForEach(statsManager.history) { entry in
                        TrackRowView(track: entry.track) {
                            player.play(track: entry.track, inQueue: tracks)
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, AuralysTheme.bottomContentInsetWithMiniPlayer)
        }
        .background(AuralysTheme.obsidianBase.ignoresSafeArea())
        .navigationTitle("Riwayat")
        .navigationBarTitleDisplayMode(.large)
        .refreshable {
            await player.syncYTMusicAccountData()
        }
        .task {
            if player.ytMusicHistory.isEmpty {
                await player.syncYTMusicAccountData()
            }
        }
        .toolbar {
            if !statsManager.history.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Hapus") {
                        showClearAlert = true
                    }
                    .foregroundStyle(AuralysTheme.accentRose)
                }
            }
        }
        .confirmationDialog("Hapus seluruh riwayat pemutaran?", isPresented: $showClearAlert, titleVisibility: .visible) {
            Button("Hapus Riwayat", role: .destructive) {
                Task { await statsManager.clearHistory() }
            }
            Button("Batal", role: .cancel) {}
        }
    }
}

// MARK: - 2. Statistik dan Recap (Metrolist Stats Dashboard)

struct StatsRecapView: View {
    @Environment(AudioPlayerEngine.self) private var player
    @Environment(ListeningStatsManager.self) private var statsManager

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 20) {
                StreakBannerCard(
                    streakDays: statsManager.streakDays,
                    listenedToday: statsManager.listenedToday
                )

                // Summary Stat Cards
                HStack(spacing: 12) {
                    statMetricCard(
                        value: "\(statsManager.totalMinutesListened)",
                        label: "Menit didengar",
                        icon: "headphones",
                        tint: AuralysTheme.accentCyan
                    )
                    statMetricCard(
                        value: "\(statsManager.history.count)",
                        label: "Total putar",
                        icon: "play.circle.fill",
                        tint: AuralysTheme.accentIndigo
                    )
                }

                // Top Songs
                if !statsManager.topTracks.isEmpty {
                    let topList = statsManager.topTracks.prefix(15).map(\.track)
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("Lagu Terpopuler Kamu")
                                .font(.headline.weight(.bold))
                                .foregroundStyle(.white)
                            Spacer()
                            Button {
                                Haptics.medium()
                                if let first = topList.first {
                                    player.play(track: first, inQueue: topList)
                                }
                            } label: {
                                Text("Putar Semua")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(.black)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(Color.white, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }

                        VStack(spacing: 2) {
                            ForEach(Array(statsManager.topTracks.prefix(15).enumerated()), id: \.element.id) { idx, stat in
                                HStack(spacing: 0) {
                                    TrackRowView(track: stat.track, indexNumber: idx + 1) {
                                        player.play(track: stat.track, inQueue: topList)
                                    }
                                }
                            }
                        }
                    }
                }

                // Top Artists
                if !statsManager.topArtists.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Artis Teratas")
                            .font(.headline.weight(.bold))
                            .foregroundStyle(.white)

                        ForEach(Array(statsManager.topArtists.prefix(8).enumerated()), id: \.offset) { idx, item in
                            HStack(spacing: 12) {
                                Text("\(idx + 1)")
                                    .font(.subheadline.monospacedDigit().weight(.bold))
                                    .foregroundStyle(AuralysTheme.textTertiary)
                                    .frame(width: 22)

                                CachedArtworkView(url: item.artworkURL, cornerRadius: 22, fallbackIcon: "person.fill", maxPixelSize: 120)
                                    .frame(width: 44, height: 44)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.artist)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.white)
                                    Text("\(item.playCount)x diputar")
                                        .font(.caption)
                                        .foregroundStyle(AuralysTheme.textSecondary)
                                }
                                Spacer()
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, AuralysTheme.bottomContentInsetWithMiniPlayer)
        }
        .background(AuralysTheme.obsidianBase.ignoresSafeArea())
        .navigationTitle("Statistik & Recap")
        .navigationBarTitleDisplayMode(.large)
    }

    private func statMetricCard(value: String, label: String, icon: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(tint)
            Text(value)
                .font(.system(size: 26, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
            Text(label)
                .font(.caption)
                .foregroundStyle(AuralysTheme.textSecondary)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AuralysTheme.cardSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(AuralysTheme.hairlineBorder, lineWidth: 0.7)
        )
    }
}

// MARK: - 3. Ekualiser, Tempo / Pitch (Slowed & Sped Up) & SponsorBlock (Metrolist Audio Engine)

struct AudioFXControlView: View {
    @Environment(AudioPlayerEngine.self) private var player

    var body: some View {
        @Bindable var bindablePlayer = player

        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 20) {
                // 12 Auralys-Style Audio Effect Templates (8D Audio, Slowed + Reverb, Nightcore, Lo-Fi, Underwater...)
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Label("Template Efek Audio", systemImage: "sparkles")
                            .font(.headline.weight(.bold))
                            .foregroundStyle(.white)
                        Spacer()
                        Text("\(AudioEffectTemplate.allCases.count) preset DSP")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(AuralysTheme.textSecondary)
                    }

                    LazyVGrid(
                        columns: [GridItem(.flexible(minimum: 0), spacing: 10), GridItem(.flexible(minimum: 0), spacing: 10)],
                        spacing: 10
                    ) {
                        ForEach(AudioEffectTemplate.allCases) { tpl in
                            let active = player.effectTemplate == tpl
                            Button {
                                Haptics.medium()
                                withAnimation(AuralysTheme.glassSpring) {
                                    player.applyEffectTemplate(tpl)
                                }
                            } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(tpl.rawValue)
                                        .font(.subheadline.weight(.bold))
                                        .foregroundStyle(active ? .black : .white)
                                        .lineLimit(1)
                                    Text(tpl.subtitle)
                                        .font(.caption2)
                                        .foregroundStyle(active ? .black.opacity(0.68) : AuralysTheme.textSecondary)
                                        .lineLimit(1)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 13)
                                .padding(.vertical, 12)
                                .background(
                                    active ? Color.white : AuralysTheme.cardSurface,
                                    in: RoundedRectangle(cornerRadius: 15, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                                        .strokeBorder(active ? Color.clear : AuralysTheme.hairlineBorder, lineWidth: 0.7)
                                )
                            }
                            .buttonStyle(TactileBounceButtonStyle(pressedScale: 0.96))
                        }
                    }
                }

                // Live 8D Spatial Audio + Reverb + Tone Filter DSP Card
                VStack(alignment: .leading, spacing: 14) {
                    Toggle(isOn: $bindablePlayer.spatial8DEnabled) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("8D Spatial Audio (360° L↔R)")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                            Text("Rotasi audio ruang 360° real-time (paling terasa dengan headphone/earphone).")
                                .font(.caption2)
                                .foregroundStyle(AuralysTheme.textSecondary)
                        }
                    }
                    .tint(AuralysTheme.accentCyan)

                    Divider().overlay(AuralysTheme.hairlineBorder)

                    HStack {
                        Text("Kedalaman Reverb / Gema")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                        Spacer()
                        Text("\(Int((player.reverbWet * 100).rounded()))%")
                            .font(.subheadline.monospacedDigit().weight(.bold))
                            .foregroundStyle(AuralysTheme.accentCyan)
                    }
                    Slider(value: $bindablePlayer.reverbWet, in: 0...1, step: 0.02)
                        .tint(AuralysTheme.accentCyan)

                    Divider().overlay(AuralysTheme.hairlineBorder)

                    HStack {
                        Text("Filter Karakter")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.white)
                        Spacer()
                        HStack(spacing: 6) {
                            ForEach(AudioToneFilterMode.allCases) { mode in
                                let active = player.toneFilterMode == mode
                                Button {
                                    Haptics.selection()
                                    player.toneFilterMode = mode
                                } label: {
                                    Text(mode.rawValue)
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(active ? .black : .white)
                                        .padding(.horizontal, 11)
                                        .padding(.vertical, 6)
                                        .background(active ? Color.white : AuralysTheme.cardSurfaceElevated, in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(16)
                .background(AuralysTheme.cardSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                // Quick Slowed / Sped Up Mood Presets
                VStack(alignment: .leading, spacing: 12) {
                    Text("Preset Cepat (Slowed / Sped Up)")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(.white)

                    LazyVGrid(
                        columns: [GridItem(.flexible(minimum: 0), spacing: 10), GridItem(.flexible(minimum: 0), spacing: 10)],
                        spacing: 10
                    ) {
                        ForEach(PlaybackMoodPreset.allCases) { preset in
                            let isActive = abs(player.playbackRate - preset.rate) < 0.02
                                && player.pitchShiftWithSpeed == preset.pitchShiftEnabled
                            Button {
                                Haptics.medium()
                                player.applyMoodPreset(preset)
                            } label: {
                                VStack(spacing: 4) {
                                    Text(preset.rawValue)
                                        .font(.subheadline.weight(.bold))
                                        .foregroundStyle(isActive ? .black : .white)
                                    Text(String(format: "%.2fx", preset.rate))
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(isActive ? .black.opacity(0.75) : AuralysTheme.textSecondary)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .background(
                                    isActive ? Color.white : AuralysTheme.cardSurface,
                                    in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                // Fine Tempo & Pitch Controls
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text("Kecepatan (Tempo)")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                        Spacer()
                        Text(String(format: "%.2fx", player.playbackRate))
                            .font(.subheadline.monospacedDigit().weight(.bold))
                            .foregroundStyle(AuralysTheme.accentCyan)
                    }

                    Slider(value: $bindablePlayer.playbackRate, in: 0.50...2.00, step: 0.01)
                        .tint(AuralysTheme.accentCyan)

                    Toggle(isOn: $bindablePlayer.pitchShiftWithSpeed) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Ubah Pitch Mengikuti Speed (Varispeed)")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.white)
                            Text("Aktifkan agar mode Slowed / Sped Up terdengar autentik seperti versi viral.")
                                .font(.caption2)
                                .foregroundStyle(AuralysTheme.textSecondary)
                        }
                    }
                    .tint(AuralysTheme.accentCyan)
                }
                .padding(16)
                .background(AuralysTheme.cardSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                // Auvalys 5-Band Graphic Equalizer & Headphone Profiles
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text("Ekualiser 5-Band & Profil Headphone")
                            .font(.headline.weight(.bold))
                            .foregroundStyle(.white)
                        Spacer()
                        Text(player.eqPreset.rawValue)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(AuralysTheme.accentCyan)
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(AudioEQPreset.allCases.filter { $0 != .custom }) { preset in
                                let active = player.eqPreset == preset
                                Button {
                                    Haptics.selection()
                                    player.eqPreset = preset
                                } label: {
                                    Text(preset.rawValue)
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(active ? .black : .white)
                                        .padding(.horizontal, 13)
                                        .padding(.vertical, 8)
                                        .background(active ? Color.white : AuralysTheme.cardSurfaceElevated, in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    let bandLabels = ["60Hz", "230Hz", "910Hz", "3.6kHz", "14kHz"]
                    VStack(spacing: 10) {
                        ForEach(0..<5, id: \.self) { idx in
                            let val = player.eqBandsDB.indices.contains(idx) ? player.eqBandsDB[idx] : 0
                            HStack(spacing: 10) {
                                Text(bandLabels[idx])
                                    .font(.caption2.monospacedDigit().weight(.semibold))
                                    .foregroundStyle(AuralysTheme.textSecondary)
                                    .frame(width: 44, alignment: .leading)

                                Slider(
                                    value: Binding(
                                        get: { player.eqBandsDB.indices.contains(idx) ? player.eqBandsDB[idx] : 0 },
                                        set: { newVal in
                                            var updated = player.eqBandsDB.count == 5 ? player.eqBandsDB : [0, 0, 0, 0, 0]
                                            updated[idx] = newVal
                                            player.eqBandsDB = updated
                                            player.eqPreset = .custom
                                        }
                                    ),
                                    in: -10.0...10.0,
                                    step: 0.5
                                )
                                .tint(AuralysTheme.accentCyan)

                                Text(String(format: "%+.1f", val))
                                    .font(.caption2.monospacedDigit().weight(.bold))
                                    .foregroundStyle(.white)
                                    .frame(width: 36, alignment: .trailing)
                            }
                        }
                    }
                }
                .padding(16)
                .background(AuralysTheme.cardSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                // Crossfade & Metrolist SponsorBlock & Lyrics Offset
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text("Crossfade Transisi Lagu")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.white)
                        Spacer()
                        Text(player.crossfadeSeconds < 1.0 ? "Mati" : "\(Int(player.crossfadeSeconds)) dtk")
                            .font(.caption.monospacedDigit().weight(.bold))
                            .foregroundStyle(AuralysTheme.accentCyan)
                    }

                    Slider(value: $bindablePlayer.crossfadeSeconds, in: 0...8, step: 1)
                        .tint(AuralysTheme.accentCyan)

                    Divider().overlay(AuralysTheme.hairlineBorder)

                    Toggle(isOn: $bindablePlayer.dynamicIslandLyricsEnabled) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Dynamic Island Lirik Melayang")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.white)
                            Text("Tampilkan kapsul lirik aktif & waveform di bagian atas layar saat menjelajah.")
                                .font(.caption2)
                                .foregroundStyle(AuralysTheme.textSecondary)
                        }
                    }
                    .tint(AuralysTheme.accentCyan)

                    Divider().overlay(AuralysTheme.hairlineBorder)

                    Toggle(isOn: $bindablePlayer.sponsorBlockEnabled) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("SponsorBlock (Lewati Intro/Non-Musik)")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.white)
                            Text("Otomatis melompati segmen sponsor, intro panjang, dan bagian non-musik.")
                                .font(.caption2)
                                .foregroundStyle(AuralysTheme.textSecondary)
                        }
                    }
                    .tint(AuralysTheme.accentCyan)

                    Divider().overlay(AuralysTheme.hairlineBorder)

                    HStack {
                        Text("Sinkronisasi Timing Lirik")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.white)
                        Spacer()
                        Text(String(format: "%+.1f dtk", player.lyricsTimingOffsetSeconds))
                            .font(.caption.monospacedDigit().weight(.bold))
                            .foregroundStyle(AuralysTheme.accentCyan)
                    }

                    Slider(value: $bindablePlayer.lyricsTimingOffsetSeconds, in: -2.0...2.0, step: 0.1)
                        .tint(AuralysTheme.accentCyan)
                }
                .padding(16)
                .background(AuralysTheme.cardSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, AuralysTheme.bottomContentInsetWithMiniPlayer)
        }
        .background(AuralysTheme.obsidianBase.ignoresSafeArea())
        .navigationTitle("Audio & Tempo FX")
        .navigationBarTitleDisplayMode(.large)
    }
}

// MARK: - 4. Local / Smart Playlist Detail View

struct LocalPlaylistDetailView: View {
    let playlist: LocalPlaylist

    @Environment(AudioPlayerEngine.self) private var player

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 18) {
                CachedArtworkView(
                    url: playlist.tracks.first?.highResArtworkURL,
                    cornerRadius: 20,
                    fallbackIcon: "music.note.list",
                    maxPixelSize: 500
                )
                .frame(width: 200, height: 200)
                .padding(.top, 12)

                VStack(spacing: 4) {
                    Text(playlist.title)
                        .font(.title2.weight(.bold))
                        .foregroundStyle(.white)
                    Text("\(playlist.tracks.count) lagu\(playlist.isSyncedWithYTMusic ? " • Tersinkron YT Music" : "")")
                        .font(.caption)
                        .foregroundStyle(AuralysTheme.textSecondary)
                }

                if !playlist.tracks.isEmpty {
                    HStack(spacing: 12) {
                        Button {
                            Haptics.medium()
                            player.play(track: playlist.tracks[0], inQueue: playlist.tracks, fromPlaylist: true)
                        } label: {
                            Label("Putar", systemImage: "play.fill")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(.black)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(Color.white, in: Capsule())
                        }
                        .buttonStyle(.plain)

                        Button {
                            Haptics.medium()
                            player.playShuffled(tracks: playlist.tracks)
                        } label: {
                            Label("Acak", systemImage: "shuffle")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(AuralysTheme.cardSurface, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 16)

                    LazyVStack(spacing: 2) {
                        ForEach(Array(playlist.tracks.enumerated()), id: \.offset) { idx, track in
                            TrackRowView(track: track, indexNumber: idx + 1) {
                                player.play(track: track, inQueue: playlist.tracks)
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                } else {
                    Text("Playlist ini masih kosong. Tambahkan lagu dari menu titik tiga pada lagu mana saja.")
                        .font(.subheadline)
                        .foregroundStyle(AuralysTheme.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                        .padding(.top, 24)
                }
            }
            .padding(.bottom, AuralysTheme.bottomContentInsetWithMiniPlayer)
        }
        .background(AuralysTheme.obsidianBase.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
    }
}
