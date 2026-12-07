import SwiftUI

struct SettingsView: View {
    @Environment(AudioPlayerEngine.self) private var player
    @Environment(YTMusicAuthManager.self) private var authManager
    @Environment(OfflineDownloadManager.self) private var downloadManager

    @State private var showClearDownloadsConfirm = false
    @State private var cacheClearedNotice = false

    var body: some View {
        @Bindable var bindablePlayer = player

        ZStack {
            AuralysTheme.obsidianBase.ignoresSafeArea()

            List {
                // Google / YouTube Music Account Sync Section
                Section("YouTube Music Account") {
                    HStack(spacing: 14) {
                        if let avatarURL = authManager.avatarURL {
                            CachedArtworkView(url: avatarURL, cornerRadius: 26, fallbackIcon: "person.fill")
                                .frame(width: 52, height: 52)
                        } else {
                            Image(systemName: authManager.isSignedIn ? "person.crop.circle.fill" : "person.crop.circle")
                                .font(.system(size: 40))
                                .foregroundStyle(AuralysTheme.accentCyan)
                                .frame(width: 52, height: 52)
                        }

                        VStack(alignment: .leading, spacing: 3) {
                            Text(authManager.displayName)
                                .font(.headline)
                                .foregroundStyle(.white)
                            Text(authManager.accountHandle)
                                .font(.caption)
                                .foregroundStyle(AuralysTheme.textSecondary)
                        }
                    }
                    .padding(.vertical, 4)

                    if authManager.isSignedIn {
                        Button {
                            Task { await authManager.refreshProfile() }
                        } label: {
                            Label(
                                authManager.isSyncingProfile ? "Syncing Profile..." : "Refresh Account Sync",
                                systemImage: "arrow.triangle.2.circlepath"
                            )
                        }

                        Button(role: .destructive) {
                            Task { await authManager.signOut() }
                        } label: {
                            Label("Sign Out from YouTube Music", systemImage: "rectangle.portrait.and.arrow.right")
                        }
                    } else {
                        Button {
                            authManager.showLoginSheet = true
                        } label: {
                            Label("Sign in with Google / YT Music", systemImage: "person.badge.key.fill")
                                .foregroundStyle(AuralysTheme.accentCyan)
                                .fontWeight(.semibold)
                        }
                    }
                }
                .listRowBackground(Color.white.opacity(0.06))

                // Playback & Audio Quality
                Section("Audio & Playback") {
                    Picker("Streaming Quality", selection: $bindablePlayer.preferredQuality) {
                        ForEach(AudioQuality.allCases) { quality in
                            Text(quality.rawValue).tag(quality)
                        }
                    }

                    Toggle(isOn: $bindablePlayer.autoplayEnabled) {
                        Label("Autoplay Radio", systemImage: "infinity")
                    }
                    .tint(AuralysTheme.accentCyan)
                }
                .listRowBackground(Color.white.opacity(0.06))

                // Offline Storage & Cache
                Section("Storage & Cache") {
                    HStack {
                        Label("Offline Tracks", systemImage: "arrow.down.circle.fill")
                            .foregroundStyle(.white)
                        Spacer()
                        Text("\(downloadManager.downloadedRecords.count) songs (\(downloadManager.totalStorageFormatted))")
                            .font(.subheadline)
                            .foregroundStyle(AuralysTheme.textSecondary)
                    }

                    Button {
                        Task {
                            await StreamExtractor.shared.clearCache()
                            cacheClearedNotice = true
                        }
                    } label: {
                        Label(
                            cacheClearedNotice ? "Stream Cache Cleared" : "Clear Audio Stream Cache",
                            systemImage: "sparkles"
                        )
                    }

                    if !downloadManager.downloadedRecords.isEmpty {
                        Button(role: .destructive) {
                            showClearDownloadsConfirm = true
                        } label: {
                            Label("Delete All Offline Downloads", systemImage: "trash")
                        }
                    }
                }
                .listRowBackground(Color.white.opacity(0.06))

                // About & Zero-Cost Sideload Info
                Section("About Auralys Glass") {
                    HStack {
                        Text("Version")
                        Spacer()
                        Text("1.0.0 (iOS Liquid Glass)")
                            .foregroundStyle(AuralysTheme.textSecondary)
                    }
                    HStack {
                        Text("Playback Engine")
                        Spacer()
                        Text("Direct Audio • Ad-Free")
                            .foregroundStyle(AuralysTheme.accentMint)
                    }
                    HStack {
                        Text("Lyrics Provider")
                        Spacer()
                        Text("LRCLIB + YT Music")
                            .foregroundStyle(AuralysTheme.textSecondary)
                    }
                }
                .listRowBackground(Color.white.opacity(0.06))
            }
            .scrollContentBackground(.hidden)
            .safeAreaInset(edge: .bottom) {
                Color.clear.frame(
                    height: player.currentTrack == nil
                        ? AuralysTheme.bottomContentInsetTabOnly
                        : AuralysTheme.bottomContentInsetWithMiniPlayer
                )
            }
        }
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.large)
        .confirmationDialog(
            "Delete all downloaded offline songs?",
            isPresented: $showClearDownloadsConfirm,
            titleVisibility: .visible
        ) {
            Button("Delete All", role: .destructive) {
                Task { await downloadManager.clearAllDownloads() }
            }
            Button("Cancel", role: .cancel) {}
        }
    }
}
