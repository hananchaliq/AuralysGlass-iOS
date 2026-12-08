import SwiftUI

struct HomeView: View {
    let onSelectCollection: (MusicCollectionItem) -> Void
    let onQuickSearchMood: (String) -> Void
    let onOpenStats: () -> Void

    @Environment(AudioPlayerEngine.self) private var player
    @Environment(YTMusicAuthManager.self) private var authManager
    @Environment(ListeningStatsManager.self) private var statsManager

    @State private var shelves: [HomeShelf] = []
    @State private var isLoading = false
    @State private var errorMessage: String?

    private let moodChips = [
        "Podcasts", "Feel good", "Relax", "Energize", "Sad", "Commute", "Focus", "Workout"
    ]

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 4..<11: return "Selamat pagi"
        case 11..<15: return "Selamat siang"
        case 15..<19: return "Selamat sore"
        default: return "Selamat malam"
        }
    }

    /// 6 Speed Dial tracks (Recent -> Top Stats -> Live YT Music Home feed)
    private var speedDialTracks: [Track] {
        var combined: [Track] = []
        var seen = Set<String>()

        for t in player.recentlyPlayed {
            if seen.insert(t.id).inserted { combined.append(t) }
        }
        for stat in statsManager.topTracks {
            if seen.insert(stat.track.id).inserted { combined.append(stat.track) }
        }
        for shelf in shelves {
            for t in shelf.tracks {
                if seen.insert(t.id).inserted { combined.append(t) }
            }
        }
        return Array(combined.prefix(6))
    }

    private var continueListeningTracks: [Track] {
        if !player.recentlyPlayed.isEmpty {
            return Array(player.recentlyPlayed.prefix(10))
        }
        return Array(shelves.flatMap(\.tracks).prefix(10))
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            LazyVStack(alignment: .leading, spacing: 18) {
                // Clean Non-Overlapping Header (Matches Reference Video)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Beranda")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AuralysTheme.textSecondary)

                    Text(greeting)
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)

                // 2x3 Speed Dial Grid (Exact Screenshot Layout)
                if !speedDialTracks.isEmpty {
                    speedDialGrid(tracks: speedDialTracks)
                        .padding(.horizontal, 16)
                }

                // Listening Streak Banner Card (Exact Screenshot Layout)
                Button {
                    Haptics.light()
                    onOpenStats()
                } label: {
                    StreakBannerCard(
                        streakDays: statsManager.streakDays,
                        listenedToday: statsManager.listenedToday
                    )
                }
                .buttonStyle(TactileGlassPressStyle(pressedScale: 0.97, cornerRadius: 18))
                .padding(.horizontal, 16)

                // Horizontal Mood Chips Row (Exact Screenshot Layout)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(moodChips, id: \.self) { mood in
                            Button {
                                Haptics.selection()
                                onQuickSearchMood(mood)
                            } label: {
                                Text(mood)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.white.opacity(0.90))
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 9)
                                    .background(AuralysTheme.cardSurface, in: Capsule())
                                    .overlay(
                                        Capsule().strokeBorder(AuralysTheme.hairlineBorder, lineWidth: 0.7)
                                    )
                            }
                            .buttonStyle(TactileGlassPressStyle(pressedScale: 0.93, isCapsule: true))
                        }
                    }
                    .padding(.horizontal, 16)
                }

                // "Lanjutkan" Horizontal Square Cards with White Play Badge
                if !continueListeningTracks.isEmpty {
                    continueSection(tracks: continueListeningTracks)
                }

                // Live YouTube Music Shelves
                if isLoading && shelves.isEmpty {
                    VStack(spacing: 12) {
                        ProgressView().tint(AuralysTheme.accentCyan)
                        Text("Memuat rekomendasi YouTube Music...")
                            .font(.caption)
                            .foregroundStyle(AuralysTheme.textSecondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 36)
                } else if let errorMessage, shelves.isEmpty {
                    VStack(spacing: 12) {
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundStyle(AuralysTheme.textSecondary)
                            .multilineTextAlignment(.center)
                        Button("Coba Lagi") {
                            Task { await loadHomeFeed(force: true) }
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 9)
                        .background(Color.white, in: Capsule())
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 32)
                } else {
                    ForEach(shelves) { shelf in
                        shelfSection(shelf)
                    }
                }
            }
            .padding(
                .bottom,
                player.currentTrack == nil
                    ? AuralysTheme.bottomContentInsetTabOnly
                    : AuralysTheme.bottomContentInsetWithMiniPlayer
            )
        }
        .background(AuralysTheme.obsidianBase)
        .refreshable {
            await loadHomeFeed(force: true)
        }
        .task(id: authManager.session?.updatedAt) {
            await loadHomeFeed(force: false)
        }
    }

    // MARK: - 2-Column Compact Speed Dial Grid

    private func speedDialGrid(tracks: [Track]) -> some View {
        let columns = [
            GridItem(.flexible(minimum: 0), spacing: 10),
            GridItem(.flexible(minimum: 0), spacing: 10)
        ]

        return LazyVGrid(columns: columns, spacing: 10) {
            ForEach(tracks) { track in
                Button {
                    Haptics.light()
                    player.play(track: track, inQueue: tracks)
                } label: {
                    HStack(spacing: 10) {
                        CachedArtworkView(url: track.thumbnailURL, cornerRadius: 8, maxPixelSize: 160)
                            .frame(width: 48, height: 48)

                        Text(track.title)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(6)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(AuralysTheme.cardSurface)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(
                                player.currentTrack?.id == track.id
                                    ? AuralysTheme.accentCyan.opacity(0.55)
                                    : AuralysTheme.hairlineBorder,
                                lineWidth: 0.7
                            )
                    )
                }
                .buttonStyle(TactileGlassPressStyle(pressedScale: 0.955, cornerRadius: 12))
            }
        }
    }

    // MARK: - "Lanjutkan" Horizontal Cards

    private func continueSection(tracks: [Track]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Lanjutkan")
                .font(.title3.weight(.bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 16)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 14) {
                    ForEach(tracks) { track in
                        Button {
                            Haptics.light()
                            player.play(track: track, inQueue: tracks)
                        } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                CachedArtworkView(
                                    url: track.highResArtworkURL,
                                    cornerRadius: 14,
                                    maxPixelSize: 340,
                                    showPlayBadge: true
                                )
                                .frame(width: 154, height: 154)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(track.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.white)
                                        .lineLimit(1)

                                    HStack(spacing: 4) {
                                        Text(track.artist)
                                            .lineLimit(1)
                                        if !track.formattedDuration.isEmpty {
                                            Text("• \(track.formattedDuration)")
                                        }
                                    }
                                    .font(.caption)
                                    .foregroundStyle(AuralysTheme.textSecondary)
                                }
                            }
                            .frame(width: 154, alignment: .leading)
                        }
                        .buttonStyle(TactileGlassPressStyle(pressedScale: 0.955, cornerRadius: 14))
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    // MARK: - Dynamic YT Music Shelves

    @ViewBuilder
    private func shelfSection(_ shelf: HomeShelf) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                if let subtitle = shelf.subtitle {
                    Text(subtitle.uppercased())
                        .font(.caption2.weight(.bold))
                        .tracking(0.8)
                        .foregroundStyle(AuralysTheme.accentCyan)
                }
                Text(shelf.title)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.white)
            }
            .padding(.horizontal, 16)

            if shelf.layout == .quickPicksTracks && !shelf.tracks.isEmpty {
                VStack(spacing: 2) {
                    ForEach(shelf.tracks.prefix(5)) { track in
                        TrackRowView(track: track) {
                            player.play(track: track, inQueue: shelf.tracks)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(AuralysTheme.cardSurface)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(AuralysTheme.hairlineBorder, lineWidth: 0.6)
                )
                .padding(.horizontal, 16)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 14) {
                        ForEach(shelf.tracks) { track in
                            Button {
                                Haptics.light()
                                player.play(track: track, inQueue: shelf.tracks)
                            } label: {
                                VStack(alignment: .leading, spacing: 8) {
                                    CachedArtworkView(
                                        url: track.highResArtworkURL,
                                        cornerRadius: 14,
                                        maxPixelSize: 320,
                                        showPlayBadge: true
                                    )
                                    .frame(width: 150, height: 150)
                                    Text(track.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.white)
                                        .lineLimit(1)
                                    Text(track.artist)
                                        .font(.caption)
                                        .foregroundStyle(AuralysTheme.textSecondary)
                                        .lineLimit(1)
                                }
                                .frame(width: 150, alignment: .leading)
                            }
                            .buttonStyle(TactileGlassPressStyle(pressedScale: 0.955, cornerRadius: 14))
                        }

                        ForEach(shelf.collections) { col in
                            Button {
                                Haptics.light()
                                onSelectCollection(col)
                            } label: {
                                CollectionCardView(item: col, width: 150, showPlayBadge: false)
                            }
                            .buttonStyle(TactileGlassPressStyle(pressedScale: 0.955, cornerRadius: 14))
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
        }
    }

    private func loadHomeFeed(force: Bool) async {
        if !force && !shelves.isEmpty { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            shelves = try await YTMusicClient.shared.fetchHome(session: authManager.session)
            player.absorbPersonalizedHomeShelves(shelves)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
