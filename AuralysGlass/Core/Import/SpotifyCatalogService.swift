import Foundation

struct SpotifyCatalogTrack: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let artist: String
    let album: String?
    let durationSeconds: Double
    let artworkURL: URL?
    let isExplicit: Bool
    let isNativeSpotifyResult: Bool

    var formattedDuration: String {
        guard durationSeconds > 0 else { return "" }
        let total = Int(durationSeconds.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

struct SpotifySearchOutcome: Sendable {
    let tracks: [SpotifyCatalogTrack]
    let notice: String?
    let usedFallback: Bool
}

private struct CachedSpotifyYTMatch: Codable, Sendable {
    let videoId: String
    let title: String
    let artist: String
    let album: String?
    let durationSeconds: Double
    let thumbnailURLString: String?
    let cachedAt: Double
}

/// First-class keyless Spotify Dual-Source Catalog for Aurora Search:
/// 1) Supports direct Spotify share links (`open.spotify.com/track|album|playlist/...`)
/// 2) Searches Spotify's public web catalog using anonymous web/embed tokens (zero developer API key)
/// 3) Gracefully falls back to keyless public iTunes studio metadata if Spotify rate-limits anonymous tokens
/// 4) Resolves any tapped track to an exact ad-free YouTube Music audio stream & caches `spotifyId -> ytVideoId`.
actor SpotifyCatalogService {
    static let shared = SpotifyCatalogService()

    private static let mapDefaultsKey = "aurora_spotify_yt_match_cache_v1"
    private static let maxCachedMatches = 300

    private let urlSession: URLSession
    private var anonymousToken: String?
    private var tokenExpiresAt: Date = .distantPast
    private var ytMatchCache: [String: CachedSpotifyYTMatch]

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 8
        config.timeoutIntervalForResource = 12
        self.urlSession = URLSession(configuration: config)
        self.ytMatchCache = Self.loadMatchCache()
    }

    // MARK: - Search Public Catalog

    func searchTracks(query: String, limit: Int = 18) async -> SpotifySearchOutcome {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return SpotifySearchOutcome(tracks: [], notice: nil, usedFallback: false)
        }

        // Fast path: user pasted a direct Spotify track/playlist/album link into Search
        if SpotifyImportService.parseSpotifyTarget(from: trimmed) != nil {
            if let preview = try? await SpotifyImportService.shared.fetchSpotifyMetadata(from: trimmed),
               !preview.seeds.isEmpty {
                let mapped = preview.seeds.prefix(limit).enumerated().map { idx, seed in
                    SpotifyCatalogTrack(
                        id: "sp_embed_\(idx)_\(seed.title.lowercased())_\(seed.artist.lowercased())",
                        title: seed.title,
                        artist: seed.artist.isEmpty ? "Spotify" : seed.artist,
                        album: preview.title,
                        durationSeconds: 0,
                        artworkURL: nil,
                        isExplicit: false,
                        isNativeSpotifyResult: true
                    )
                }
                return SpotifySearchOutcome(
                    tracks: Array(mapped),
                    notice: "Menampilkan lagu dari tautan Spotify \"\(preview.title)\".",
                    usedFallback: false
                )
            }
        }

        // Tier 1: Spotify Public Web API via keyless anonymous token
        if let token = await acquireAnonymousSpotifyToken() {
            if let nativeTracks = await querySpotifyWebAPI(query: trimmed, limit: limit, token: token),
               !nativeTracks.isEmpty {
                return SpotifySearchOutcome(tracks: nativeTracks, notice: nil, usedFallback: false)
            }
        }

        // Tier 2: Resilient keyless studio catalog fallback (iTunes Search API) so search NEVER hangs or crashes
        if let fallbackTracks = await queryITunesPublicCatalog(query: trimmed, limit: limit),
           !fallbackTracks.isEmpty {
            return SpotifySearchOutcome(
                tracks: fallbackTracks,
                notice: "Spotify membatasi pencarian tanpa login — menampilkan katalog musik publik (audio tetap bebas iklan via YT Music).",
                usedFallback: true
            )
        }

        return SpotifySearchOutcome(
            tracks: [],
            notice: "Katalog Spotify sedang dibatasi sementara. Coba lagi sebentar atau pilih sumber YT Music.",
            usedFallback: true
        )
    }

    // MARK: - 1-Tap Play Resolution (`spotifyId -> ytVideoId` Cached)

    func cachedPlayableTrack(for spotifyId: String) -> Track? {
        guard let cached = ytMatchCache[spotifyId] else { return nil }
        return Track(
            id: cached.videoId,
            title: cached.title,
            artist: cached.artist,
            album: cached.album,
            durationSeconds: cached.durationSeconds,
            thumbnailURL: cached.thumbnailURLString.flatMap(URL.init(string:))
        )
    }

    func resolveToPlayableTrack(
        _ spTrack: SpotifyCatalogTrack,
        session: YTMusicSession?
    ) async -> Track? {
        if let cached = cachedPlayableTrack(for: spTrack.id) {
            return cached
        }

        let query = spTrack.artist.isEmpty ? spTrack.title : "\(spTrack.title) \(spTrack.artist)"
        guard let searchRes = try? await YTMusicClient.shared.search(
            query: query,
            filter: .songs,
            session: session
        ), !searchRes.tracks.isEmpty else {
            return nil
        }

        guard let best = Self.selectBestYouTubeMatch(for: spTrack, candidates: searchRes.tracks) else {
            return nil
        }

        let resolved = Track(
            id: best.id,
            title: best.title.isEmpty ? spTrack.title : best.title,
            artist: best.artist.isEmpty ? spTrack.artist : best.artist,
            album: best.album ?? spTrack.album,
            durationSeconds: best.durationSeconds > 0 ? best.durationSeconds : spTrack.durationSeconds,
            thumbnailURL: spTrack.artworkURL ?? best.thumbnailURL,
            browseId: best.browseId,
            playlistId: best.playlistId,
            isExplicit: best.isExplicit || spTrack.isExplicit,
            playCountEstimate: best.playCountEstimate
        )

        storeCachedMatch(spotifyId: spTrack.id, track: resolved)
        return resolved
    }

    // MARK: - Pure Testable Parsers & Scorer

    nonisolated static func parseSpotifySearchJSON(_ data: Data) -> [SpotifyCatalogTrack] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tracksNode = root["tracks"] as? [String: Any],
              let items = tracksNode["items"] as? [[String: Any]] else {
            return []
        }

        var results: [SpotifyCatalogTrack] = []
        for item in items {
            guard let id = item["id"] as? String, !id.isEmpty,
                  let title = item["name"] as? String, !title.isEmpty else {
                continue
            }
            let artists = (item["artists"] as? [[String: Any]])?
                .compactMap { $0["name"] as? String }
                .filter { !$0.isEmpty }
                .joined(separator: ", ") ?? "Spotify Artist"
            let albumDict = item["album"] as? [String: Any]
            let albumName = albumDict?["name"] as? String
            let images = albumDict?["images"] as? [[String: Any]] ?? []
            let artURLString = (images.first?["url"] as? String) ?? (images.last?["url"] as? String)
            let durationMs = (item["duration_ms"] as? NSNumber)?.doubleValue ?? 0
            let isExplicit = item["explicit"] as? Bool ?? false

            results.append(
                SpotifyCatalogTrack(
                    id: id,
                    title: title,
                    artist: artists,
                    album: albumName,
                    durationSeconds: durationMs > 0 ? durationMs / 1000.0 : 0,
                    artworkURL: artURLString.flatMap(URL.init(string:)),
                    isExplicit: isExplicit,
                    isNativeSpotifyResult: true
                )
            )
        }
        return results
    }

    nonisolated static func parseITunesFallbackJSON(_ data: Data) -> [SpotifyCatalogTrack] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = root["results"] as? [[String: Any]] else {
            return []
        }

        var results: [SpotifyCatalogTrack] = []
        var seen = Set<String>()
        for item in items {
            guard let trackIdNum = item["trackId"] as? NSNumber,
                  let title = item["trackName"] as? String, !title.isEmpty,
                  let artist = item["artistName"] as? String, !artist.isEmpty else {
                continue
            }
            let spKey = "cat_\(trackIdNum.int64Value)"
            guard seen.insert(spKey).inserted else { continue }
            let album = item["collectionName"] as? String
            let durMs = (item["trackTimeMillis"] as? NSNumber)?.doubleValue ?? 0
            let rawArt = item["artworkUrl100"] as? String
            let hiResArt = rawArt?.replacingOccurrences(of: "100x100bb", with: "600x600bb")
            let advisory = (item["trackExplicitness"] as? String)?.lowercased() == "explicit"

            results.append(
                SpotifyCatalogTrack(
                    id: spKey,
                    title: title,
                    artist: artist,
                    album: album,
                    durationSeconds: durMs > 0 ? durMs / 1000.0 : 0,
                    artworkURL: hiResArt.flatMap(URL.init(string:)),
                    isExplicit: advisory,
                    isNativeSpotifyResult: false
                )
            )
        }
        return results
    }

    nonisolated static func selectBestYouTubeMatch(
        for spTrack: SpotifyCatalogTrack,
        candidates: [Track]
    ) -> Track? {
        guard !candidates.isEmpty else { return nil }
        let cleanTargetTitle = LRCParser.cleanTrackTitle(spTrack.title)
        let targetTitle = cleanTargetTitle.isEmpty ? spTrack.title : cleanTargetTitle
        let targetArtist = LRCParser.cleanArtist(spTrack.artist)

        var bestTrack = candidates[0]
        var bestScore = -1.0

        for (index, cand) in candidates.prefix(8).enumerated() {
            let candTitle = LRCParser.cleanTrackTitle(cand.title)
            let effectiveCandTitle = candTitle.isEmpty ? cand.title : candTitle
            let titleSim = LRCParser.computeTextSimilarity(targetTitle, effectiveCandTitle)
            let artistSim = LRCParser.computeTextSimilarity(targetArtist, LRCParser.cleanArtist(cand.artist))

            var durationScore = 0.5
            if spTrack.durationSeconds > 15 && cand.durationSeconds > 15 {
                let diff = abs(cand.durationSeconds - spTrack.durationSeconds)
                durationScore = max(0, 1.0 - min(diff, 45.0) / 45.0)
            }

            // Slight preference for higher-ranked YT Music results when scores tie
            let rankTieBreaker = max(0, 0.08 - Double(index) * 0.01)
            let score = titleSim * 0.55 + artistSim * 0.27 + durationScore * 0.18 + rankTieBreaker
            if score > bestScore {
                bestScore = score
                bestTrack = cand
            }
        }
        return bestTrack
    }

    // MARK: - Private Network & Cache Plumbing

    private func acquireAnonymousSpotifyToken() async -> String? {
        if let token = anonymousToken, Date() < tokenExpiresAt {
            return token
        }

        // Attempt 1: Spotify web player anonymous token endpoint
        if let url = URL(string: "https://open.spotify.com/get_access_token?reason=transport&productType=web_player") {
            var req = URLRequest(url: url)
            req.timeoutInterval = 6
            req.setValue(
                "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1",
                forHTTPHeaderField: "User-Agent"
            )
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            if let (data, resp) = try? await urlSession.data(for: req),
               let http = resp as? HTTPURLResponse,
               (200...299).contains(http.statusCode),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let token = json["accessToken"] as? String, !token.isEmpty {
                let expMs = (json["accessTokenExpirationTimestampMs"] as? NSNumber)?.doubleValue ?? 0
                let expiry = expMs > 0
                    ? Date(timeIntervalSince1970: expMs / 1000.0).addingTimeInterval(-60)
                    : Date().addingTimeInterval(1800)
                anonymousToken = token
                tokenExpiresAt = expiry
                return token
            }
        }

        // Attempt 2: Public embed session token extraction
        if let embedURL = URL(string: "https://open.spotify.com/embed/track/4cOdK2wGLETKBW3PvgPWqT") {
            var req = URLRequest(url: embedURL)
            req.timeoutInterval = 6
            req.setValue(
                "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1",
                forHTTPHeaderField: "User-Agent"
            )
            if let (data, resp) = try? await urlSession.data(for: req),
               let http = resp as? HTTPURLResponse,
               (200...299).contains(http.statusCode),
               let html = String(data: data, encoding: .utf8),
               let regex = try? NSRegularExpression(pattern: #""accessToken"\s*:\s*"([^"]{40,})""#),
               let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
               match.numberOfRanges >= 2,
               let range = Range(match.range(at: 1), in: html) {
                let token = String(html[range])
                anonymousToken = token
                tokenExpiresAt = Date().addingTimeInterval(1500)
                return token
            }
        }

        return nil
    }

    private func querySpotifyWebAPI(query: String, limit: Int, token: String) async -> [SpotifyCatalogTrack]? {
        var comps = URLComponents(string: "https://api.spotify.com/v1/search")
        comps?.queryItems = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "type", value: "track"),
            URLQueryItem(name: "limit", value: String(min(max(limit, 5), 25))),
            URLQueryItem(name: "market", value: "ID")
        ]
        guard let url = comps?.url else { return nil }

        var req = URLRequest(url: url)
        req.timeoutInterval = 7
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")

        guard let (data, resp) = try? await urlSession.data(for: req),
              let http = resp as? HTTPURLResponse else {
            return nil
        }
        if http.statusCode == 401 || http.statusCode == 403 {
            anonymousToken = nil
            tokenExpiresAt = .distantPast
            return nil
        }
        guard (200...299).contains(http.statusCode) else { return nil }
        return Self.parseSpotifySearchJSON(data)
    }

    private func queryITunesPublicCatalog(query: String, limit: Int) async -> [SpotifyCatalogTrack]? {
        var comps = URLComponents(string: "https://itunes.apple.com/search")
        comps?.queryItems = [
            URLQueryItem(name: "term", value: query),
            URLQueryItem(name: "media", value: "music"),
            URLQueryItem(name: "entity", value: "song"),
            URLQueryItem(name: "country", value: "ID"),
            URLQueryItem(name: "limit", value: String(min(max(limit, 5), 25)))
        ]
        guard let url = comps?.url else { return nil }

        var req = URLRequest(url: url)
        req.timeoutInterval = 8
        req.setValue("application/json", forHTTPHeaderField: "Accept")

        guard let (data, resp) = try? await urlSession.data(for: req),
              let http = resp as? HTTPURLResponse,
              (200...299).contains(http.statusCode) else {
            return nil
        }
        return Self.parseITunesFallbackJSON(data)
    }

    private func storeCachedMatch(spotifyId: String, track: Track) {
        ytMatchCache[spotifyId] = CachedSpotifyYTMatch(
            videoId: track.id,
            title: track.title,
            artist: track.artist,
            album: track.album,
            durationSeconds: track.durationSeconds,
            thumbnailURLString: track.thumbnailURL?.absoluteString,
            cachedAt: Date().timeIntervalSince1970
        )
        if ytMatchCache.count > Self.maxCachedMatches {
            let sortedKeys = ytMatchCache
                .sorted { $0.value.cachedAt < $1.value.cachedAt }
                .map(\.key)
            for key in sortedKeys.prefix(ytMatchCache.count - Self.maxCachedMatches) {
                ytMatchCache.removeValue(forKey: key)
            }
        }
        if let encoded = try? JSONEncoder().encode(ytMatchCache) {
            UserDefaults.standard.set(encoded, forKey: Self.mapDefaultsKey)
        }
    }

    private static func loadMatchCache() -> [String: CachedSpotifyYTMatch] {
        guard let data = UserDefaults.standard.data(forKey: mapDefaultsKey),
              let decoded = try? JSONDecoder().decode([String: CachedSpotifyYTMatch].self, from: data) else {
            return [:]
        }
        return decoded
    }
}
