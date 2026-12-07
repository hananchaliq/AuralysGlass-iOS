import AVKit
import SwiftUI
import UIKit

struct TrackRowView: View {
    let track: Track
    var indexNumber: Int? = nil
    let onTap: () -> Void

    @Environment(AudioPlayerEngine.self) private var player
    @Environment(YTMusicAuthManager.self) private var authManager
    @Environment(OfflineDownloadManager.self) private var downloadManager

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
                        .font(.subheadline.monospacedDigit().weight(.medium))
                        .foregroundStyle(isCurrent ? AuralysTheme.accentCyan : AuralysTheme.textTertiary)
                        .frame(width: 24, alignment: .center)
                }

                ZStack {
                    CachedArtworkView(url: track.thumbnailURL, cornerRadius: 10)
                        .frame(width: 52, height: 52)

                    if isCurrent {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color.black.opacity(0.42))
                            .frame(width: 52, height: 52)
                        Image(systemName: player.isPlaying ? "waveform" : "pause.fill")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(AuralysTheme.accentCyan)
                    }
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        Text(track.title)
                            .font(.body.weight(isCurrent ? .semibold : .medium))
                            .foregroundStyle(isCurrent ? AuralysTheme.accentCyan : AuralysTheme.textPrimary)
                            .lineLimit(1)

                        if track.isExplicit {
                            Image(systemName: "e.square.fill")
                                .font(.caption2)
                                .foregroundStyle(AuralysTheme.textTertiary)
                        }
                    }

                    HStack(spacing: 6) {
                        if downloadManager.isDownloaded(track.id) {
                            Image(systemName: "arrow.down.circle.fill")
                                .font(.caption2)
                                .foregroundStyle(AuralysTheme.accentMint)
                        }
                        Text(track.artist)
                            .font(.subheadline)
                            .foregroundStyle(AuralysTheme.textSecondary)
                            .lineLimit(1)

                        if !track.formattedDuration.isEmpty {
                            Text("• \(track.formattedDuration)")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(AuralysTheme.textTertiary)
                        }
                    }
                }

                Spacer(minLength: 8)

                Menu {
                    Button {
                        player.enqueueNext(track)
                    } label: {
                        Label("Play Next", systemImage: "text.insert")
                    }

                    Button {
                        player.appendToQueue(track)
                    } label: {
                        Label("Add to Queue", systemImage: "text.append")
                    }

                    Button {
                        Task { await player.toggleLike(for: track) }
                    } label: {
                        Label(
                            player.isLiked(track.id) ? "Remove Like" : "Like on YT Music",
                            systemImage: player.isLiked(track.id) ? "heart.slash" : "heart"
                        )
                    }

                    if downloadManager.isDownloaded(track.id) {
                        Button(role: .destructive) {
                            Task { await downloadManager.delete(trackID: track.id) }
                        } label: {
                            Label("Remove Offline Download", systemImage: "trash")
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
                            Label("Download Offline", systemImage: "arrow.down.circle")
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
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
                }
                .accessibilityLabel("More actions for \(track.title)")
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct CollectionCardView: View {
    let item: MusicCollectionItem
    var width: CGFloat = 158

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            CachedArtworkView(
                url: item.highResArtworkURL,
                cornerRadius: item.kind == .artist ? width / 2 : 18,
                fallbackIcon: item.kind == .likedSongs ? "heart.fill" : "music.note.list"
            )
            .frame(width: width, height: width)
            .shadow(color: .black.opacity(0.32), radius: 12, y: 6)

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
        picker.tintColor = UIColor.white.withAlphaComponent(0.82)
        picker.prioritizesVideoDevices = false
        return picker
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}
