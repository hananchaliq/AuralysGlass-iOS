import Foundation

/// Pure LRC parser supporting `[mm:ss.xx]`, `[mm:ss.xxx]`, multi-timestamp lines,
/// slowed/sped-up proportional scaling, and automatic sync estimation for plain lyrics.
enum LRCParser {
    static func parse(_ rawLRC: String) -> [LyricLine] {
        let pattern = #"\[(\d{1,2}):(\d{2})(?:\.(\d{1,3}))?\]"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return plainLines(from: rawLRC)
        }

        var entries: [(time: Double, text: String)] = []

        for rawLine in rawLRC.components(separatedBy: .newlines) {
            let nsLine = rawLine as NSString
            let fullRange = NSRange(location: 0, length: nsLine.length)
            let matches = regex.matches(in: rawLine, range: fullRange)
            guard !matches.isEmpty else { continue }

            let lastEnd = matches.last?.range.upperBound ?? 0
            let lyricText = nsLine.substring(from: lastEnd).trimmingCharacters(in: .whitespacesAndNewlines)

            for match in matches {
                guard match.numberOfRanges >= 3 else { continue }
                let minStr = nsLine.substring(with: match.range(at: 1))
                let secStr = nsLine.substring(with: match.range(at: 2))
                var fracSeconds: Double = 0

                if match.numberOfRanges >= 4, match.range(at: 3).location != NSNotFound {
                    let fracStr = nsLine.substring(with: match.range(at: 3))
                    if let val = Double(fracStr) {
                        switch fracStr.count {
                        case 1: fracSeconds = val / 10.0
                        case 2: fracSeconds = val / 100.0
                        default: fracSeconds = val / 1000.0
                        }
                    }
                }

                if let mins = Double(minStr), let secs = Double(secStr) {
                    let total = mins * 60.0 + secs + fracSeconds
                    entries.append((time: total, text: lyricText.isEmpty ? "•••" : lyricText))
                }
            }
        }

