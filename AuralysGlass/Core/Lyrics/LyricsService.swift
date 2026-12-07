import Foundation

/// Pure LRC parser supporting `[mm:ss.xx]`, `[mm:ss.xxx]`, and multi-timestamp lines.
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

    static func plainLines(from rawText: String) -> [LyricLine] {
        rawText
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .enumerated()
            .map { idx, line in
                LyricLine(id: idx, timeSeconds: nil, text: line)
            }
    }

    static func cleanTrackTitle(_ title: String) -> String {
        let patterns = [
            #"\s*\((?:Official|Lyrics?|Audio|Music Video|HD|4K|Visualizer|Remastered|Live)[^)]*\)"#,
            #"\s*\[(?:Official|Lyrics?|Audio|Music Video|HD|4K|Visualizer)[^\]]*\]"#,
            #"\s*\(feat\.[^)]*\)"#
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
        if let cached = cache[track.id] {
            return cached
        }

        // 1. Try LRCLIB exact get for synced karaoke lyrics
        if let lrclib = await fetchFromLRCLIB(track: track) {
            cache[track.id] = lrclib
            return lrclib
        }

        // 2. Fallback to YouTube Music native lyrics browseId
        do {
            let nextInfo = try await YTMusicClient.shared.fetchNextInfo(
                videoId: track.id,
                playlistId: track.playlistId,
                session: session
            )
            if let browseId = nextInfo.lyricsBrowseId,
               let plain = try await YTMusicClient.shared.fetchYTMusicPlainLyrics(browseId: browseId, session: session) {
                let lines = LRCParser.plainLines(from: plain)
                if !lines.isEmpty {
                    let result = TrackLyrics(lines: lines, isSynced: false, source: "YouTube Music")
                    cache[track.id] = result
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
        let primaryArtist = track.artist.components(separatedBy: ",").first?.trimmingCharacters(in: .whitespaces) ?? track.artist

        var components = URLComponents(string: "https://lrclib.net/api/get")
        var queryItems = [
            URLQueryItem(name: "track_name", value: cleanTitle),
            URLQueryItem(name: "artist_name", value: primaryArtist)
        ]
        if let album = track.album, !album.isEmpty {
            queryItems.append(URLQueryItem(name: "album_name", value: album))
        }
        if track.durationSeconds > 10 {
            queryItems.append(URLQueryItem(name: "duration", value: String(Int(track.durationSeconds))))
        }
        components?.queryItems = queryItems

        if let url = components?.url, let parsed = await decodeLRCLIBRecord(url: url) {
            return parsed
        }

        // Secondary fuzzy search on LRCLIB
        var searchComp = URLComponents(string: "https://lrclib.net/api/search")
        searchComp?.queryItems = [
            URLQueryItem(name: "q", value: "\(cleanTitle) \(primaryArtist)")
        ]
        guard let searchURL = searchComp?.url else { return nil }
        var req = URLRequest(url: searchURL)
        req.setValue("AuralysGlass/1.0 (iOS)", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 10

        guard let (data, response) = try? await URLSession.shared.data(for: req),
              let http = response as? HTTPURLResponse,
              (200...299).contains(http.statusCode),
              let list = try? JSONDecoder().decode([LRCLIBPayload].self, from: data) else {
            return nil
        }

        if let syncedMatch = list.first(where: { !($0.syncedLyrics ?? "").isEmpty }) {
            let lines = LRCParser.parse(syncedMatch.syncedLyrics ?? "")
            if !lines.isEmpty {
                return TrackLyrics(lines: lines, isSynced: true, source: "LRCLIB Synced")
            }
        }
        if let plainMatch = list.first(where: { !($0.plainLyrics ?? "").isEmpty }) {
            let lines = LRCParser.plainLines(from: plainMatch.plainLyrics ?? "")
            if !lines.isEmpty {
                return TrackLyrics(lines: lines, isSynced: false, source: "LRCLIB")
            }
        }

        return nil
    }

    private func decodeLRCLIBRecord(url: URL) async -> TrackLyrics? {
        var req = URLRequest(url: url)
        req.setValue("AuralysGlass/1.0 (iOS)", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 10

        guard let (data, response) = try? await URLSession.shared.data(for: req),
              let http = response as? HTTPURLResponse,
              (200...299).contains(http.statusCode),
              let payload = try? JSONDecoder().decode(LRCLIBPayload.self, from: data) else {
            return nil
        }

        if let synced = payload.syncedLyrics, !synced.isEmpty {
            let lines = LRCParser.parse(synced)
            if !lines.isEmpty {
                return TrackLyrics(lines: lines, isSynced: true, source: "LRCLIB Synced")
            }
        }
        if let plain = payload.plainLyrics, !plain.isEmpty {
            let lines = LRCParser.plainLines(from: plain)
            if !lines.isEmpty {
                return TrackLyrics(lines: lines, isSynced: false, source: "LRCLIB")
            }
        }
        return nil
    }
}

private struct LRCLIBPayload: Decodable {
    let syncedLyrics: String?
    let plainLyrics: String?
}
