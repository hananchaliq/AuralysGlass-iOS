import SwiftUI

/// Apple Music-grade Synced Karaoke Lyrics with rock-solid auto-scroll, manual-scroll pause + "Ikuti lirik" pill,
/// 1-Tap Auto-Translation (`Asli` / `ID` / `EN`), and clean matte typography (zero alay neon glow).
struct SyncedLyricsView: View {
    let onOpenStoryCard: () -> Void

    @Environment(AudioPlayerEngine.self) private var player

    @State private var translationLanguage: LyricsTranslationLanguage = .off
    @State private var translations: [Int: String] = [:]
    @State private var isTranslating = false
    @State private var userScrollPaused = false
    @State private var resumeScrollTask: Task<Void, Never>?

    private var currentSyncedTime: Double {
        player.currentTime + 0.16 + player.lyricsTimingOffsetSeconds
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
                    Text("Mencari lirik lagu...")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(AuralysTheme.textSecondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let lyrics = player.currentLyrics, !lyrics.lines.isEmpty {
                VStack(spacing: 0) {
                    lyricsToolbar(lyrics: lyrics)
                        .padding(.horizontal, 20)
                        .padding(.bottom, 6)

                    if lyrics.isSynced {
                        syncedLyricsScroller(lyrics: lyrics)
                    } else {
                        plainLyricsScroller(lyrics: lyrics)
                    }
                }
                .task(id: "\(player.currentTrack?.id ?? "")_\(translationLanguage.rawValue)") {
                    await refreshTranslations(lyrics: lyrics)
                }
                .onDisappear {
                    resumeScrollTask?.cancel()
                }
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "quote.bubble")
                        .font(.system(size: 38, weight: .light))
                        .foregroundStyle(AuralysTheme.textTertiary)
                    Text("Lirik belum tersedia")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(AuralysTheme.textPrimary)
                    Text("Lirik untuk lagu ini belum ditemukan atau lagu bersifat instrumental.")
                        .font(.subheadline)
                        .foregroundStyle(AuralysTheme.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 36)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    @ViewBuilder
    private func syncedLyricsScroller(lyrics: TrackLyrics) -> some View {
        ScrollViewReader { proxy in
            ZStack(alignment: .bottomTrailing) {
                ScrollView(showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 22) {
                        ForEach(Array(lyrics.lines.enumerated()), id: \.element.id) { idx, line in
                            let isActive = idx == activeLineIndex
                            let isPast = activeLineIndex.map { idx < $0 } ?? false
                            let nextLineTime = (idx + 1 < lyrics.lines.count) ? lyrics.lines[idx + 1].timeSeconds : nil

                            Button {
                                if let seekTime = line.timeSeconds {
                                    Haptics.light()
                                    userScrollPaused = false
                                    player.seek(
                                        to: max(0, seekTime - player.lyricsTimingOffsetSeconds),
                                        forceResume: true
                                    )
                                }
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    if isActive {
                                        wordByWordKaraokeText(
                                            text: line.text,
                                            lineStart: line.timeSeconds ?? 0,
                                            lineEnd: nextLineTime ?? ((line.timeSeconds ?? 0) + 4.2)
                                        )
                                    } else {
                                        Text(line.text)
                                            .font(.system(
                                                size: 21,
                                                weight: .semibold,
                                                design: .default
                                            ))
                                            .tracking(-0.35)
                                            .foregroundStyle(
                                                isPast ? Color.white.opacity(0.28) : Color.white.opacity(0.46)
                                            )
                                    }

                                    if translationLanguage != .off,
                                       let translated = translations[line.id] {
                                        Text(translated)
                                            .font(.system(size: isActive ? 15 : 13.5, weight: .medium, design: .default))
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
                                .blur(radius: (!isActive && !isPast) ? 0.45 : 0)
                                .animation(AuralysTheme.lyricSpring, value: activeLineID)
                            }
                            .buttonStyle(.plain)
                            .id(line.id)
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 48)
                }
                .simultaneousGesture(
                    DragGesture(minimumDistance: 8).onChanged { _ in
                        pauseAutoScrollTemporarily()
                    }
                )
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
                .onAppear {
                    if let id = activeLineID {
                        proxy.scrollTo(id, anchor: .center)
                    }
                }
                .onChange(of: activeLineID) { _, newID in
                    guard let newID, !userScrollPaused else { return }
                    withAnimation(.easeInOut(duration: 0.34)) {
                        proxy.scrollTo(newID, anchor: .center)
                    }
                }
                .onChange(of: player.currentTrack?.id) { _, _ in
                    userScrollPaused = false
                    resumeScrollTask?.cancel()
                }

                if userScrollPaused, let id = activeLineID {
                    Button {
                        Haptics.light()
                        userScrollPaused = false
                        resumeScrollTask?.cancel()
                        withAnimation(.easeInOut(duration: 0.32)) {
                            proxy.scrollTo(id, anchor: .center)
                        }
                    } label: {
                        Text("Ikuti lirik")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(Color.white, in: Capsule())
                            .shadow(color: .black.opacity(0.42), radius: 10, y: 4)
                    }
                    .buttonStyle(TactileBounceButtonStyle())
                    .padding(.trailing, 20)
                    .padding(.bottom, 16)
                    .transition(.scale.combined(with: .opacity))
                }
            }
        }
    }

    @ViewBuilder
    private func plainLyricsScroller(lyrics: TrackLyrics) -> some View {
        ScrollView(showsIndicators: false) {
            LazyVStack(alignment: .leading, spacing: 16) {
                ForEach(lyrics.lines) { line in
                    VStack(alignment: .leading, spacing: 5) {
                        Text(line.text)
                            .font(.system(size: 20, weight: .semibold, design: .default))
                            .tracking(-0.25)
                            .foregroundStyle(.white.opacity(0.88))

                        if translationLanguage != .off,
                           let translated = translations[line.id] {
                            Text(translated)
                                .font(.system(size: 14, weight: .medium, design: .default))
                                .foregroundStyle(AuralysTheme.accentCyan.opacity(0.88))
                                .transition(.opacity)
                        }
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                Text("Lirik teks tanpa sinkronisasi waktu • Sumber: \(lyrics.source)")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(AuralysTheme.textTertiary)
                    .padding(.top, 12)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 32)
        }
        .mask(
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.0),
                    .init(color: .black, location: 0.06),
                    .init(color: .black, location: 0.90),
                    .init(color: .clear, location: 1.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        )
    }

    private func pauseAutoScrollTemporarily() {
        userScrollPaused = true
        resumeScrollTask?.cancel()
        resumeScrollTask = Task {
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            if !Task.isCancelled {
                userScrollPaused = false
            }
        }
    }

    // MARK: - Apple Music Matte Word-by-Word Karaoke Highlight

    private func wordByWordKaraokeText(text: String, lineStart: Double, lineEnd: Double) -> Text {
        let words = text.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        guard words.count > 1 else {
            return Text(text)
                .font(.system(size: 26, weight: .bold, design: .default))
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
                color = Color.white.opacity(0.86)
            } else {
                color = Color.white.opacity(0.38)
            }

            let suffix = (idx < words.count - 1) ? " " : ""
            combined = combined + Text(word + suffix)
                .font(.system(size: 26, weight: .bold, design: .default))
                .foregroundColor(color)
        }
        return combined
    }

    // MARK: - Toolbar

    private func lyricsToolbar(lyrics: TrackLyrics) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                HStack(spacing: 5) {
                    Image(systemName: lyrics.isSynced ? "sparkles" : "text.quote")
                        .font(.caption2.weight(.bold))
                    Text(lyrics.isSynced ? "Lirik Sinkron" : lyrics.source)
                        .font(.caption2.weight(.bold))
                }
                .foregroundStyle(lyrics.isSynced ? AuralysTheme.accentCyan : .white.opacity(0.88))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .liquidGlass(.capsule)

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
                        translationLanguage == .off ? Color.white.opacity(0.12) : Color.white,
                        in: Capsule()
                    )
                }
                .buttonStyle(.plain)

                Button {
                    Haptics.medium()
                    onOpenStoryCard()
                } label: {
                    Label("Poster 3D", systemImage: "square.and.arrow.up")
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
