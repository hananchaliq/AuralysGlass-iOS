import SwiftUI

struct QueueSheetView: View {
    @Environment(AudioPlayerEngine.self) private var player
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var bindablePlayer = player

        NavigationStack {
            ZStack {
                AuralysTheme.obsidianBase.ignoresSafeArea()

                List {
                    Section {
                        Toggle(isOn: $bindablePlayer.autoplayEnabled) {
                            Label("Radio Putar Otomatis", systemImage: "infinity")
                                .font(.subheadline.weight(.medium))
                        }
                        .tint(AuralysTheme.accentCyan)
                    }
                    .listRowBackground(AuralysTheme.cardSurface)

                    if !player.queue.isEmpty {
                        Section("Antrean (\(player.queue.count) lagu)") {
                            ForEach(Array(player.queue.enumerated()), id: \.offset) { index, track in
                                HStack(spacing: 12) {
                                    CachedArtworkView(url: track.thumbnailURL, cornerRadius: 8, maxPixelSize: 140)
                                        .frame(width: 44, height: 44)

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(track.title)
                                            .font(.subheadline.weight(index == player.currentIndex ? .bold : .medium))
                                            .foregroundStyle(index == player.currentIndex ? AuralysTheme.accentCyan : .white)
                                            .lineLimit(1)
                                        Text(track.artist)
                                            .font(.caption)
                                            .foregroundStyle(AuralysTheme.textSecondary)
                                            .lineLimit(1)
                                    }

                                    Spacer()

                                    if index == player.currentIndex {
                                        Image(systemName: "waveform")
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(AuralysTheme.accentCyan)
                                    }
                                }
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    Haptics.light()
                                    player.play(track: track, inQueue: player.queue)
                                }
                            }
                            .onMove { source, destination in
                                player.moveQueueItems(from: source, to: destination)
                            }
                            .onDelete { offsets in
                                player.removeQueueItem(at: offsets)
                            }
                        }
                        .listRowBackground(AuralysTheme.cardSurface)
                    }
                }
                .scrollContentBackground(.hidden)
            }
            .navigationTitle("Antrean Putar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    EditButton()
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Selesai") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}
