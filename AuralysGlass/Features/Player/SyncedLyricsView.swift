import SwiftUI

/// Auvalys-grade Word-by-Word Karaoke Lyrics with 1-Tap Auto-Translation (`Asli` / `ID` / `EN`)
/// and 1-Tap Story Poster Card creator.
struct SyncedLyricsView: View {
    let onOpenStoryCard: () -> Void

    @Environment(AudioPlayerEngine.self) private var player

    @State private var translationLanguage: LyricsTranslationLanguage = .off
    @State private var translations: [Int: String] = [:]
    @State private var isTranslating = false

    private var currentSyncedTime: Double {
        player.currentTime + 0.15 + player.lyricsTimingOffsetSeconds
    }

    private var activeLineIndex: Int? {
        guard let lyrics = player.currentLyrics, lyrics.isSynced else { return nil }
        let now = currentSyncedTime
        var matchedIdx: Int?
        for (idx, line) in lyrics.lines.enumerated() {
            if let t = line.timeSeconds, t <= now {
                matchedIdx = idx
            } else {
                break
            }
        }
        return matchedIdx
    }

    private var activeLineID: Int? {
        guard let idx = activeLineIndex,
              let lines = player.currentLyrics?.lines,
              lines.indices.contains(idx) else { return nil }
        return lines[idx].id
    }

