import AVKit
import SwiftUI

struct StreakBannerCard: View {
    let streakDays: Int
    let listenedToday: Bool

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                if listenedToday && streakDays > 0 {
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [
                                    AuralysTheme.streakFlame.opacity(0.45),
                                    AuralysTheme.streakFlame.opacity(0.0)
                                ],
                                center: .center,
                                startRadius: 4,
                                endRadius: 34
                            )
                        )
                        .frame(width: 64, height: 64)
                }

                Image(systemName: "flame.fill")
                    .font(.system(size: 32, weight: .semibold))
                    .foregroundStyle(
                        listenedToday && streakDays > 0
                            ? AnyShapeStyle(
                                LinearGradient(
                                    colors: [Color(red: 1.0, green: 0.72, blue: 0.25), AuralysTheme.streakFlame],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            : AnyShapeStyle(Color.white.opacity(0.32))
                    )
            }
            .frame(width: 48, height: 48)

            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(max(streakDays, 1))")
                        .font(.system(size: 19, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                    Text("hari berturut-turut")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(AuralysTheme.textSecondary)
                }

                Text(
                    listenedToday && streakDays > 0
                        ? "Berkobar"
                        : "Apimu sedang istirahat. Putar satu lagu hari ini agar menyala lagi"
                )
                .font(.caption)
                .foregroundStyle(AuralysTheme.textTertiary)
                .lineLimit(2)
            }

            Spacer(minLength: 4)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(AuralysTheme.cardSurface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(
                    listenedToday && streakDays > 0
                        ? AuralysTheme.streakFlame.opacity(0.22)
                        : AuralysTheme.hairlineBorder,
                    lineWidth: 0.8
                )
        )
    }
}

struct TrackRowView: View {
    let track: Track
    var indexNumber: Int? = nil
    let onTap: () -> Void

    @Environment(AudioPlayerEngine.self) private var player
    @Environment(YTMusicAuthManager.self) private var authManager
    @Environment(OfflineDownloadManager.self) private var downloadManager
    @Environment(ListeningStatsManager.self) private var statsManager

    private var isCurrent: Bool {
        player.currentTrack?.id == track.id
    }

