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
                                Task {
                                    for track in tracks.prefix(25) {
                                        await downloadManager.download(
                                            track: track,
                                            session: authManager.session,
                                            quality: player.preferredQuality
                                        )
                                    }
                                }
                            } label: {
                                Image(systemName: "arrow.down.circle")
                                    .font(.system(size: 20, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .frame(width: 46, height: 46)
                                    .background(AuralysTheme.cardSurface, in: Circle())
                            }
                            .buttonStyle(.plain)
                            .disabled(tracks.isEmpty)
                            .accessibilityLabel("Unduh playlist offline")
                        }
                        .padding(.horizontal, 20)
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
