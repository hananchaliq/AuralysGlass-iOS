import Foundation

/// Pure LRC parser & strict anti-hallucination validator supporting `[mm:ss.xx]`,
/// `[mm:ss.xxx]`, multi-timestamp lines, and safe slowed/sped-up proportional scaling.
/// NEVER synthesizes fake timestamps for plain unsynced lyrics.
enum LRCParser {
    private static let instrumentalRegexes: [NSRegularExpression] = [
        #"\binstrumental\b"#,
        #"\bkaraoke\b"#,
        #"\bno\s+vocals?\b"#,
        #"\bwithout\s+vocals?\b"#,
        #"\bbacking\s+track\b"#,
        #"\bminus\s+one\b"#,
        #"\btype\s+beat\b"#,
        #"\bbeat\s+only\b"#,
        #"\bofficial\s+beat\b"#
    ].compactMap { try? NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }

    private static let speedModRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"\b(slowed|super\s*slowed|ultra\s*slowed|sped\s*up|speed\s*up|nightcore|daycore|8d|reverb)\b"#,
        options: [.caseInsensitive]
    )

    static func isInstrumentalTrackTitle(_ rawTitle: String) -> Bool {
        let range = NSRange(rawTitle.startIndex..., in: rawTitle)
        return instrumentalRegexes.contains { $0.firstMatch(in: rawTitle, range: range) != nil }
    }

    static func isSpeedModifiedTrackTitle(_ rawTitle: String) -> Bool {
        guard let regex = speedModRegex else { return false }
        let range = NSRange(rawTitle.startIndex..., in: rawTitle)
        return regex.firstMatch(in: rawTitle, range: range) != nil
    }

    static func parse(_ rawLRC: String) -> [LyricLine] {
        let pattern = #"\[(\d{1,2}):(\d{2})(?:\.(\d{1,3}))?\]"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return []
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
        guard abs(ratio - 1.0) >= 0.10, ratio >= 0.62, ratio <= 1.55 else { return lines }
        return lines.map { line in
            LyricLine(
                id: line.id,
                timeSeconds: line.timeSeconds.map { ($0 * ratio * 100).rounded() / 100 },
                text: line.text
            )
        }
    }

    static func cleanTrackTitle(_ title: String) -> String {
        let patterns = [
            #"\s*\((?:Official|Lyrics?|Audio|Music Video|HD|4K|Visualizer|Remastered|Live|Slowed|Super Slowed|Ultra Slowed|Sped Up|Speed Up|Reverb|Instrumental|Nightcore|8D|Remix|Edit|TikTok|Explicit|Clean)[^)]*\)"#,
            #"\s*\[(?:Official|Lyrics?|Audio|Music Video|HD|4K|Visualizer|Slowed|Super Slowed|Ultra Slowed|Sped Up|Speed Up|Reverb|Instrumental|Remix|Edit|Explicit|Clean)[^\]]*\]"#,
            #"\s*\(feat\.[^)]*\)"#,
            #"\s*(?:ft\.|feat\.)\s+.*$"#,
            #"\s*[-–|]\s*(?:slowed|super slowed|ultra slowed|sped up|speed up|reverb|nightcore|instrumental|official|lyric|audio).*$"#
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

    static func cleanArtist(_ raw: String) -> String {
        raw
            .replacingOccurrences(of: " - Topic", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "VEVO", with: "", options: .caseInsensitive)
            .components(separatedBy: CharacterSet(charactersIn: ",&•×"))
            .first?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func normalizeForCompare(_ text: String) -> String {
        text
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .replacingOccurrences(of: #"[^\p{L}\p{N}\s]"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func computeTextSimilarity(_ a: String, _ b: String) -> Double {
        let normA = normalizeForCompare(a)
        let normB = normalizeForCompare(b)
        guard !normA.isEmpty, !normB.isEmpty else { return 0 }
        if normA == normB { return 1.0 }
        if normA.contains(normB) || normB.contains(normA) {
            let shorter = Double(min(normA.count, normB.count))
            let longer = Double(max(normA.count, normB.count))
            if shorter >= 3 && (shorter / longer) >= 0.55 { return 0.88 }
        }
        let tokensA = Set(normA.split(separator: " ").map(String.init))
        let tokensB = Set(normB.split(separator: " ").map(String.init))
        guard !tokensA.isEmpty, !tokensB.isEmpty else { return 0 }
        let overlap = Double(tokensA.intersection(tokensB).count)
        return (2.0 * overlap) / Double(tokensA.count + tokensB.count)
    }

    static func evaluateCandidate(
        rawTitle: String,
        rawArtist: String,
        trackDuration: Double,
        candidateTitle: String?,
        candidateArtist: String?,
        candidateDuration: Double?,
        candidateInstrumental: Bool?,
        syncedLyrics: String?
    ) -> (valid: Bool, score: Double) {
        if isInstrumentalTrackTitle(rawTitle) { return (false, 0) }
        if candidateInstrumental == true { return (false, 0) }
        guard let synced = syncedLyrics?.trimmingCharacters(in: .whitespacesAndNewlines),
              !synced.isEmpty else { return (false, 0) }

        let parsed = parse(synced)
        guard parsed.count >= 4 else { return (false, 0) }

        let cleanTitle = cleanTrackTitle(rawTitle).isEmpty ? rawTitle : cleanTrackTitle(rawTitle)
        let cleanedArtist = cleanArtist(rawArtist)
        let candTitle = cleanTrackTitle(candidateTitle ?? "")
        let candArtist = cleanArtist(candidateArtist ?? "")

        let isSpeedMod = isSpeedModifiedTrackTitle(rawTitle)
        let titleSim = computeTextSimilarity(cleanTitle, candTitle)
        let minTitleSim = isSpeedMod ? 0.72 : 0.62
        guard titleSim >= minTitleSim else { return (false, 0) }

        let normRawTitle = normalizeForCompare(rawTitle)
        let normCandArtist = normalizeForCompare(candArtist)
        let artistSim = computeTextSimilarity(cleanedArtist, candArtist)
        let artistMentioned = normCandArtist.count >= 3 &&
            (normRawTitle.contains(normCandArtist) || normalizeForCompare(rawArtist).contains(normCandArtist))
        guard artistSim >= 0.50 || artistMentioned else { return (false, 0) }

        var durationScore = 0.5
        if trackDuration > 15, let candDur = candidateDuration, candDur > 15 {
            if isSpeedMod {
                let ratio = trackDuration / candDur
                guard ratio >= 0.62 && ratio <= 1.55 else { return (false, 0) }
                durationScore = max(0.2, 1.0 - abs(ratio - 1.0) * 0.9)
            } else {
                let diff = abs(candDur - trackDuration)
                guard diff <= 14.0 else { return (false, 0) }
                durationScore = max(0.2, 1.0 - diff / 16.0)
            }
        } else if titleSim < 0.85 || artistSim < 0.65 {
            return (false, 0)
        }

        let score = titleSim * 0.5 + max(artistSim, artistMentioned ? 0.78 : 0) * 0.3 + durationScore * 0.2
        return (true, score)
    }
}

actor LyricsService {
    static let shared = LyricsService()

    private static let maxCacheEntries = 120
    private var cache: [String: TrackLyrics] = [:]
    private var cacheOrder: [String] = []

    private init() {}

    func fetchLyrics(for track: Track, session: YTMusicSession?) async -> TrackLyrics? {
        if LRCParser.isInstrumentalTrackTitle(track.title) {
            return nil
        }

        let canCache = track.durationSeconds > 15
        if canCache, let cached = cache[track.id] {
            touchCacheKey(track.id)
            return cached
        }

        // Strict verified synced lyrics only — NEVER show mismatched or unsynced fake-timed lyrics
        if let lrclib = await fetchFromLRCLIB(track: track) {
            if canCache { storeInCache(lrclib, forKey: track.id) }
            return lrclib
        }

        return nil
    }

    private func touchCacheKey(_ key: String) {
        if let idx = cacheOrder.firstIndex(of: key) {
            cacheOrder.remove(at: idx)
            cacheOrder.append(key)
        }
    }

    private func storeInCache(_ lyrics: TrackLyrics, forKey key: String) {
        if let idx = cacheOrder.firstIndex(of: key) {
            cacheOrder.remove(at: idx)
        }
        cache[key] = lyrics
        cacheOrder.append(key)
        while cacheOrder.count > Self.maxCacheEntries {
            let oldest = cacheOrder.removeFirst()
            cache.removeValue(forKey: oldest)
        }
    }

    private func fetchFromLRCLIB(track: Track) async -> TrackLyrics? {
        let cleanTitle = LRCParser.cleanTrackTitle(track.title)
        let effectiveTitle = cleanTitle.isEmpty ? track.title : cleanTitle
        let primaryArtist = LRCParser.cleanArtist(track.artist)

        // 1. Direct /api/get for unmodified tracks
        if !primaryArtist.isEmpty && !LRCParser.isSpeedModifiedTrackTitle(track.title) {
            var components = URLComponents(string: "https://lrclib.net/api/get")
            var queryItems = [
                URLQueryItem(name: "track_name", value: effectiveTitle),
                URLQueryItem(name: "artist_name", value: primaryArtist)
            ]
            if track.durationSeconds > 15 {
                queryItems.append(URLQueryItem(name: "duration", value: String(Int(track.durationSeconds.rounded()))))
            }
            components?.queryItems = queryItems

            if let url = components?.url, let payload = await fetchLRCLIBPayload(url: url) {
                let eval = LRCParser.evaluateCandidate(
                    rawTitle: track.title,
                    rawArtist: track.artist,
                    trackDuration: track.durationSeconds,
                    candidateTitle: payload.trackName ?? effectiveTitle,
                    candidateArtist: payload.artistName ?? primaryArtist,
                    candidateDuration: payload.duration,
                    candidateInstrumental: payload.instrumental,
                    syncedLyrics: payload.syncedLyrics
                )
                if eval.valid, let synced = payload.syncedLyrics {
                    let parsed = LRCParser.scaleSyncedLines(
                        LRCParser.parse(synced),
                        lrcDuration: payload.duration,
                        trackDuration: track.durationSeconds
                    )
                    if parsed.count >= 4 {
                        return TrackLyrics(lines: parsed, isSynced: true, source: "LRCLIB Synced")
                    }
                }
            }
        }

        // 2. Search LRCLIB and strictly evaluate every candidate
        var bestMatch: (payload: LRCLIBPayload, score: Double)?
        let queries = Array(Set(["\(effectiveTitle) \(primaryArtist)".trimmingCharacters(in: .whitespaces), effectiveTitle]))
            .filter { $0.count >= 2 }

        for query in queries {
            var searchComp = URLComponents(string: "https://lrclib.net/api/search")
            searchComp?.queryItems = [URLQueryItem(name: "q", value: query)]
            guard let searchURL = searchComp?.url else { continue }
            var req = URLRequest(url: searchURL)
            req.setValue("AuroraMusic/1.4.0 (iOS)", forHTTPHeaderField: "User-Agent")
            req.timeoutInterval = 10

            guard let (data, response) = try? await URLSession.shared.data(for: req),
                  let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode),
                  let list = try? JSONDecoder().decode([LRCLIBPayload].self, from: data) else {
                continue
            }

            for item in list {
                let eval = LRCParser.evaluateCandidate(
                    rawTitle: track.title,
                    rawArtist: track.artist,
                    trackDuration: track.durationSeconds,
                    candidateTitle: item.trackName,
                    candidateArtist: item.artistName,
                    candidateDuration: item.duration,
                    candidateInstrumental: item.instrumental,
                    syncedLyrics: item.syncedLyrics
                )
                if eval.valid {
                    if bestMatch == nil || eval.score > (bestMatch?.score ?? 0) {
                        bestMatch = (item, eval.score)
                    }
                }
            }
            if let best = bestMatch, best.score >= 0.84 { break }
        }

        if let best = bestMatch, let synced = best.payload.syncedLyrics {
            let parsed = LRCParser.scaleSyncedLines(
                LRCParser.parse(synced),
                lrcDuration: best.payload.duration,
                trackDuration: track.durationSeconds
            )
            if parsed.count >= 4 {
                return TrackLyrics(lines: parsed, isSynced: true, source: "LRCLIB Synced")
            }
        }

        return nil
    }

    private func fetchLRCLIBPayload(url: URL) async -> LRCLIBPayload? {
        var req = URLRequest(url: url)
        req.setValue("AuroraMusic/1.4.0 (iOS)", forHTTPHeaderField: "User-Agent")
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
    let trackName: String?
    let artistName: String?
    let instrumental: Bool?
    let syncedLyrics: String?
    let plainLyrics: String?
    let duration: Double?
}
