import Foundation

enum YTMusicError: LocalizedError {
    case invalidURL
    case networkFailure(Int)
    case invalidResponse
    case notAuthenticated

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Invalid YouTube Music endpoint URL."
        case .networkFailure(let code):
            return "YouTube Music request failed (HTTP \(code))."
        case .invalidResponse:
            return "Could not decode YouTube Music response."
        case .notAuthenticated:
            return "Please sign in to your Google / YouTube Music account first."
        }
    }
}

final class YTMusicClient: Sendable {
    static let shared = YTMusicClient()

    private let urlSession: URLSession

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 18
        config.timeoutIntervalForResource = 30
        self.urlSession = URLSession(configuration: config)
    }

    // MARK: - Core InnerTube Request

    func post(
        endpoint: String,
        body: [String: Any],
        profile: InnerTubeClientProfile = .webRemix,
        session: YTMusicSession?
    ) async throws -> [String: Any] {
        guard let url = URL(string: "\(profile.baseURL)/\(endpoint)?prettyPrint=false") else {
            throw YTMusicError.invalidURL
        }

        var payload = body
        payload["context"] = [
            "client": profile.clientContext()
        ]

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        for (key, value) in profile.defaultHeaders(session: session) {
            request.setValue(value, forHTTPHeaderField: key)
        }

        let (data, response) = try await urlSession.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw YTMusicError.invalidResponse
        }
        guard (200...299).contains(http.statusCode) else {
            throw YTMusicError.networkFailure(http.statusCode)
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw YTMusicError.invalidResponse
        }
        return json
    }

    // MARK: - Home & Explore

    func fetchHome(session: YTMusicSession?) async throws -> [HomeShelf] {
        let json = try await post(
            endpoint: "browse",
            body: ["browseId": "FEmusic_home"],
            session: session
        )
        return InnerTubeParser.parseBrowseShelves(from: json)
    }

    func fetchExplore(session: YTMusicSession?) async throws -> [HomeShelf] {
        let json = try await post(
            endpoint: "browse",
            body: ["browseId": "FEmusic_explore"],
            session: session
        )
        return InnerTubeParser.parseBrowseShelves(from: json)
    }

    // MARK: - Search

    func search(
        query: String,
        filter: SearchFilter,
        session: YTMusicSession?
    ) async throws -> SearchResults {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return SearchResults(tracks: [], collections: [])
        }
        let json = try await post(
            endpoint: "search",
            body: [
                "query": trimmed,
                "params": filter.innerTubeParams
            ],
            session: session
        )
        return InnerTubeParser.parseSearchResults(from: json)
    }

    // MARK: - Library Sync (Requires Google / YT Music Session)

    func fetchLibraryPlaylists(session: YTMusicSession?) async throws -> [MusicCollectionItem] {
        guard let session, session.isValid else {
            throw YTMusicError.notAuthenticated
        }
        let json = try await post(
            endpoint: "browse",
            body: ["browseId": "FEmusic_liked_playlists"],
            session: session
        )
        return InnerTubeParser.parseLibraryCollections(from: json)
    }

    func fetchLibraryAlbums(session: YTMusicSession?) async throws -> [MusicCollectionItem] {
        guard let session, session.isValid else {
            throw YTMusicError.notAuthenticated
        }
        let json = try await post(
            endpoint: "browse",
            body: ["browseId": "FEmusic_liked_albums"],
            session: session
        )
        return InnerTubeParser.parseLibraryCollections(from: json)
    }

    func fetchLikedSongs(session: YTMusicSession?) async throws -> [Track] {
        guard let session, session.isValid else {
            throw YTMusicError.notAuthenticated
        }
        let likedItem = MusicCollectionItem(
            id: "VLLM",
            title: "Liked Music",
            subtitle: "Synced from YouTube Music",
            thumbnailURL: nil,
            kind: .likedSongs,
            browseId: "VLLM"
        )
        let detail = try await fetchCollectionDetail(item: likedItem, session: session)
        return detail.tracks
    }

    func fetchCollectionDetail(
        item: MusicCollectionItem,
        session: YTMusicSession?
    ) async throws -> CollectionDetail {
        var browseId = item.browseId
        if item.kind == .playlist && !browseId.hasPrefix("VL") && !browseId.hasPrefix("FE") && !browseId.hasPrefix("MPRE") {
            browseId = "VL\(browseId)"
        }
        let json = try await post(
            endpoint: "browse",
            body: ["browseId": browseId],
            session: session
        )
        return InnerTubeParser.parseCollectionDetail(from: json, baseItem: item)
    }

    // MARK: - Radio / Up Next & Lyrics Browse

    func fetchNextInfo(
        videoId: String,
        playlistId: String? = nil,
        session: YTMusicSession?
    ) async throws -> (upNext: [Track], lyricsBrowseId: String?) {
        var body: [String: Any] = [
            "videoId": videoId,
            "enablePersistentPlaylistPanel": true,
            "isAudioOnly": true
        ]
        if let playlistId, !playlistId.isEmpty {
            body["playlistId"] = playlistId
        }
        let json = try await post(endpoint: "next", body: body, session: session)
        return InnerTubeParser.parseNextResponse(from: json)
    }

    func fetchYTMusicPlainLyrics(browseId: String, session: YTMusicSession?) async throws -> String? {
        let json = try await post(
            endpoint: "browse",
            body: ["browseId": browseId],
            session: session
        )
        return InnerTubeParser.parseBrowseLyricsText(from: json)
    }

    // MARK: - Account Actions (Sync Like / Profile)

    func setLikeStatus(
        videoId: String,
        status: LikeStatus,
        session: YTMusicSession?
    ) async throws {
        guard let session, session.isValid else {
            throw YTMusicError.notAuthenticated
        }
        let endpoint: String
        switch status {
        case .like: endpoint = "like/like"
        case .indifferent: endpoint = "like/removelike"
        case .dislike: endpoint = "like/dislike"
        }

        _ = try await post(
            endpoint: endpoint,
            body: ["target": ["videoId": videoId]],
            session: session
        )
    }

    func fetchAccountProfile(session: YTMusicSession) async -> YTMusicAccountProfile? {
        guard session.isValid else { return nil }
        do {
            let json = try await post(
                endpoint: "account/account_menu",
                body: [:],
                session: session
            )
            return InnerTubeParser.parseAccountProfile(from: json)
        } catch {
            return nil
        }
    }
}
