import Foundation

enum YTMusicError: LocalizedError {
    case invalidURL
    case networkFailure(Int)
    case invalidResponse
    case notAuthenticated

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "URL endpoint YouTube Music tidak valid."
        case .networkFailure(let code):
            return "Permintaan YouTube Music gagal (HTTP \(code))."
        case .invalidResponse:
            return "Respons YouTube Music tidak dapat dibaca."
        case .notAuthenticated:
            return "Silakan masuk ke akun Google / YouTube Music terlebih dahulu."
        }
    }
}

/// Thread-safe VisitorData cache (Metrolist pattern) so InnerTube feeds & playback stay consistent.
actor VisitorDataStore {
    static let shared = VisitorDataStore()
    private var value: String?

    func get() -> String? { value }

    func updateIfPresent(from json: [String: Any]) {
        if let ctx = json["responseContext"] as? [String: Any],
           let vd = ctx["visitorData"] as? String,
           !vd.isEmpty {
            value = vd
        }
    }
}

final class YTMusicClient: Sendable {
    static let shared = YTMusicClient()

    private let urlSession: URLSession

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 16
        config.timeoutIntervalForResource = 28
        config.httpMaximumConnectionsPerHost = 6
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

        let visitorData = await VisitorDataStore.shared.get()
        var payload = body
        payload["context"] = [
            "client": profile.clientContext(visitorData: visitorData)
        ]

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        for (key, value) in profile.defaultHeaders(session: session, visitorData: visitorData) {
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
        await VisitorDataStore.shared.updateIfPresent(from: json)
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
            title: "Disukai",
            subtitle: "Tersinkron dengan YouTube Music",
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

    // MARK: - Metrolist Playlist Creation & Editing Sync

    func createPlaylist(
        title: String,
        privacyStatus: String = "PRIVATE",
        session: YTMusicSession?
    ) async throws -> String? {
        guard let session, session.isValid else {
            throw YTMusicError.notAuthenticated
        }
        let json = try await post(
            endpoint: "playlist/create",
            body: [
                "title": title,
                "privacyStatus": privacyStatus
            ],
            session: session
        )
        return json["playlistId"] as? String
    }

    func addTrackToPlaylist(
        playlistId: String,
        videoId: String,
        session: YTMusicSession?
    ) async throws {
        guard let session, session.isValid else {
            throw YTMusicError.notAuthenticated
        }
        let cleanId = playlistId.hasPrefix("VL") ? String(playlistId.dropFirst(2)) : playlistId
        _ = try await post(
            endpoint: "browse/edit_playlist",
            body: [
                "playlistId": cleanId,
                "actions": [
                    [
                        "action": "ACTION_ADD_VIDEO",
                        "addedVideoId": videoId
                    ]
                ]
            ],
            session: session
        )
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
