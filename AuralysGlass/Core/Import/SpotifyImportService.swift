import Foundation

struct SpotifyTrackSeed: Sendable {
    let title: String
    let artist: String
}

struct SpotifyPlaylistPreview: Sendable {
    let title: String
    let seeds: [SpotifyTrackSeed]
}

enum SpotifyImportError: LocalizedError {
    case invalidURL
    case emptyPlaylist

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Tautan Spotify tidak valid. Tempel link open.spotify.com/playlist/... atau album/..."
        case .emptyPlaylist:
            return "Lagu tidak ditemukan di tautan Spotify tersebut. Pastikan playlist bersifat publik."
        }
    }
}

/// 100% Free Spotify Playlist & Album Importer (Auvalys Signature Feature):
/// - Zero Spotify Developer API key or paid subscription required!
/// - Fetches Spotify's public embed page (`open.spotify.com/embed/playlist/<id>`) to extract track titles & artists,
///   then matches every track onto YouTube Music via `YTMusicClient.shared.search` so it plays & downloads ad-free!
actor SpotifyImportService {
    static let shared = SpotifyImportService()

    private init() {}

    /// Extracts `(kind: "playlist"|"album"|"track", id: String)` from any Spotify share link or URI.
    nonisolated static func parseSpotifyTarget(from rawInput: String) -> (kind: String, id: String)? {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        let patterns = [
            #"open\.spotify\.com/(?:intl-[a-z]+/)?(playlist|album|track)/([A-Za-z0-9]{16,32})"#,
            #"spotify:(playlist|album|track):([A-Za-z0-9]{16,32})"#
        ]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { continue }
            let range = NSRange(trimmed.startIndex..., in: trimmed)
            if let match = regex.firstMatch(in: trimmed, range: range),
               match.numberOfRanges >= 3,
               let kindRange = Range(match.range(at: 1), in: trimmed),
               let idRange = Range(match.range(at: 2), in: trimmed) {
                return (String(trimmed[kindRange]).lowercased(), String(trimmed[idRange]))
            }
        }
        return nil
    }

    func fetchSpotifyMetadata(from rawURL: String) async throws -> SpotifyPlaylistPreview {
        guard let target = Self.parseSpotifyTarget(from: rawURL) else {
            throw SpotifyImportError.invalidURL
        }

        let embedURLString = "https://open.spotify.com/embed/\(target.kind)/\(target.id)"
        guard let url = URL(string: embedURLString) else {
            throw SpotifyImportError.invalidURL
        }

        var req = URLRequest(url: url)
        req.timeoutInterval = 18
        req.setValue(
            "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1",
            forHTTPHeaderField: "User-Agent"
        )

        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let html = String(data: data, encoding: .utf8) else {
            throw SpotifyImportError.emptyPlaylist
        }

        let parsed = Self.parseEmbedHTML(html)
        guard !parsed.seeds.isEmpty else {
            throw SpotifyImportError.emptyPlaylist
        }
        return parsed
    }

    /// Parses `__NEXT_DATA__` JSON embedded inside Spotify's public embed HTML page.
    nonisolated static func parseEmbedHTML(_ html: String) -> SpotifyPlaylistPreview {
        let marker = #"<script id="__NEXT_DATA__" type="application/json">"#
        guard let startRange = html.range(of: marker),
              let endRange = html.range(of: "</script>", range: startRange.upperBound..<html.endIndex) else {
            return SpotifyPlaylistPreview(title: "Spotify Import", seeds: [])
        }
        let jsonStr = String(html[startRange.upperBound..<endRange.lowerBound])
        guard let jsonData = jsonStr.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any],
              let props = root["props"] as? [String: Any],
              let pageProps = props["pageProps"] as? [String: Any],
              let state = pageProps["state"] as? [String: Any],
              let data = state["data"] as? [String: Any],
              let entity = data["entity"] as? [String: Any] else {
            return SpotifyPlaylistPreview(title: "Spotify Import", seeds: [])
        }

        let playlistTitle = (entity["name"] as? String) ?? (entity["title"] as? String) ?? "Spotify Playlist"
        var seeds: [SpotifyTrackSeed] = []

        if let trackList = entity["trackList"] as? [[String: Any]] {
            for item in trackList {
                let title = (item["title"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let artist = (item["subtitle"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if !title.isEmpty {
                    seeds.append(SpotifyTrackSeed(title: title, artist: artist))
                }
            }
        } else if let title = entity["name"] as? String, !title.isEmpty {
            let artists = (entity["artists"] as? [[String: Any]])?.compactMap { $0["name"] as? String }.joined(separator: ", ") ?? ""
            seeds.append(SpotifyTrackSeed(title: title, artist: artists))
        }

        return SpotifyPlaylistPreview(title: playlistTitle, seeds: seeds)
    }

    /// Matches extracted Spotify track seeds onto YouTube Music with bounded concurrency (4 concurrent searches).
    func matchSeedsToYTMusic(
        seeds: [SpotifyTrackSeed],
        session: YTMusicSession?,
        onProgress: @Sendable (Int, Int) -> Void
    ) async -> [Track] {
        let capped = Array(seeds.prefix(60))
        var matched: [Track] = []
        var seen = Set<String>()
        var completed = 0

        for start in stride(from: 0, to: capped.count, by: 4) {
            let batch = Array(capped[start..<min(start + 4, capped.count)])
            let batchMatches: [Track?] = await withTaskGroup(of: (Int, Track?).self) { group in
                for (offset, seed) in batch.enumerated() {
                    group.addTask {
                        let query = seed.artist.isEmpty ? seed.title : "\(seed.title) \(seed.artist)"
                        let res = try? await YTMusicClient.shared.search(query: query, filter: .songs, session: session)
                        return (offset, res?.tracks.first)
                    }
                }
                var ordered = Array<Track?>(repeating: nil, count: batch.count)
                for await (idx, track) in group {
                    ordered[idx] = track
                }
                return ordered
            }

            for track in batchMatches {
                completed += 1
                if let track, seen.insert(track.id).inserted {
                    matched.append(track)
                }
                onProgress(completed, capped.count)
            }
        }
        return matched
    }
}
