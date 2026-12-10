import SwiftUI

enum LibrarySegment: String, CaseIterable, Identifiable {
    case semua = "Semua"
    case playlist = "Playlist"
    case lagu = "Lagu"
    case album = "Album"
    case diunduh = "Diunduh"

    var id: String { rawValue }
}

struct LibraryView: View {
    let onSelectCollection: (MusicCollectionItem) -> Void
    let onSelectLocalPlaylist: (LocalPlaylist) -> Void

    @Environment(AudioPlayerEngine.self) private var player
    @Environment(YTMusicAuthManager.self) private var authManager
    @Environment(OfflineDownloadManager.self) private var downloadManager
    @Environment(ListeningStatsManager.self) private var statsManager

    @State private var selectedSegment: LibrarySegment = .playlist
    @State private var isGridView = true
    @State private var sortAscending = false
    @State private var playlists: [MusicCollectionItem] = []
    @State private var albums: [MusicCollectionItem] = []
    @State private var likedSongs: [Track] = []
    @State private var isLoading = false
    @State private var showCreatePlaylistSheet = false
    @State private var showSpotifyImportSheet = false
    @State private var newPlaylistName = ""
    @State private var syncNewPlaylistToYT = true
    @State private var isCreatingPlaylist = false

    private var smartMonthlyPlaylist: LocalPlaylist {
        LocalPlaylist(
            id: "smart_monthly",
            title: "Terpopuler Bulanan",
            tracks: statsManager.monthlyTopTracks.isEmpty ? statsManager.topTracks.map(\.track) : statsManager.monthlyTopTracks,
            isSyncedWithYTMusic: false,
            remotePlaylistId: nil,
            createdAt: Date()
        )
    }

