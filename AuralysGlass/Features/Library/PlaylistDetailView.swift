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
            AmbientMeshBackground(
                artworkURL: detail?.item.highResArtworkURL ?? collection.highResArtworkURL,
                intensity: 0.78
            )

            ScrollView(showsIndicators: false) {
                VStack(spacing: 20) {
                    // Hero Artwork Header
                    VStack(spacing: 14) {
                        CachedArtworkView(
                            url: detail?.item.highResArtworkURL ?? collection.highResArtworkURL,
                            cornerRadius: 24,
                            fallbackIcon: collection.kind == .likedSongs ? "heart.fill" : "music.note.list"
                        )
                        .frame(width: 224, height: 224)
                        .shadow(color: .black.opacity(0.45), radius: 26, y: 14)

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
                                    .padding(.top, 2)
                            }
                        }
                        .padding(.horizontal, 24)

                        // Play / Shuffle / Download All Controls
                        HStack(spacing: 12) {
                            Button {
                                guard let first = tracks.first else { return }
                                Haptics.medium()
                                player.play(track: first, inQueue: tracks)
                            } label: {
                                Label("Play", systemImage: "play.fill")
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(.black)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 13)
                                    .background(AuralysTheme.accentCyan, in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .disabled(tracks.isEmpty)

                            Button {
                                Haptics.medium()
                                player.playShuffled(tracks: tracks)
                            } label: {
                                Label("Shuffle", systemImage: "shuffle")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 13)
                                    .liquidGlass(.capsule, interactive: true)
                            }
                            .buttonStyle(.plain)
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
                                    .frame(width: 48, height: 48)
                                    .liquidGlass(.circle, interactive: true)
                            }
                            .buttonStyle(.plain)
                            .disabled(tracks.isEmpty)
                            .accessibilityLabel("Download playlist offline")
                        }
                        .padding(.horizontal, 20)
                    }
                    .padding(.top, 10)

                    // Tracklist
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
                        Text("No playable tracks found in this collection.")
                            .font(.subheadline)
                            .foregroundStyle(AuralysTheme.textSecondary)
                            .padding(.vertical, 32)
                    } else {
                        LazyVStack(spacing: 4) {
                            ForEach(Array(tracks.enumerated()), id: \.element.id) { index, track in
                                TrackRowView(track: track, indexNumber: index + 1) {
                                    player.play(track: track, inQueue: tracks)
                                }
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .liquidGlass(.rounded(24))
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