    var body: some View {
        Group {
            if player.isLoadingLyrics {
                VStack(spacing: 14) {
                    ProgressView()
                        .tint(.white)
                        .scaleEffect(1.1)
                    Text("Menyinkronkan lirik karaoke...")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(AuralysTheme.textSecondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let lyrics = player.currentLyrics, !lyrics.lines.isEmpty {
                VStack(spacing: 0) {
                    // Auvalys Lyrics Toolbar: Source + Auto-Translate + Create Story Poster
                    lyricsToolbar(lyrics: lyrics)
                        .padding(.horizontal, 20)
                        .padding(.bottom, 6)

                    ScrollViewReader { proxy in
                        ScrollView(showsIndicators: false) {
                            LazyVStack(alignment: .leading, spacing: 22) {
                                ForEach(Array(lyrics.lines.enumerated()), id: \.element.id) { idx, line in
                                    let isActive = lyrics.isSynced ? (idx == activeLineIndex) : true
                                    let isPast = lyrics.isSynced && (activeLineIndex.map { idx < $0 } ?? false)
                                    let nextLineTime = (idx + 1 < lyrics.lines.count) ? lyrics.lines[idx + 1].timeSeconds : nil

                                    Button {
                                        if let seekTime = line.timeSeconds {
                                            Haptics.light()
                                            player.seek(
                                                to: max(0, seekTime - player.lyricsTimingOffsetSeconds),
                                                forceResume: true
                                            )
                                        }
                                    } label: {
                                        VStack(alignment: .leading, spacing: 6) {
                                            if isActive && lyrics.isSynced {
                                                wordByWordKaraokeText(
                                                    text: line.text,
                                                    lineStart: line.timeSeconds ?? 0,
                                                    lineEnd: nextLineTime ?? ((line.timeSeconds ?? 0) + 4.2)
                                                )
                                            } else {
                                                Text(line.text)
                                                    .font(.system(
                                                        size: isActive ? 25 : 21,
                                                        weight: isActive ? .bold : .semibold,
                                                        design: .rounded
                                                    ))
                                                    .foregroundStyle(
                                                        isActive
                                                            ? Color.white
                                                            : (isPast ? Color.white.opacity(0.30) : Color.white.opacity(0.46))
                                                    )
                                            }

                                            if translationLanguage != .off,
                                               let translated = translations[line.id] {
                                                Text(translated)
                                                    .font(.system(size: isActive ? 15.5 : 13.5, weight: .medium, design: .rounded))
                                                    .foregroundStyle(
                                                        isActive
                                                            ? AuralysTheme.accentCyan.opacity(0.95)
                                                            : Color.white.opacity(0.38)
                                                    )
                                                    .transition(.opacity)
                                            }
                                        }
                                        .multilineTextAlignment(.leading)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .scaleEffect(isActive ? 1.0 : 0.96, anchor: .leading)
                                        .blur(radius: (lyrics.isSynced && !isActive && !isPast) ? 0.5 : 0)
                                        .animation(AuralysTheme.lyricSpring, value: activeLineID)
                                    }
                                    .buttonStyle(.plain)
                                    .id(line.id)
                                }
                            }
                            .padding(.horizontal, 24)
                            .padding(.vertical, 34)
                        }
                        .mask(
                            LinearGradient(
                                stops: [
                                    .init(color: .clear, location: 0.0),
                                    .init(color: .black, location: 0.08),
                                    .init(color: .black, location: 0.88),
                                    .init(color: .clear, location: 1.0)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .onChange(of: activeLineID) { _, newID in
                            guard let newID else { return }
                            withAnimation(.easeInOut(duration: 0.36)) {
                                proxy.scrollTo(newID, anchor: .center)
                            }
                        }
                    }
                }
                .task(id: "\(player.currentTrack?.id ?? "")_\(translationLanguage.rawValue)") {
                    await refreshTranslations(lyrics: lyrics)
                }
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "quote.bubble")
                        .font(.system(size: 38, weight: .light))
                        .foregroundStyle(AuralysTheme.textTertiary)
                    Text("Lirik belum tersedia untuk lagu ini")
                        .font(.headline)
                        .foregroundStyle(AuralysTheme.textPrimary)
                    Text("Lagu instrumental, remix, atau rilis terbaru mungkin belum memiliki lirik sinkron.")
                        .font(.subheadline)
                        .foregroundStyle(AuralysTheme.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 36)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    // MARK: - Word-by-Word Karaoke Highlight Renderer

    private func wordByWordKaraokeText(text: String, lineStart: Double, lineEnd: Double) -> Text {
        let words = text.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        guard words.count > 1 else {
            return Text(text)
                .font(.system(size: 26, weight: .bold, design: .rounded))
                .foregroundColor(.white)
        }

        let span = max(0.8, min(8.0, lineEnd - lineStart))
        let elapsed = max(0, currentSyncedTime - lineStart)
        let progress = min(1.0, elapsed / span)
        let totalChars = max(1, words.reduce(0) { $0 + $1.count + 1 })

        var charOffset = 0
        var combined = Text("")
        for (idx, word) in words.enumerated() {
            let wordStartFrac = Double(charOffset) / Double(totalChars)
            charOffset += word.count + 1
            let wordMidFrac = Double(charOffset - word.count / 2) / Double(totalChars)

            let color: Color
            if progress >= wordMidFrac {
                color = .white
            } else if progress >= wordStartFrac {
                color = AuralysTheme.accentCyan
            } else {
                color = Color.white.opacity(0.45)
            }

            let suffix = (idx < words.count - 1) ? " " : ""
            combined = combined + Text(word + suffix)
                .font(.system(size: 26, weight: .bold, design: .rounded))
                .foregroundColor(color)
        }
        return combined
    }

    // MARK: - Toolbar (Auto-Translate + Story Poster)

    private func lyricsToolbar(lyrics: TrackLyrics) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                HStack(spacing: 5) {
                    Image(systemName: lyrics.isSynced ? "sparkles" : "text.quote")
                        .font(.caption2.weight(.bold))
                    Text(lyrics.isSynced ? "Karaoke Per-Kata" : lyrics.source)
                        .font(.caption2.weight(.bold))
                }
                .foregroundStyle(AuralysTheme.accentCyan)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .liquidGlass(.capsule)

                // Cycle Auto-Translate: Asli -> Indonesia -> English
                Button {
                    Haptics.selection()
                    let all = LyricsTranslationLanguage.allCases
                    if let idx = all.firstIndex(of: translationLanguage) {
                        translationLanguage = all[(idx + 1) % all.count]
                    }
                } label: {
                    HStack(spacing: 5) {
                        if isTranslating {
                            ProgressView()
                                .scaleEffect(0.62)
                                .tint(.white)
                        } else {
                            Image(systemName: "translate")
                                .font(.caption2.weight(.bold))
                        }
                        Text(translationLanguage == .off ? "Terjemahkan" : "Terjemahan: \(translationLanguage.rawValue)")
                            .font(.caption2.weight(.semibold))
                    }
                    .foregroundStyle(translationLanguage == .off ? .white : .black)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(
                        translationLanguage == .off ? Color.white.opacity(0.12) : AuralysTheme.accentCyan,
                        in: Capsule()
                    )
                }
                .buttonStyle(.plain)

                // Create Aesthetic Lyric Story Card
                Button {
                    Haptics.medium()
                    onOpenStoryCard()
                } label: {
                    Label("Poster Story", systemImage: "square.and.arrow.up")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .liquidGlass(.capsule)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func refreshTranslations(lyrics: TrackLyrics) async {
        translations = [:]
        guard translationLanguage != .off, let trackID = player.currentTrack?.id else {
            return
        }
        isTranslating = true
        defer { isTranslating = false }
        let fetched = await LyricsTranslationService.shared.translate(
            trackID: trackID,
            lines: lyrics.lines,
            targetLanguage: translationLanguage
        )
        if !Task.isCancelled && player.currentTrack?.id == trackID {
            translations = fetched
        }
    }
}