    private var smartWeeklyPlaylist: LocalPlaylist {
        LocalPlaylist(
            id: "smart_weekly",
            title: "Terpopuler Mingguan",
            tracks: statsManager.weeklyTopTracks.isEmpty ? statsManager.topTracks.map(\.track) : statsManager.weeklyTopTracks,
            isSyncedWithYTMusic: false,
            remotePlaylistId: nil,
            createdAt: Date()
        )
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            ScrollView(showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 18) {
                    // Header + Horizontal Filter Underline Tabs (Matches Frames 00:14-00:15)
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 8) {
                            Text("Pustaka")
                                .font(.system(size: 30, weight: .bold, design: .rounded))
                                .foregroundStyle(.white)
                            Spacer()
                            Button {
                                Haptics.medium()
                                newPlaylistName = ""
                                syncNewPlaylistToYT = authManager.isSignedIn
                                showCreatePlaylistSheet = true
                            } label: {
                                Label("Buat Playlist", systemImage: "plus")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(.black)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(Color.white, in: Capsule())
                            }
                            .buttonStyle(.plain)

                            Button {
                                Haptics.medium()
                                showSpotifyImportSheet = true
                            } label: {
                                Label("Spotify", systemImage: "arrow.down.doc.fill")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(Color(red: 0.12, green: 0.86, blue: 0.40))
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 8)
                                    .background(Color(red: 0.11, green: 0.73, blue: 0.33).opacity(0.16), in: Capsule())
                                    .overlay(
                                        Capsule().strokeBorder(Color(red: 0.12, green: 0.86, blue: 0.40).opacity(0.32), lineWidth: 0.8)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 16)

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 20) {
                                ForEach(LibrarySegment.allCases) { seg in
                                    let isSelected = selectedSegment == seg
                                    Button {
                                        Haptics.selection()
                                        withAnimation(AuralysTheme.navLensSpring) {
                                            selectedSegment = seg
                                        }
                                    } label: {
                                        VStack(spacing: 7) {
                                            Text(seg.rawValue)
                                                .font(.subheadline.weight(isSelected ? .bold : .medium))
                                                .foregroundStyle(isSelected ? .white : AuralysTheme.textSecondary)

                                            Capsule()
                                                .fill(isSelected ? Color.white : Color.clear)
                                                .frame(height: 2.5)
                                        }
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, 16)
                        }
                    }
                    .padding(.top, 10)

                    // Sort & Count Toolbar (Matches Frame 00:14)
                    HStack(spacing: 10) {
                        Button {
                            Haptics.selection()
                            sortAscending.toggle()
                        } label: {
                            HStack(spacing: 6) {
                                Text(sortAscending ? "Urut A-Z" : "Tanggal ditambahkan")
                                    .font(.caption.weight(.semibold))
                                Image(systemName: sortAscending ? "chevron.up" : "chevron.down")
                                    .font(.caption2.weight(.bold))
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(AuralysTheme.cardSurface, in: Capsule())
                        }
                        .buttonStyle(.plain)

                        Spacer()

                        Text("\(playlists.count + statsManager.localPlaylists.count + 2) playlist")
                            .font(.caption)
                            .foregroundStyle(AuralysTheme.textSecondary)

                        Button {
                            Haptics.selection()
                            withAnimation(AuralysTheme.glassSpring) {
                                isGridView.toggle()
                            }
                        } label: {
                            Image(systemName: isGridView ? "square.grid.2x2" : "list.bullet")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                                .frame(width: 34, height: 34)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Ubah tampilan grid atau daftar")
                    }
                    .padding(.horizontal, 16)

                    // Main Library Segment Content
                    switch selectedSegment {
                    case .semua, .playlist:
                        playlistsAndCollectionsBody
                    case .lagu:
                        likedSongsSection
                    case .album:
                        albumsSection
                    case .diunduh:
                        offlineDownloadsSection
                    }
                }
                .padding(
                    .bottom,
                    player.currentTrack == nil
                        ? AuralysTheme.bottomContentInsetTabOnly + 64
                        : AuralysTheme.bottomContentInsetWithMiniPlayer + 64
                )
            }
            .background(AuralysTheme.obsidianBase)
            .refreshable {
                await syncLibraryFromYTMusic()
            }
            .task(id: authManager.session?.updatedAt) {
                if authManager.isSignedIn {
                    await syncLibraryFromYTMusic()
                }
            }

            // Floating Circular '+' Create Playlist Button (Matches Frame 00:15 & 00:26!)
            Button {
                Haptics.medium()
                newPlaylistName = ""
                syncNewPlaylistToYT = authManager.isSignedIn
                showCreatePlaylistSheet = true
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 54, height: 54)
                    .liquidGlass(.circle, interactive: true)
            }
            .buttonStyle(TactileBounceButtonStyle(pressedScale: 0.90))
            .accessibilityLabel("Buat playlist baru")
            .padding(.trailing, 18)
            .padding(.bottom, player.currentTrack == nil ? 92 : 162)
        }
        .sheet(isPresented: $showCreatePlaylistSheet) {
            createPlaylistSheet
                .presentationDetents([.height(290)])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showSpotifyImportSheet) {
            SpotifyImportSheet()
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
    }

    // MARK: - Playlists + "Koleksi" Section (Pixel-Matched to Frame 00:14)

    @ViewBuilder
    private var playlistsAndCollectionsBody: some View {
        let smartCards = [smartMonthlyPlaylist, smartWeeklyPlaylist]
        let columns = [
            GridItem(.flexible(minimum: 0), spacing: 12),
            GridItem(.flexible(minimum: 0), spacing: 12)
        ]

        if isGridView {
            LazyVGrid(columns: columns, spacing: 14) {
                ForEach(smartCards) { smart in
                    Button {
                        Haptics.light()
                        onSelectLocalPlaylist(smart)
                    } label: {
                        smartPlaylistCard(smart)
                    }
                    .buttonStyle(TactileGlassPressStyle(pressedScale: 0.955, cornerRadius: 14))
                }

                ForEach(statsManager.localPlaylists) { pl in
                    Button {
                        Haptics.light()
                        onSelectLocalPlaylist(pl)
                    } label: {
                        smartPlaylistCard(pl)
                    }
                    .buttonStyle(TactileGlassPressStyle(pressedScale: 0.955, cornerRadius: 14))
                }

                ForEach(sortedRemotePlaylists) { pl in
                    Button {
                        Haptics.light()
                        onSelectCollection(pl)
                    } label: {
                        CollectionCardView(item: pl, width: nil)
                    }
                    .buttonStyle(TactileGlassPressStyle(pressedScale: 0.955, cornerRadius: 14))
                }
            }
            .padding(.horizontal, 16)
        } else {
            VStack(spacing: 8) {
                ForEach(smartCards + statsManager.localPlaylists) { pl in
                    Button {
                        Haptics.light()
                        onSelectLocalPlaylist(pl)
                    } label: {
                        HStack(spacing: 12) {
                            PlaylistCollageArtworkView(
                                tracks: pl.tracks,
                                cornerRadius: 10,
                                maxPixelSize: 160
                            )
                            .frame(width: 52, height: 52)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(pl.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.white)
                                Text("\(pl.tracks.count) lagu")
                                    .font(.caption)
                                    .foregroundStyle(AuralysTheme.textSecondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(AuralysTheme.textTertiary)
                        }
                        .padding(8)
                        .background(AuralysTheme.cardSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }

                ForEach(sortedRemotePlaylists) { pl in
                    Button {
                        Haptics.light()
                        onSelectCollection(pl)
                    } label: {
                        HStack(spacing: 12) {
                            CachedArtworkView(url: pl.thumbnailURL, cornerRadius: 10, fallbackIcon: "music.note.list", maxPixelSize: 160)
                                .frame(width: 52, height: 52)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(pl.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                Text(pl.subtitle)
                                    .font(.caption)
                                    .foregroundStyle(AuralysTheme.textSecondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(AuralysTheme.textTertiary)
                        }
                        .padding(8)
                        .background(AuralysTheme.cardSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
        }

        // "Koleksi" Section (Exact 4 Rows from Frame 00:14)
        VStack(alignment: .leading, spacing: 10) {
            Text("Koleksi")
                .font(.headline.weight(.bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 16)

            VStack(spacing: 2) {
                collectionShortcutRow(
                    icon: "heart.fill",
                    title: "Disukai",
                    detail: authManager.isSignedIn ? "\(likedSongs.count) lagu" : "Masuk untuk sinkronisasi"
                ) {
                    if authManager.isSignedIn {
                        onSelectCollection(
                            MusicCollectionItem(
                                id: "VLLM",
                                title: "Disukai",
                                subtitle: "\(likedSongs.count) lagu tersinkron",
                                thumbnailURL: likedSongs.first?.thumbnailURL,
                                kind: .likedSongs,
                                browseId: "VLLM"
                            )
                        )
                    } else {
                        authManager.showLoginSheet = true
                    }
                }

                collectionShortcutRow(
                    icon: "arrow.down.circle.fill",
                    title: "Diunduh",
                    detail: "\(downloadManager.downloadedRecords.count) lagu • \(downloadManager.totalStorageFormatted)"
                ) {
                    withAnimation(AuralysTheme.navLensSpring) {
                        selectedSegment = .diunduh
                    }
                }

                collectionShortcutRow(
                    icon: "icloud.and.arrow.down",
                    title: "Tersimpan di cache",
                    detail: "\(player.recentlyPlayed.count) lagu terakhir"
                ) {
                    onSelectLocalPlaylist(
                        LocalPlaylist(
                            id: "cached_recent",
                            title: "Tersimpan di cache",
                            tracks: player.recentlyPlayed,
                            isSyncedWithYTMusic: false,
                            remotePlaylistId: nil,
                            createdAt: Date()
                        )
                    )
                }

                collectionShortcutRow(
                    icon: "iphone",
                    title: "Di perangkat",
                    detail: "\(downloadManager.downloadedRecords.count) file lokal"
                ) {
                    withAnimation(AuralysTheme.navLensSpring) {
                        selectedSegment = .diunduh
                    }
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private func smartPlaylistCard(_ playlist: LocalPlaylist) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            PlaylistCollageArtworkView(
                tracks: playlist.tracks,
                cornerRadius: 14,
                maxPixelSize: 320
            )
            .aspectRatio(1, contentMode: .fit)

            VStack(alignment: .leading, spacing: 2) {
                Text(playlist.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text("\(playlist.tracks.count) lagu")
                    .font(.caption)
                    .foregroundStyle(AuralysTheme.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func collectionShortcutRow(
        icon: String,
        title: String,
        detail: String,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            Haptics.light()
            action()
        } label: {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.90))
                    .frame(width: 30)

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(AuralysTheme.textTertiary)
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AuralysTheme.textTertiary)
            }
            .padding(.vertical, 12)
            .padding(.horizontal, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Other Segments

    @ViewBuilder
    private var likedSongsSection: some View {
        if !authManager.isSignedIn {
            signInInlineCard
        } else if isLoading && likedSongs.isEmpty {
            ProgressView().tint(AuralysTheme.accentCyan).frame(maxWidth: .infinity).padding(.vertical, 40)
        } else if likedSongs.isEmpty {
            Text("Belum ada lagu disukai. Tarik ke bawah untuk menyegarkan.")
                .font(.subheadline)
                .foregroundStyle(AuralysTheme.textSecondary)
                .padding(.horizontal, 16)
        } else {
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    Button {
                        Haptics.medium()
                        player.play(track: likedSongs[0], inQueue: likedSongs)
                    } label: {
                        Label("Putar Semua", systemImage: "play.fill")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.black)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background(Color.white, in: Capsule())
                    }
                    .buttonStyle(.plain)

                    Button {
                        Haptics.medium()
                        player.playShuffled(tracks: likedSongs)
                    } label: {
                        Label("Acak", systemImage: "shuffle")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background(AuralysTheme.cardSurface, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 16)

                VStack(spacing: 2) {
                    ForEach(likedSongs) { track in
                        TrackRowView(track: track) {
                            player.play(track: track, inQueue: likedSongs)
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    @ViewBuilder
    private var albumsSection: some View {
        if !authManager.isSignedIn {
            signInInlineCard
        } else if albums.isEmpty {
            Text("Belum ada album tersimpan di akun YouTube Music kamu.")
                .font(.subheadline)
                .foregroundStyle(AuralysTheme.textSecondary)
                .padding(.horizontal, 16)
        } else {
            let columns = [
                GridItem(.flexible(minimum: 0), spacing: 12),
                GridItem(.flexible(minimum: 0), spacing: 12)
            ]
            LazyVGrid(columns: columns, spacing: 14) {
                ForEach(albums) { album in
                    Button {
                        Haptics.light()
                        onSelectCollection(album)
                    } label: {
                        CollectionCardView(item: album, width: nil)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
        }
    }

    @ViewBuilder
    private var offlineDownloadsSection: some View {
        if downloadManager.downloadedRecords.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: "arrow.down.circle")
                    .font(.system(size: 36))
                    .foregroundStyle(AuralysTheme.textTertiary)
                Text("Belum ada lagu offline")
                    .font(.headline)
                    .foregroundStyle(.white)
                Text("Unduh lagu dari menu titik tiga atau Full Player untuk diputar tanpa internet.")
                    .font(.caption)
                    .foregroundStyle(AuralysTheme.textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 28)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 44)
        } else {
            let tracks = downloadManager.downloadedRecords.map(\.track)
            VStack(spacing: 2) {
                ForEach(tracks) { track in
                    TrackRowView(track: track) {
                        player.play(track: track, inQueue: tracks)
                    }
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private var signInInlineCard: some View {
        VStack(spacing: 12) {
            Text("Masuk ke YouTube Music")
                .font(.headline)
                .foregroundStyle(.white)
            Text("Sinkronkan seluruh Playlist, Liked Songs, dan Album langsung dari akun Google kamu.")
                .font(.caption)
                .foregroundStyle(AuralysTheme.textSecondary)
                .multilineTextAlignment(.center)
            Button {
                authManager.showLoginSheet = true
            } label: {
                Text("Masuk dengan Google")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
                    .background(Color.white, in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(22)
        .frame(maxWidth: .infinity)
        .background(AuralysTheme.cardSurface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .padding(.horizontal, 16)
    }

    // MARK: - "Buat playlist" Modal Sheet (Exact Match to Frame 00:27!)

    private var createPlaylistSheet: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Spacer()
                VStack(spacing: 8) {
                    Image(systemName: "plus")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(AuralysTheme.textSecondary)
                    Text("Buat playlist")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(.white)
                }
                Spacer()
            }
            .padding(.top, 12)

            TextField("Nama playlist...", text: $newPlaylistName)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(AuralysTheme.cardSurfaceElevated, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .foregroundStyle(.white)
                .tint(AuralysTheme.accentCyan)

            Toggle(isOn: $syncNewPlaylistToYT) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Sinkronkan playlist")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                    Text("CATATAN: Ini memungkinkan sinkronisasi dengan YouTube Music saat kamu sudah masuk.")
                        .font(.caption2)
                        .foregroundStyle(AuralysTheme.textTertiary)
                }
            }
            .tint(AuralysTheme.accentCyan)

            HStack {
                Spacer()
                Button("Batal") {
                    showCreatePlaylistSheet = false
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(AuralysTheme.textSecondary)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)

                Button {
                    guard !isCreatingPlaylist else { return }
                    isCreatingPlaylist = true
                    Task {
                        _ = await statsManager.createPlaylist(
                            title: newPlaylistName,
                            syncWithYTMusic: syncNewPlaylistToYT,
                            session: authManager.session
                        )
                        isCreatingPlaylist = false
                        showCreatePlaylistSheet = false
                        if syncNewPlaylistToYT && authManager.isSignedIn {
                            await syncLibraryFromYTMusic()
                        }
                    }
                } label: {
                    Text(isCreatingPlaylist ? "Menyimpan..." : "Oke")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 22)
                        .padding(.vertical, 10)
                        .background(Color.white, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 22)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(AuralysTheme.cardSurface.ignoresSafeArea())
        .preferredColorScheme(.dark)
    }

    private var sortedRemotePlaylists: [MusicCollectionItem] {
        sortAscending ? playlists.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending } : playlists
    }

    private func syncLibraryFromYTMusic() async {
        guard let session = authManager.session, session.isValid else { return }
        isLoading = true
        defer { isLoading = false }

        await player.syncYTMusicAccountData()
        playlists = player.syncedPlaylists
        albums = player.syncedAlbums
        likedSongs = player.syncedLikedSongs
        if playlists.isEmpty {
            playlists = (try? await YTMusicClient.shared.fetchLibraryPlaylists(session: session)) ?? []
        }
        if albums.isEmpty {
            albums = (try? await YTMusicClient.shared.fetchLibraryAlbums(session: session)) ?? []
        }
        if likedSongs.isEmpty {
            likedSongs = (try? await YTMusicClient.shared.fetchLikedSongs(session: session)) ?? []
            player.registerLikedTrackIDs(likedSongs.map(\.id))
        }
    }
}
