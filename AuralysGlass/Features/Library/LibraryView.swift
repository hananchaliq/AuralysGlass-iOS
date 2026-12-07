import SwiftUI

enum LibrarySegment: String, CaseIterable, Identifiable {
    case playlists = "Playlists"
    case liked = "Liked"
    case albums = "Albums"
    case offline = "Offline"

    var id: String { rawValue }
}

struct LibraryView: View {
    let onSelectCollection: (MusicCollectionItem) -> Void
    let onOpenSettings: () -> Void

    @Environment(AudioPlayerEngine.self) private var player
    @Environment(YTMusicAuthManager.self) private var authManager
    @Environment(OfflineDownloadManager.self) private var downloadManager

    @State private var selectedSegment: LibrarySegment = .playlists
    @State private var playlists: [MusicCollectionItem] = []
    @State private var albums: [MusicCollectionItem] = []
    @State private var likedSongs: [Track] = []
    @State private var isLoading = false
    @State private var syncError: String?

    var body: some View {
        ScrollView(showsIndicators: false) {
            LazyVStack(alignment: .leading, spacing: 20) {
                headerRow

                // Liquid Glass Filter Chips
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(LibrarySegment.allCases) { seg in
                            let selected = selectedSegment == seg
                            Button {
                                Haptics.selection()
                                withAnimation(AuralysTheme.glassSpring) {
                                    selectedSegment = seg
                                }
                            } label: {
                                Text(seg.rawValue)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(selected ? .black : .white)
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 9)
                                    .background {
                                        if selected {
                                            Capsule().fill(AuralysTheme.accentCyan)
                                        }
                                    }
                                    .liquidGlass(.capsule, interactive: true)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 20)
                }

                if selectedSegment == .offline {
                    offlineSection
                } else if !authManager.isSignedIn {
                    signedOutLibraryCard
                } else {
                    syncedAccountContent
                }
            }
            .padding(.top, 12)
            .padding(
                .bottom,
                player.currentTrack == nil
                    ? AuralysTheme.bottomContentInsetTabOnly
                    : AuralysTheme.bottomContentInsetWithMiniPlayer
            )
        }
        .refreshable {
            await syncLibraryFromYTMusic()
        }
        .task(id: authManager.session?.updatedAt) {
            if authManager.isSignedIn {
                await syncLibraryFromYTMusic()
            }
        }
    }

    private var headerRow: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text("Library")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                Text(authManager.isSignedIn ? "Synced with \(authManager.displayName)" : "Offline cache & YouTube Music sync")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(AuralysTheme.textSecondary)
            }
            Spacer()
            Button {
                Haptics.light()
                onOpenSettings()
            } label: {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .liquidGlass(.circle, interactive: true)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Settings")
        }
        .padding(.horizontal, 20)
    }

    private var signedOutLibraryCard: some View {
        VStack(spacing: 16) {
            Image(systemName: "music.note.house.fill")
                .font(.system(size: 42))
                .foregroundStyle(AuralysTheme.accentCyan)

            Text("Sign in to Sync Your Music")
                .font(.title3.weight(.bold))
                .foregroundStyle(.white)

            Text("Masuk dengan akun Google / YouTube Music kamu untuk menyinkronkan semua Playlist, Liked Songs, dan Album secara otomatis tanpa iklan.")
                .font(.subheadline)
                .foregroundStyle(AuralysTheme.textSecondary)
                .multilineTextAlignment(.center)

            Button {
                Haptics.medium()
                authManager.showLoginSheet = true
            } label: {
                Label("Sign in with Google", systemImage: "person.crop.circle.badge.checkmark")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 22)
                    .padding(.vertical, 13)
                    .background(AuralysTheme.accentCyan, in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(24)
        .frame(maxWidth: .infinity)
        .liquidGlass(.rounded(26))
        .padding(.horizontal, 20)
    }

    @ViewBuilder
    private var syncedAccountContent: some View {
        if isLoading && playlists.isEmpty && likedSongs.isEmpty && albums.isEmpty {
            VStack(spacing: 12) {
                ProgressView()
                    .tint(AuralysTheme.accentCyan)
                Text("Syncing your YouTube Music library...")
                    .font(.subheadline)
                    .foregroundStyle(AuralysTheme.textSecondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 48)
        } else {
            if let syncError {
                Text(syncError)
                    .font(.caption)
                    .foregroundStyle(AuralysTheme.accentRose)
                    .padding(.horizontal, 20)
            }

            switch selectedSegment {
            case .playlists:
                VStack(spacing: 12) {
                    // Always surface Liked Music shortcut at top
                    Button {
                        Haptics.light()
                        onSelectCollection(
                            MusicCollectionItem(
                                id: "VLLM",
                                title: "Liked Music",
                                subtitle: "\(likedSongs.count) synced songs",
                                thumbnailURL: likedSongs.first?.thumbnailURL,
                                kind: .likedSongs,
                                browseId: "VLLM"
                            )
                        )
                    } label: {
                        HStack(spacing: 14) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(
                                        LinearGradient(
                                            colors: [AuralysTheme.accentIndigo, AuralysTheme.accentRose],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                    )
                                Image(systemName: "heart.fill")
                                    .font(.title2)
                                    .foregroundStyle(.white)
                            }
                            .frame(width: 58, height: 58)

                            VStack(alignment: .leading, spacing: 3) {
                                Text("Liked Music")
                                    .font(.headline)
                                    .foregroundStyle(.white)
                                Text("Auto-synced with your YouTube Music account")
                                    .font(.caption)
                                    .foregroundStyle(AuralysTheme.textSecondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(AuralysTheme.textTertiary)
                        }
                        .padding(12)
                        .liquidGlass(.rounded(20), interactive: true)
                    }
                    .buttonStyle(.plain)

                    ForEach(playlists) { playlist in
                        collectionRow(playlist)
                    }

                    if playlists.isEmpty {
                        Text("No custom playlists found on this account yet.")
                            .font(.subheadline)
                            .foregroundStyle(AuralysTheme.textSecondary)
                            .padding(.top, 16)
                    }
                }
                .padding(.horizontal, 20)

            case .liked:
                if likedSongs.isEmpty {
                    Text("No liked tracks synced yet. Pull down to refresh.")
                        .font(.subheadline)
                        .foregroundStyle(AuralysTheme.textSecondary)
                        .padding(.horizontal, 20)
                        .padding(.top, 20)
                } else {
                    VStack(spacing: 10) {
                        HStack(spacing: 12) {
                            Button {
                                Haptics.medium()
                                player.play(track: likedSongs[0], inQueue: likedSongs)
                            } label: {
                                Label("Play All", systemImage: "play.fill")
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(.black)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                                    .background(AuralysTheme.accentCyan, in: Capsule())
                            }
                            .buttonStyle(.plain)

                            Button {
                                Haptics.medium()
                                player.playShuffled(tracks: likedSongs)
                            } label: {
                                Label("Shuffle", systemImage: "shuffle")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                                    .liquidGlass(.capsule, interactive: true)
                            }
                            .buttonStyle(.plain)
                        }

                        VStack(spacing: 4) {
                            ForEach(likedSongs) { track in
                                TrackRowView(track: track) {
                                    player.play(track: track, inQueue: likedSongs)
                                }
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .liquidGlass(.rounded(22))
                    }
                    .padding(.horizontal, 20)
                }

            case .albums:
                if albums.isEmpty {
                    Text("No saved albums found on your account.")
                        .font(.subheadline)
                        .foregroundStyle(AuralysTheme.textSecondary)
                        .padding(.horizontal, 20)
                        .padding(.top, 20)
                } else {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)], spacing: 18) {
                        ForEach(albums) { album in
                            Button {
                                Haptics.light()
                                onSelectCollection(album)
                            } label: {
                                CollectionCardView(item: album, width: 162)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 20)
                }

            case .offline:
                offlineSection
            }
        }
    }

    private var offlineSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("\(downloadManager.downloadedRecords.count) Offline Tracks", systemImage: "arrow.down.circle.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AuralysTheme.accentMint)
                Spacer()
                Text(downloadManager.totalStorageFormatted)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(AuralysTheme.textSecondary)
            }
            .padding(.horizontal, 20)

            if downloadManager.downloadedRecords.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "icloud.and.arrow.down")
                        .font(.system(size: 36))
                        .foregroundStyle(AuralysTheme.textTertiary)
                    Text("No Offline Downloads Yet")
                        .font(.headline)
                        .foregroundStyle(.white)
                    Text("Tap tombol download di player atau menu lagu untuk memutar musik 100% tanpa internet.")
                        .font(.caption)
                        .foregroundStyle(AuralysTheme.textSecondary)
                        .multilineTextAlignment(.center)
                }
                .padding(28)
                .frame(maxWidth: .infinity)
                .liquidGlass(.rounded(24))
                .padding(.horizontal, 20)
            } else {
                let offlineTracks = downloadManager.downloadedRecords.map(\.track)
                VStack(spacing: 4) {
                    ForEach(offlineTracks) { track in
                        TrackRowView(track: track) {
                            player.play(track: track, inQueue: offlineTracks)
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .liquidGlass(.rounded(22))
                .padding(.horizontal, 20)
            }
        }
    }

    private func collectionRow(_ item: MusicCollectionItem) -> some View {
        Button {
            Haptics.light()
            onSelectCollection(item)
        } label: {
            HStack(spacing: 14) {
                CachedArtworkView(url: item.thumbnailURL, cornerRadius: 12, fallbackIcon: "music.note.list")
                    .frame(width: 56, height: 56)

                VStack(alignment: .leading, spacing: 3) {
                    Text(item.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    if !item.subtitle.isEmpty {
                        Text(item.subtitle)
                            .font(.caption)
                            .foregroundStyle(AuralysTheme.textSecondary)
                            .lineLimit(1)
                    }
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AuralysTheme.textTertiary)
            }
            .padding(10)
            .liquidGlass(.rounded(18), interactive: true)
        }
        .buttonStyle(.plain)
    }

    private func syncLibraryFromYTMusic() async {
        guard let session = authManager.session, session.isValid else { return }
        isLoading = true
        syncError = nil
        defer { isLoading = false }

        async let fetchedPlaylists = try? YTMusicClient.shared.fetchLibraryPlaylists(session: session)
        async let fetchedAlbums = try? YTMusicClient.shared.fetchLibraryAlbums(session: session)
        async let fetchedLiked = try? YTMusicClient.shared.fetchLikedSongs(session: session)

        let p = await fetchedPlaylists ?? []
        let a = await fetchedAlbums ?? []
        let l = await fetchedLiked ?? []

        playlists = p
        albums = a
        likedSongs = l
        player.registerLikedTrackIDs(l.map(\.id))

        if p.isEmpty && a.isEmpty && l.isEmpty {
            syncError = "Library kosong atau sesi perlu disegarkan. Coba Sign Out lalu Sign In ulang di Settings."
        }
    }
}