    var body: some View {
        Button {
            Haptics.light()
            onTap()
        } label: {
            HStack(spacing: 12) {
                if let indexNumber {
                    Text("\(indexNumber)")
                        .font(.subheadline.monospacedDigit().weight(.semibold))
                        .foregroundStyle(isCurrent ? AuralysTheme.accentCyan : AuralysTheme.textTertiary)
                        .frame(width: 24, alignment: .center)
                }

                ZStack {
                    CachedArtworkView(url: track.thumbnailURL, cornerRadius: 10, maxPixelSize: 160)
                        .frame(width: 50, height: 50)

                    if isCurrent {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color.black.opacity(0.52))
                            .frame(width: 50, height: 50)
                        if player.isPlaying {
                            LiveAudioVisualizerBars(
                                isPlaying: true,
                                tint: AuralysTheme.accentCyan,
                                barWidth: 3.0,
                                maxHeight: 16
                            )
                        } else {
                            Image(systemName: "pause.fill")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(AuralysTheme.accentCyan)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        Text(track.title)
                            .font(.subheadline.weight(isCurrent ? .bold : .semibold))
                            .foregroundStyle(isCurrent ? AuralysTheme.accentCyan : AuralysTheme.textPrimary)
                            .lineLimit(1)

                        if track.isExplicit {
                            Image(systemName: "e.square.fill")
                                .font(.caption2)
                                .foregroundStyle(AuralysTheme.textTertiary)
                        }
                    }

                    HStack(spacing: 5) {
                        if downloadManager.isDownloaded(track.id) {
                            Image(systemName: "arrow.down.circle.fill")
                                .font(.caption2)
                                .foregroundStyle(AuralysTheme.accentMint)
                        }
                        Text(track.artist)
                            .font(.caption)
                            .foregroundStyle(AuralysTheme.textSecondary)
                            .lineLimit(1)

                        if !track.formattedDuration.isEmpty {
                            Text("• \(track.formattedDuration)")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(AuralysTheme.textTertiary)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Menu {
                    Button {
                        player.enqueueNext(track)
                    } label: {
                        Label("Putar Berikutnya", systemImage: "text.insert")
                    }

                    Button {
                        player.appendToQueue(track)
                    } label: {
                        Label("Tambahkan ke Antrean", systemImage: "text.append")
                    }

                    Button {
                        Task { await player.toggleLike(for: track) }
                    } label: {
                        Label(
                            player.isLiked(track.id) ? "Hapus dari Disukai" : "Sukai di YT Music",
                            systemImage: player.isLiked(track.id) ? "heart.slash" : "heart"
                        )
                    }

                    if !statsManager.localPlaylists.isEmpty {
                        Menu("Tambahkan ke Playlist") {
                            ForEach(statsManager.localPlaylists) { pl in
                                Button(pl.title) {
                                    Task {
                                        await statsManager.addTrack(track, to: pl, session: authManager.session)
                                    }
                                }
                            }
                        }
                    }

                    if downloadManager.isDownloaded(track.id) {
                        Button(role: .destructive) {
                            Task { await downloadManager.delete(trackID: track.id) }
                        } label: {
                            Label("Hapus Unduhan Offline", systemImage: "trash")
                        }
                    } else {
                        Button {
                            Task {
                                await downloadManager.download(
                                    track: track,
                                    session: authManager.session,
                                    quality: player.preferredQuality
                                )
                            }
                        } label: {
                            Label("Unduh Offline", systemImage: "arrow.down.circle")
                        }
                    }
                } label: {
                    Group {
                        if downloadManager.isDownloading(track.id) {
                            ProgressView()
                                .tint(AuralysTheme.accentCyan)
                                .scaleEffect(0.8)
                        } else {
                            Image(systemName: "ellipsis")
                                .font(.body.weight(.medium))
                                .foregroundStyle(AuralysTheme.textSecondary)
                        }
                    }
                    .frame(width: 40, height: 40)
                    .contentShape(Rectangle())
                }
                .accessibilityLabel("Opsi untuk \(track.title)")
            }
            .padding(.vertical, 5)
            .contentShape(Rectangle())
        }
        .buttonStyle(TactileGlassPressStyle(pressedScale: 0.975, cornerRadius: 12))
    }
}

struct CollectionCardView: View {
    let item: MusicCollectionItem
    var width: CGFloat? = 152
    var showPlayBadge: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Group {
                if let width {
                    CachedArtworkView(
                        url: item.highResArtworkURL,
                        cornerRadius: item.kind == .artist ? width / 2 : 14,
                        fallbackIcon: item.kind == .likedSongs ? "heart.fill" : "music.note.list",
                        maxPixelSize: 320,
                        showPlayBadge: showPlayBadge
                    )
                    .frame(width: width, height: width)
                } else {
                    CachedArtworkView(
                        url: item.highResArtworkURL,
                        cornerRadius: 14,
                        fallbackIcon: item.kind == .likedSongs ? "heart.fill" : "music.note.list",
                        maxPixelSize: 320,
                        showPlayBadge: showPlayBadge
                    )
                    .aspectRatio(1, contentMode: .fit)
                }
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AuralysTheme.textPrimary)
                    .lineLimit(1)

                if !item.subtitle.isEmpty {
                    Text(item.subtitle)
                        .font(.caption)
                        .foregroundStyle(AuralysTheme.textSecondary)
                        .lineLimit(1)
                }
            }
        }
        .frame(width: width, alignment: .leading)
    }
}

struct AirPlayRoutePickerView: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.activeTintColor = UIColor(AuralysTheme.accentCyan)
        picker.tintColor = UIColor.white.withAlphaComponent(0.86)
        picker.prioritizesVideoDevices = false
        return picker
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}