        entries.sort { $0.time < $1.time }
        return entries.enumerated().map { idx, item in
            LyricLine(id: idx, timeSeconds: item.time, text: item.text)
        }
    }

    static func scaleSyncedLines(
        _ lines: [LyricLine],
        lrcDuration: Double?,
        trackDuration: Double
    ) -> [LyricLine] {
        guard let refDur = lrcDuration, refDur > 20, trackDuration > 20 else { return lines }
        let ratio = trackDuration / refDur
        guard abs(ratio - 1.0) >= 0.08, ratio >= 0.55, ratio <= 1.85 else { return lines }
        return lines.map { line in
            LyricLine(
                id: line.id,
                timeSeconds: line.timeSeconds.map { ($0 * ratio * 100).rounded() / 100 },
                text: line.text
            )
        }
    }

    static func plainLines(from rawText: String, trackDuration: Double = 0) -> [LyricLine] {
        let filtered = rawText
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !filtered.isEmpty else { return [] }
        let effectiveDur = trackDuration > 15 ? trackDuration : max(120, Double(filtered.count) * 4.2)
        let startOffset = min(12.0, effectiveDur * 0.06)
        let endOffset = max(startOffset + 10.0, effectiveDur * 0.93)
        let span = endOffset - startOffset
        return filtered.enumerated().map { idx, line in
            let est = startOffset + (Double(idx) / Double(max(1, filtered.count))) * span
            return LyricLine(id: idx, timeSeconds: (est * 100).rounded() / 100, text: line)
        }
    }

    static func cleanTrackTitle(_ title: String) -> String {
        let patterns = [
            #"\s*\((?:Official|Lyrics?|Audio|Music Video|HD|4K|Visualizer|Remastered|Live|Slowed|Super Slowed|Ultra Slowed|Sped Up|Speed Up|Reverb|Instrumental|Nightcore|8D|Remix|Edit|TikTok)[^)]*\)"#,
            #"\s*\[(?:Official|Lyrics?|Audio|Music Video|HD|4K|Visualizer|Slowed|Super Slowed|Ultra Slowed|Sped Up|Reverb|Instrumental|Remix|Edit)[^\]]*\]"#,
            #"\s*\(feat\.[^)]*\)"#,
            #"\s*(?:ft\.|feat\.)\s+.*$"#,
            #"\s*[-–|]\s*(?:slowed|super slowed|ultra slowed|sped up|reverb|nightcore|instrumental).*$"#
        ]
        var cleaned = title
        for p in patterns {
            cleaned = cleaned.replacingOccurrences(
                of: p,
                with: "",
                options: [.regularExpression, .caseInsensitive]
            )
        }
        return cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

actor LyricsService {
    static let shared = LyricsService()

    private var cache: [String: TrackLyrics] = [:]

    private init() {}

    func fetchLyrics(for track: Track, session: YTMusicSession?) async -> TrackLyrics? {
        let canCache = track.durationSeconds > 15
        if canCache, let cached = cache[track.id] {
            return cached
        }

        // 1. Try LRCLIB (always preferring synced karaoke lyrics, with slowed/sped-up scaling)
        if let lrclib = await fetchFromLRCLIB(track: track) {
            if canCache { cache[track.id] = lrclib }
            return lrclib
        }

        // 2. Fallback to YouTube Music native lyrics browseId (auto-synced proportionally!)
        do {
            let nextInfo = try await YTMusicClient.shared.fetchNextInfo(
                videoId: track.id,
                playlistId: track.playlistId,
                session: session
            )
            if let browseId = nextInfo.lyricsBrowseId,
               let plain = try await YTMusicClient.shared.fetchYTMusicPlainLyrics(browseId: browseId, session: session) {
                let lines = LRCParser.plainLines(from: plain, trackDuration: track.durationSeconds)
                if !lines.isEmpty {
                    let result = TrackLyrics(lines: lines, isSynced: true, source: "YouTube Music • Sinkron Otomatis")
                    if canCache { cache[track.id] = result }
                    return result
                }
            }
        } catch {
            // Fall through gracefully
        }

        return nil
    }

    private func fetchFromLRCLIB(track: Track) async -> TrackLyrics? {
        let cleanTitle = LRCParser.cleanTrackTitle(track.title)
        let effectiveTitle = cleanTitle.isEmpty ? track.title : cleanTitle
        let primaryArtist = track.artist
            .replacingOccurrences(of: " - Topic", with: "", options: .caseInsensitive)
            .components(separatedBy: CharacterSet(charactersIn: ",&•"))
            .first?
            .trimmingCharacters(in: .whitespaces) ?? track.artist

        var fallbackPlain: TrackLyrics?

        var components = URLComponents(string: "https://lrclib.net/api/get")
        var queryItems = [
            URLQueryItem(name: "track_name", value: effectiveTitle),
            URLQueryItem(name: "artist_name", value: primaryArtist)
        ]
        if let album = track.album, !album.isEmpty {
            queryItems.append(URLQueryItem(name: "album_name", value: album))
        }
        if track.durationSeconds > 10 {
            queryItems.append(URLQueryItem(name: "duration", value: String(Int(track.durationSeconds))))
        }
        components?.queryItems = queryItems

        if let url = components?.url, let payload = await fetchLRCLIBPayload(url: url) {
            if let synced = payload.syncedLyrics, !synced.isEmpty {
                let parsed = LRCParser.scaleSyncedLines(
                    LRCParser.parse(synced),
                    lrcDuration: payload.duration,
                    trackDuration: track.durationSeconds
                )
                if !parsed.isEmpty {
                    return TrackLyrics(lines: parsed, isSynced: true, source: "LRCLIB Synced")
                }
            }
            if let plain = payload.plainLyrics, !plain.isEmpty {
                let lines = LRCParser.plainLines(from: plain, trackDuration: track.durationSeconds)
                if !lines.isEmpty {
                    fallbackPlain = TrackLyrics(lines: lines, isSynced: true, source: "LRCLIB • Sinkron Otomatis")
                }
            }
        }

        // Always check /api/search (artist+title, then title-only) for synced lyrics before accepting plain
        for query in ["\(effectiveTitle) \(primaryArtist)", effectiveTitle] {
            var searchComp = URLComponents(string: "https://lrclib.net/api/search")
            searchComp?.queryItems = [URLQueryItem(name: "q", value: query)]
            guard let searchURL = searchComp?.url else { continue }
            var req = URLRequest(url: searchURL)
            req.setValue("AuroraMusic/1.1.0 (iOS)", forHTTPHeaderField: "User-Agent")
            req.timeoutInterval = 10

            guard let (data, response) = try? await URLSession.shared.data(for: req),
                  let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode),
                  let list = try? JSONDecoder().decode([LRCLIBPayload].self, from: data) else {
                continue
            }

            let syncedList = list.filter { !($0.syncedLyrics ?? "").isEmpty }
            if let syncedMatch = syncedList.min(by: {
                abs(($0.duration ?? track.durationSeconds) - track.durationSeconds)
                    < abs(($1.duration ?? track.durationSeconds) - track.durationSeconds)
            }) {
                let parsed = LRCParser.scaleSyncedLines(
                    LRCParser.parse(syncedMatch.syncedLyrics ?? ""),
                    lrcDuration: syncedMatch.duration,
                    trackDuration: track.durationSeconds
                )
                if !parsed.isEmpty {
                    return TrackLyrics(lines: parsed, isSynced: true, source: "LRCLIB Synced")
                }
            }
            if fallbackPlain == nil,
               let plainMatch = list.first(where: { !($0.plainLyrics ?? "").isEmpty }) {
                let lines = LRCParser.plainLines(from: plainMatch.plainLyrics ?? "", trackDuration: track.durationSeconds)
                if !lines.isEmpty {
                    fallbackPlain = TrackLyrics(lines: lines, isSynced: true, source: "LRCLIB • Sinkron Otomatis")
                }
            }
        }

        return fallbackPlain
    }

    private func fetchLRCLIBPayload(url: URL) async -> LRCLIBPayload? {
        var req = URLRequest(url: url)
        req.setValue("AuroraMusic/1.1.0 (iOS)", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 10

        guard let (data, response) = try? await URLSession.shared.data(for: req),
              let http = response as? HTTPURLResponse,
              (200...299).contains(http.statusCode),
              let payload = try? JSONDecoder().decode(LRCLIBPayload.self, from: data) else {
            return nil
        }
        return payload
    }
}

private struct LRCLIBPayload: Decodable {
    let syncedLyrics: String?
    let plainLyrics: String?
    let duration: Double?
}
