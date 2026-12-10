import SwiftUI

struct PlaylistDetailView: View {
    let collection: MusicCollectionItem

    @Environment(AudioPlayerEngine.self) private var player
    @Environment(YTMusicAuthManager.self) private var authManager
    @Environment(OfflineDownloadManager.self) private var downloadManager

    @State private var detail: CollectionDetail?
    @State private var isLoading = true
    @State private var errorMessage: String?

    private var tracks: [Track] {
        detail?.tracks ?? []
    }

    private var allTracksDownloaded: Bool {
        !tracks.isEmpty && tracks.allSatisfy { downloadManager.isDownloaded($0.id) }
    }

    var body: some View {
        ZStack {
            AuralysTheme.obsidianBase.ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 18) {
                    VStack(spacing: 14) {
                        CachedArtworkView(
                            url: detail?.item.highResArtworkURL ?? collection.highResArtworkURL,
                            cornerRadius: 20,
                            fallbackIcon: collection.kind == .likedSongs ? "heart.fill" : "music.note.list",
                            maxPixelSize: 600
                        )
                        .frame(width: 214, height: 214)
                        .shadow(color: .black.opacity(0.45), radius: 22, y: 12)

                        VStack(spacing: 5) {
                            Text(collection.title)
                                .font(.title2.weight(.bold))
                                .foregroundStyle(.white)
                                .multilineTextAlignment(.center)

                            if !collection.subtitle.isEmpty {
                                Text(collection.subtitle)
                                    .font(.subheadline)
                                    .foregroundStyle(AuralysTheme.textSecondary)
                                    .multilineTextAlignment(.center)
                            }

                            if let desc = detail?.description, !desc.isEmpty {
                                Text(desc)
                                    .font(.caption)
                                    .foregroundStyle(AuralysTheme.textTertiary)
                                    .multilineTextAlignment(.center)
                                    .lineLimit(3)
                            }
                        }
                        .padding(.horizontal, 24)

                        HStack(spacing: 12) {
                            Button {
                                guard let first = tracks.first else { return }
                                Haptics.medium()
                                player.play(track: first, inQueue: tracks, fromPlaylist: true)
                            } label: {
                                Label("Putar", systemImage: "play.fill")
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(.black)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                                    .background(Color.white, in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .disabled(tracks.isEmpty)

                            Button {
                                Haptics.medium()
                                player.playShuffled(tracks: tracks, fromPlaylist: true, smart: true)
                            } label: {
                                Label("Acak Pintar", systemImage: "sparkles")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(AuralysTheme.accentMint)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                                    .background(AuralysTheme.accentMint.opacity(0.14), in: Capsule())
                                    .overlay(
                                        Capsule().strokeBorder(AuralysTheme.accentMint.opacity(0.32), lineWidth: 0.8)
                                    )
                            }
                            .buttonStyle(TactileGlassPressStyle(pressedScale: 0.95, isCapsule: true))
                            .disabled(tracks.isEmpty)

                            Button {
                                Haptics.light()
                                if downloadManager.isBatchDownloading {
                                    downloadManager.cancelBatchDownload()
                                } else {
                                    downloadManager.downloadPlaylist(
                                        title: collection.title,
                                        tracks: tracks,
                                        session: authManager.session,
                                        quality: player.preferredQuality
                                    )
                                }
                            } label: {
                                Image(systemName: allTracksDownloaded ? "checkmark.circle.fill" : (downloadManager.isBatchDownloading ? "stop.circle.fill" : "arrow.down.circle"))
                                    .font(.system(size: 20, weight: .semibold))
                                    .foregroundStyle(allTracksDownloaded ? AuralysTheme.accentMint : (downloadManager.isBatchDownloading ? AuralysTheme.accentRose : .white))
                                    .frame(width: 46, height: 46)
                                    .background(AuralysTheme.cardSurface, in: Circle())
                            }
                            .buttonStyle(.plain)
                            .disabled(tracks.isEmpty)
                            .accessibilityLabel(downloadManager.isBatchDownloading ? "Batalkan unduh semua" : "Unduh semua lagu offline")
                        }
                        .padding(.horizontal, 20)

                        if downloadManager.isBatchDownloading {
                            BatchDownloadProgressBanner()
                                .padding(.horizontal, 20)
                        }
                    }
                    .padding(.top, 10)

                    if isLoading {
                        ProgressView()
                            .tint(AuralysTheme.accentCyan)
                            .padding(.vertical, 40)
                    } else if let errorMessage {
                        Text(errorMessage)
                            .font(.subheadline)
                            .foregroundStyle(AuralysTheme.accentRose)
                            .padding(.horizontal, 24)
                    } else if tracks.isEmpty {
                        Text("Tidak ada lagu yang dapat diputar di koleksi ini.")
                            .font(.subheadline)
                            .foregroundStyle(AuralysTheme.textSecondary)
                            .padding(.vertical, 32)
                    } else {
                        LazyVStack(spacing: 2) {
                            ForEach(Array(tracks.enumerated()), id: \.offset) { index, track in
                                TrackRowView(track: track, indexNumber: index + 1) {
                                    player.play(track: track, inQueue: tracks, fromPlaylist: true)
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                }
                .padding(
                    .bottom,
                    player.currentTrack == nil
                        ? AuralysTheme.bottomContentInsetTabOnly
                        : AuralysTheme.bottomContentInsetWithMiniPlayer
                )
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .task(id: collection.browseId) {
            await loadDetail()
        }
    }

    private func loadDetail() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            let loaded = try await YTMusicClient.shared.fetchCollectionDetail(
                item: collection,
                session: authManager.session
            )
            detail = loaded
            if collection.kind == .likedSongs {
                player.registerLikedTrackIDs(loaded.tracks.map(\.id))
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// Shared progress banner with Cancel action for uncapped playlist offline batch downloads.
struct BatchDownloadProgressBanner: View {
    @Environment(OfflineDownloadManager.self) private var downloadManager

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(AuralysTheme.accentCyan)
                Text("Mengunduh \(downloadManager.batchDownloadCompleted) / \(downloadManager.batchDownloadTotal) lagu")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                Spacer()
                Button("Batal") {
                    Haptics.light()
                    downloadManager.cancelBatchDownload()
                }
                .font(.caption.weight(.bold))
                .foregroundStyle(AuralysTheme.accentRose)
            }

            ProgressView(value: downloadManager.batchProgress)
                .tint(AuralysTheme.accentCyan)
        }
        .padding(12)
        .background(AuralysTheme.cardSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(AuralysTheme.hairlineBorder, lineWidth: 0.7)
        )
    }
}

/// Quick Search Sheet for adding songs directly into a custom playlist.
struct AddTracksToPlaylistSheet: View {
    let playlist: LocalPlaylist

    @Environment(ListeningStatsManager.self) private var statsManager
    @Environment(YTMusicAuthManager.self) private var authManager
    @Environment(AudioPlayerEngine.self) private var player
    @Environment(\.dismiss) private var dismiss

    @State private var query = ""
    @State private var results: [Track] = []
    @State private var isSearching = false
    @State private var searchTask: Task<Void, Never>?
    @State private var addedIDs: Set<String> = []

    private var livePlaylist: LocalPlaylist {
        statsManager.localPlaylists.first(where: { $0.id == playlist.id }) ?? playlist
    }

    private var suggestedTracks: [Track] {
        var pool: [Track] = []
        var seen = Set<String>()
        for t in player.recentlyPlayed where seen.insert(t.id).inserted { pool.append(t) }
        for stat in statsManager.topTracks where seen.insert(stat.track.id).inserted { pool.append(stat.track) }
        return Array(pool.prefix(20))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(AuralysTheme.textSecondary)
                    TextField("Cari lagu untuk ditambahkan...", text: $query)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.search)
                        .foregroundStyle(.white)
                        .tint(AuralysTheme.accentCyan)
                        .onSubmit { runSearch(immediate: true) }
                    if !query.isEmpty {
                        Button {
                            query = ""
                            results = []
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(AuralysTheme.textTertiary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .background(AuralysTheme.cardSurface, in: Capsule())
                .padding(.horizontal, 16)
                .padding(.top, 8)

                ScrollView(showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        if isSearching {
                            ProgressView()
                                .tint(AuralysTheme.accentCyan)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 36)
                        } else {
                            let displayed = query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                ? suggestedTracks
                                : results

                            if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !displayed.isEmpty {
                                Text("BARU DIPUTAR & TERPOPULER")
                                    .font(.caption2.weight(.bold))
                                    .tracking(0.8)
                                    .foregroundStyle(AuralysTheme.textSecondary)
                                    .padding(.horizontal, 4)
                            }

                            if displayed.isEmpty {
                                Text(query.isEmpty ? "Ketik judul lagu atau artis di atas." : "Tidak ada hasil ditemukan.")
                                    .font(.subheadline)
                                    .foregroundStyle(AuralysTheme.textSecondary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 40)
                            } else {
                                ForEach(displayed) { track in
                                    let isInPlaylist = addedIDs.contains(track.id)
                                        || livePlaylist.tracks.contains(where: { $0.id == track.id })

                                    HStack(spacing: 12) {
                                        CachedArtworkView(url: track.thumbnailURL, cornerRadius: 8, maxPixelSize: 140)
                                            .frame(width: 46, height: 46)

                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(track.title)
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundStyle(.white)
                                                .lineLimit(1)
                                            Text(track.artist)
                                                .font(.caption)
                                                .foregroundStyle(AuralysTheme.textSecondary)
                                                .lineLimit(1)
                                        }
                                        Spacer()
                                        Button {
                                            guard !isInPlaylist else { return }
                                            Haptics.medium()
                                            addedIDs.insert(track.id)
                                            Task {
                                                await statsManager.addTrack(track, to: livePlaylist, session: authManager.session)
                                            }
                                        } label: {
                                            Image(systemName: isInPlaylist ? "checkmark.circle.fill" : "plus.circle.fill")
                                                .font(.title3)
                                                .foregroundStyle(isInPlaylist ? AuralysTheme.accentMint : .white)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                    .padding(10)
                                    .background(AuralysTheme.cardSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 24)
                }
            }
            .background(AuralysTheme.obsidianBase.ignoresSafeArea())
            .navigationTitle("Tambah ke \(livePlaylist.title)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Selesai") { dismiss() }
                }
            }
            .onChange(of: query) { _, _ in
                runSearch(immediate: false)
            }
        }
        .preferredColorScheme(.dark)
    }

    private func runSearch(immediate: Bool) {
        searchTask?.cancel()
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            results = []
            isSearching = false
            return
        }
        searchTask = Task {
            if !immediate {
                try? await Task.sleep(nanoseconds: 320_000_000)
                if Task.isCancelled { return }
            }
            isSearching = true
            defer { isSearching = false }
            if let fetched = try? await YTMusicClient.shared.search(
                query: trimmed,
                filter: .songs,
                session: authManager.session
            ), !Task.isCancelled {
                results = fetched.tracks
            }
        }
    }
}
