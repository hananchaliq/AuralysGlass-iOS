import SwiftUI

/// Viral Auralys-style real-time karaoke synced lyrics view with luminous active highlight,
/// subtle depth blur on inactive lines, auto-centering scroll, and tap-to-seek.
struct SyncedLyricsView: View {
    @Environment(AudioPlayerEngine.self) private var player

    private var activeLineID: Int? {
        guard let lyrics = player.currentLyrics, lyrics.isSynced else { return nil }
        let now = player.currentTime + 0.15
        var matched: Int?
        for line in lyrics.lines {
            if let t = line.timeSeconds, t <= now {
                matched = line.id
            } else {
                break
            }
        }
        return matched
    }

    var body: some View {
        Group {
            if player.isLoadingLyrics {
                VStack(spacing: 14) {
                    ProgressView()
                        .tint(.white)
                        .scaleEffect(1.1)
                    Text("Syncing lyrics...")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(AuralysTheme.textSecondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let lyrics = player.currentLyrics, !lyrics.lines.isEmpty {
                ScrollViewReader { proxy in
                    ScrollView(showsIndicators: false) {
                        LazyVStack(alignment: .leading, spacing: 22) {
                            HStack(spacing: 8) {
                                Image(systemName: lyrics.isSynced ? "sparkles" : "text.quote")
                                    .font(.caption.weight(.semibold))
                                Text(lyrics.isSynced ? "Synced Karaoke • \(lyrics.source)" : "Lyrics • \(lyrics.source)")
                                    .font(.caption.weight(.semibold))
                            }
                            .foregroundStyle(AuralysTheme.accentCyan)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .liquidGlass(.capsule)
                            .padding(.bottom, 6)

                            ForEach(lyrics.lines) { line in
                                let isActive = lyrics.isSynced ? (line.id == activeLineID) : true
                                let isPast = lyrics.isSynced && (activeLineID.map { line.id < $0 } ?? false)

                                Button {
                                    if let seekTime = line.timeSeconds {
                                        Haptics.light()
                                        player.seek(to: seekTime)
                                    }
                                } label: {
                                    Text(line.text)
                                        .font(.system(
                                            size: isActive ? 27 : 22,
                                            weight: isActive ? .bold : .semibold,
                                            design: .rounded
                                        ))
                                        .foregroundStyle(
                                            isActive
                                                ? Color.white
                                                : (isPast ? Color.white.opacity(0.32) : Color.white.opacity(0.46))
                                        )
                                        .multilineTextAlignment(.leading)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .scaleEffect(isActive ? 1.0 : 0.96, anchor: .leading)
                                        .blur(radius: lyrics.isSynced && !isActive ? 1.1 : 0)
                                        .shadow(
                                            color: isActive ? Color.white.opacity(0.28) : .clear,
                                            radius: 12,
                                            y: 2
                                        )
                                        .animation(AuralysTheme.lyricSpring, value: activeLineID)
                                }
                                .buttonStyle(.plain)
                                .id(line.id)
                            }
                        }
                        .padding(.horizontal, 26)
                        .padding(.vertical, 48)
                    }
                    .mask(
                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: 0.0),
                                .init(color: .black, location: 0.10),
                                .init(color: .black, location: 0.88),
                                .init(color: .clear, location: 1.0)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .onChange(of: activeLineID) { _, newID in
                        guard let newID else { return }
                        withAnimation(.easeInOut(duration: 0.45)) {
                            proxy.scrollTo(newID, anchor: .center)
                        }
                    }
                }
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "quote.bubble")
                        .font(.system(size: 38, weight: .light))
                        .foregroundStyle(AuralysTheme.textTertiary)
                    Text("Lyrics unavailable for this track")
                        .font(.headline)
                        .foregroundStyle(AuralysTheme.textPrimary)
                    Text("Instrumental tracks or very new releases may not have synced lyrics yet.")
                        .font(.subheadline)
                        .foregroundStyle(AuralysTheme.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 36)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}
