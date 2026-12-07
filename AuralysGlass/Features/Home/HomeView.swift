import SwiftUI

struct HomeView: View {
    let onSelectCollection: (MusicCollectionItem) -> Void
    let onOpenSettings: () -> Void

    @Environment(AudioPlayerEngine.self) private var player
    @Environment(YTMusicAuthManager.self) private var authManager

    @State private var shelves: [HomeShelf] = []
    @State private var isLoading = false
    @State private var errorMessage: String?

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 5..<12: return "Good Morning"
        case 12..<17: return "Good Afternoon"
        case 17..<22: return "Good Evening"
        default: return "Late Night Vibes"
        }
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            LazyVStack(alignment: .leading, spacing: 26) {
                headerBar

                if !authManager.isSignedIn {
                    signInPromptCard
                }

                if !player.recentlyPlayed.isEmpty {
                    recentlyPlayedSection
                }

                if isLoading && shelves.isEmpty {
                    loadingStateView
                } else if let errorMessage, shelves.isEmpty {
                    errorStateView(message: errorMessage)
                } else {
                    ForEach(shelves) { shelf in
                        shelfSection(shelf)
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
            await loadHomeFeed(force: true)
        }
        .task(id: authManager.session?.updatedAt) {
            await loadHomeFeed(force: false)
        }
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 3) {
                Text(greeting)
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .foregroundStyle(AuralysTheme.textPrimary)

                HStack(spacing: 6) {
                    Circle()
                        .fill(authManager.isSignedIn ? AuralysTheme.accentMint : AuralysTheme.accentCyan)
                        .frame(width: 7, height: 7)
                    Text(authManager.isSignedIn ? "Synced with \(authManager.displayName)" : "YouTube Music • Ad-Free")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(AuralysTheme.textSecondary)
                }
            }

            Spacer()

            Button {
                Haptics.light()
                onOpenSettings()
            } label: {
                Group {
                    if let avatarURL = authManager.avatarURL {
                        CachedArtworkView(url: avatarURL, cornerRadius: 22, fallbackIcon: "person.fill")
                            .frame(width: 42, height: 42)
                    } else {
                        Image(systemName: authManager.isSignedIn ? "person.crop.circle.fill" : "gearshape.fill")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 44, height: 44)
                    }
                }
                .liquidGlass(.circle, interactive: true)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Account and settings")
        }
        .padding(.horizontal, 20)
    }

    // MARK: - Sync Account CTA Card

    private var signInPromptCard: some View {
        HStack(spacing: 14) {
            Image(systemName: "person.badge.key.fill")
                .font(.title2.weight(.semibold))
                .foregroundStyle(AuralysTheme.accentCyan)
                .frame(width: 46, height: 46)
                .background(AuralysTheme.accentCyan.opacity(0.16), in: Circle())

            VStack(alignment: .leading, spacing: 3) {
                Text("Sync YouTube Music")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.white)
                Text("Login Google agar playlist, Liked Songs, dan rekomendasi muncul otomatis.")
                    .font(.caption)
                    .foregroundStyle(AuralysTheme.textSecondary)
                    .lineLimit(2)
            }

            Spacer(minLength: 6)

            Button {
                Haptics.light()
                authManager.showLoginSheet = true
            } label: {
                Text("Sign In")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(AuralysTheme.accentCyan, in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(14)
        .liquidGlass(.rounded(22), interactive: true)
        .padding(.horizontal, 20)
    }

    // MARK: - Recently Played

    private var recentlyPlayedSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Jump Back In")
                .font(.title3.weight(.bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 20)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 14) {
                    ForEach(player.recentlyPlayed.prefix(12)) { track in
                        Button {
                            Haptics.light()
                            player.play(track: track, inQueue: player.recentlyPlayed)
                        } label: {
                            VStack(alignment: .leading, spacing: 7) {
                                CachedArtworkView(url: track.highResArtworkURL, cornerRadius: 16)
                                    .frame(width: 132, height: 132)
                                    .shadow(color: .black.opacity(0.32), radius: 10, y: 5)
                                Text(track.title)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                Text(track.artist)
                                    .font(.caption2)
                                    .foregroundStyle(AuralysTheme.textSecondary)
                                    .lineLimit(1)
                            }
                            .frame(width: 132, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 20)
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
                        .tracking(0.9)
                        .foregroundStyle(AuralysTheme.accentCyan)
                }
                Text(shelf.title)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.white)
            }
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
                                        .frame(width: 156, height: 156)
                                        .shadow(color: .black.opacity(0.32), radius: 12, y: 6)
                                    Text(track.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.white)
                                        .lineLimit(1)
                                    Text(track.artist)
                                        .font(.caption)
                                        .foregroundStyle(AuralysTheme.textSecondary)
                                        .lineLimit(1)
                                }
                                .frame(width: 156, alignment: .leading)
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

    // MARK: - Loading & Error

    private var loadingStateView: some View {
        VStack(spacing: 14) {
            ProgressView()
                .tint(AuralysTheme.accentCyan)
                .scaleEffect(1.2)
            Text("Loading YouTube Music feed...")
                .font(.subheadline)
                .foregroundStyle(AuralysTheme.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 64)
    }

    private func errorStateView(message: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 36))
                .foregroundStyle(AuralysTheme.accentCyan)
            Text("Couldn't load Home feed")
                .font(.headline)
                .foregroundStyle(.white)
            Text(message)
                .font(.caption)
                .foregroundStyle(AuralysTheme.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Button("Retry") {
                Task { await loadHomeFeed(force: true) }
            }
            .buttonStyle(.borderedProminent)
            .tint(AuralysTheme.accentCyan)
            .foregroundStyle(.black)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
    }

    private func loadHomeFeed(force: Bool) async {
        if !force && !shelves.isEmpty { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            let loaded = try await YTMusicClient.shared.fetchHome(session: authManager.session)
            shelves = loaded
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
