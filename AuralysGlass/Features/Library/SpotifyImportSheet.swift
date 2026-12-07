import SwiftUI
import UIKit

/// Auvalys-style Spotify Playlist & Album Importer Sheet (100% Free, Zero Spotify Login Required!)
struct SpotifyImportSheet: View {
    @Environment(AudioPlayerEngine.self) private var player
    @Environment(YTMusicAuthManager.self) private var authManager
    @Environment(ListeningStatsManager.self) private var statsManager
    @Environment(\.dismiss) private var dismiss

    @State private var spotifyURLText = ""
    @State private var syncToYTMusic = true
    @State private var isImporting = false
    @State private var statusMessage: String?
    @State private var errorMessage: String?
    @State private var progressCurrent = 0
    @State private var progressTotal = 0
    @State private var importedPlaylist: LocalPlaylist?

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    // Header Banner
                    HStack(spacing: 14) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(Color(red: 0.11, green: 0.73, blue: 0.33).opacity(0.20))
                                .frame(width: 54, height: 54)
                            Image(systemName: "arrow.down.doc.fill")
                                .font(.title2.weight(.bold))
                                .foregroundStyle(Color(red: 0.11, green: 0.84, blue: 0.38))
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text("Impor dari Spotify")
                                .font(.headline.weight(.bold))
                                .foregroundStyle(.white)
                            Text("Tempel tautan playlist atau album Spotify publik untuk langsung dibawa ke Aurora (Gratis & Bebas Iklan).")
                                .font(.caption)
                                .foregroundStyle(AuralysTheme.textSecondary)
                        }
                    }
                    .padding(16)
                    .background(AuralysTheme.cardSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                    // Link Input + Paste from Clipboard
                    VStack(alignment: .leading, spacing: 10) {
                        Text("TAUTAN PLAYLIST / ALBUM SPOTIFY")
                            .font(.caption2.weight(.bold))
                            .tracking(0.8)
                            .foregroundStyle(AuralysTheme.textSecondary)

                        HStack(spacing: 8) {
                            TextField("https://open.spotify.com/playlist/...", text: $spotifyURLText)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .foregroundStyle(.white)
                                .tint(AuralysTheme.accentCyan)

                            Button {
                                if let clip = UIPasteboard.general.string {
                                    spotifyURLText = clip.trimmingCharacters(in: .whitespacesAndNewlines)
                                    Haptics.light()
                                }
                            } label: {
                                Text("Tempel")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(.black)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .background(Color.white, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .background(AuralysTheme.cardSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(AuralysTheme.hairlineBorder, lineWidth: 0.8)
                        )

                        if authManager.isSignedIn {
                            Toggle(isOn: $syncToYTMusic) {
                                Text("Simpan juga ke Playlist akun YouTube Music")
                                    .font(.subheadline)
                                    .foregroundStyle(.white)
                            }
                            .tint(AuralysTheme.accentCyan)
                            .padding(.top, 4)
                        }
                    }

                    // Progress or Error feedback
                    if isImporting {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                ProgressView().tint(AuralysTheme.accentCyan)
                                Text(statusMessage ?? "Membaca daftar lagu Spotify...")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.white)
                            }
                            if progressTotal > 0 {
                                ProgressView(value: Double(progressCurrent), total: Double(progressTotal))
                                    .tint(AuralysTheme.accentCyan)
                                Text("Mencocokkan \(progressCurrent) dari \(progressTotal) lagu ke YouTube Music...")
                                    .font(.caption)
                                    .foregroundStyle(AuralysTheme.textSecondary)
                            }
                        }
                        .padding(16)
                        .background(AuralysTheme.cardSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(AuralysTheme.accentRose)
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(AuralysTheme.accentRose.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    // Success Card
                    if let importedPlaylist {
                        VStack(alignment: .leading, spacing: 12) {
                            Label("Berhasil mengimpor \"\(importedPlaylist.title)\"!", systemImage: "checkmark.seal.fill")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(AuralysTheme.accentMint)

                            Text("\(importedPlaylist.tracks.count) lagu berhasil dicocokkan dan tersimpan di Pustaka.")
                                .font(.caption)
                                .foregroundStyle(AuralysTheme.textSecondary)

                            HStack(spacing: 10) {
                                Button {
                                    Haptics.medium()
                                    if let first = importedPlaylist.tracks.first {
                                        player.play(track: first, inQueue: importedPlaylist.tracks, fromPlaylist: true)
                                    }
                                    dismiss()
                                } label: {
                                    Label("Putar Sekarang", systemImage: "play.fill")
                                        .font(.subheadline.weight(.bold))
                                        .foregroundStyle(.black)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 12)
                                        .background(Color.white, in: Capsule())
                                }
                                .buttonStyle(.plain)

                                Button {
                                    Haptics.medium()
                                    player.playShuffled(tracks: importedPlaylist.tracks, fromPlaylist: true)
                                    dismiss()
                                } label: {
                                    Label("Acak", systemImage: "shuffle")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.white)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 12)
                                        .background(AuralysTheme.cardSurfaceElevated, in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(16)
                        .background(AuralysTheme.cardSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    }

                    // Primary Import CTA
                    Button {
                        Task { await runImport() }
                    } label: {
                        Text(isImporting ? "Sedang Mengimpor..." : "Mulai Impor Playlist")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.black)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(
                                (spotifyURLText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isImporting)
                                    ? Color.white.opacity(0.35)
                                    : Color.white,
                                in: Capsule()
                            )
                    }
                    .buttonStyle(.plain)
                    .disabled(spotifyURLText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isImporting)
                }
                .padding(16)
            }
            .background(AuralysTheme.obsidianBase.ignoresSafeArea())
            .navigationTitle("Impor Spotify")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Selesai") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func runImport() async {
        isImporting = true
        errorMessage = nil
        importedPlaylist = nil
        progressCurrent = 0
        progressTotal = 0
        statusMessage = "Mengambil metadata dari Spotify..."
        defer { isImporting = false }

        do {
            let preview = try await SpotifyImportService.shared.fetchSpotifyMetadata(from: spotifyURLText)
            progressTotal = min(preview.seeds.count, 60)
            statusMessage = "Menemukan \(preview.seeds.count) lagu di \"\(preview.title)\""

            let session = authManager.session
            let matchedTracks = await SpotifyImportService.shared.matchSeedsToYTMusic(
                seeds: preview.seeds,
                session: session
            ) { done, total in
                Task { @MainActor in
                    self.progressCurrent = done
                    self.progressTotal = total
                }
            }

            guard !matchedTracks.isEmpty else {
                errorMessage = "Lagu dari playlist ini tidak dapat dicocokkan. Coba lagi saat koneksi stabil."
                return
            }

            var remoteID: String?
            if syncToYTMusic, let session, session.isValid {
                statusMessage = "Menyinkronkan playlist ke akun YouTube Music..."
                remoteID = try? await YTMusicClient.shared.createPlaylist(
                    title: preview.title,
                    privacyStatus: "PRIVATE",
                    session: session
                )
                if let remoteID {
                    for track in matchedTracks.prefix(35) {
                        try? await YTMusicClient.shared.addTrackToPlaylist(
                            playlistId: remoteID,
                            videoId: track.id,
                            session: session
                        )
                    }
                }
            }

            importedPlaylist = await statsManager.saveImportedPlaylist(
                title: preview.title,
                tracks: matchedTracks,
                remotePlaylistId: remoteID
            )
            Haptics.medium()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
