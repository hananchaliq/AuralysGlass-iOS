import SwiftUI

struct ExploreView: View {
    let onSelectCollection: (MusicCollectionItem) -> Void
    let onQuickSearchMood: (String) -> Void

    @Environment(AudioPlayerEngine.self) private var player
    @Environment(YTMusicAuthManager.self) private var authManager

    @State private var shelves: [HomeShelf] = []
    @State private var isLoading = false
    @State private var errorMessage: String?

    private let moods: [(title: String, icon: String, tint: Color)] = [
        ("Chill", "moon.stars.fill", Color(red: 0.36, green: 0.65, blue: 1.0)),
        ("Focus", "brain.head.profile", Color(red: 0.30, green: 0.88, blue: 0.72)),
        ("Workout", "flame.fill", Color(red: 1.0, green: 0.45, blue: 0.36)),
        ("Indonesian Pop", "music.mic", Color(red: 0.96, green: 0.40, blue: 0.68)),
        ("Lo-Fi Beats", "headphones", Color(red: 0.62, green: 0.48, blue: 1.0)),
        ("Night Drive", "car.fill", Color(red: 0.28, green: 0.82, blue: 0.96))
    ]

    var body: some View {
        ScrollView(showsIndicators: false) {
            LazyVStack(alignment: .leading, spacing: 26) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Explore")
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                    Text("Charts, new releases & curated moods")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(AuralysTheme.textSecondary)
                }
                .padding(.horizontal, 20)

                // Mood Quick Pills Grid
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    ForEach(moods, id: \.title) { mood in
                        Button {
                            Haptics.light()
                            onQuickSearchMood(mood.title)
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: mood.icon)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(mood.tint)
                                    .frame(width: 30, height: 30)
                                    .background(mood.tint.opacity(0.18), in: Circle())

                                Text(mood.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)

                                Spacer()
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .liquidGlass(.rounded(18), interactive: true, tint: mood.tint)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 20)

                if isLoading && shelves.isEmpty {
                    ProgressView()
                        .tint(AuralysTheme.accentCyan)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 48)
                } else if let errorMessage, shelves.isEmpty {
                    VStack(spacing: 12) {
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundStyle(AuralysTheme.textSecondary)
                        Button("Retry") {
                            Task { await loadExplore(force: true) }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(AuralysTheme.accentCyan)
                        .foregroundStyle(.black)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 32)
                } else {
                    ForEach(shelves) { shelf in
                        VStack(alignment: .leading, spacing: 12) {
                            Text(shelf.title)
                                .font(.title3.weight(.bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 20)

                            if shelf.layout == .quickPicksTracks && !shelf.tracks.isEmpty {
                                VStack(spacing: 4) {
                                    ForEach(shelf.tracks.prefix(6)) { track in
                                        TrackRowView(track: track) {
                                            player.play(track: track, inQueue: shelf.tracks)
                                        }
                                    }
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)
                                .liquidGlass(.rounded(22))
                                .padding(.horizontal, 20)
                            } else {
                                ScrollView(.horizontal, showsIndicators: false) {
                                    LazyHStack(spacing: 14) {
                                        ForEach(shelf.tracks) { track in
                                            Button {
                                                Haptics.light()
                                                player.play(track: track, inQueue: shelf.tracks)
                                            } label: {
                                                VStack(alignment: .leading, spacing: 8) {
                                                    CachedArtworkView(url: track.highResArtworkURL, cornerRadius: 18)
                                                        .frame(width: 152, height: 152)
                                                    Text(track.title)
                                                        .font(.subheadline.weight(.semibold))
                                                        .foregroundStyle(.white)
                                                        .lineLimit(1)
                                                    Text(track.artist)
                                                        .font(.caption)
                                                        .foregroundStyle(AuralysTheme.textSecondary)
                                                        .lineLimit(1)
                                                }
                                                .frame(width: 152, alignment: .leading)
                                            }
                                            .buttonStyle(.plain)
                                        }

                                        ForEach(shelf.collections) { col in
                                            Button {
                                                Haptics.light()
                                                onSelectCollection(col)
                                            } label: {
                                                CollectionCardView(item: col)
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                    .padding(.horizontal, 20)
                                }
                            }
                        }
                    }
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
            await loadExplore(force: true)
        }
        .task {
            await loadExplore(force: false)
        }
    }

    private func loadExplore(force: Bool) async {
        if !force && !shelves.isEmpty { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            shelves = try await YTMusicClient.shared.fetchExplore(session: authManager.session)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
