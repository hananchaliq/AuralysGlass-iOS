import Foundation

// MARK: - Navigation & Tabs

enum AppTab: String, CaseIterable, Identifiable, Hashable {
    case home
    case explore
    case library
    case search

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: return "Home"
        case .explore: return "Explore"
        case .library: return "Library"
        case .search: return "Search"
        }
    }

    var iconName: String {
        switch self {
        case .home: return "house.fill"
        case .explore: return "safari.fill"
        case .library: return "square.stack.fill"
        case .search: return "magnifyingglass"
        }
    }

    var unselectedIconName: String {
        switch self {
        case .home: return "house"
        case .explore: return "safari"
        case .library: return "square.stack"
        case .search: return "magnifyingglass"
        }
    }
}

enum AppRoute: Hashable {
    case collection(MusicCollectionItem)
    case settings
}

// MARK: - Core Music Entities

struct Track: Identifiable, Codable, Hashable, Sendable {
    let id: String // YouTube videoId
    let title: String
    let artist: String
    let album: String?
    let durationSeconds: Double
    let thumbnailURL: URL?
    let browseId: String?
    let playlistId: String?
    let isExplicit: Bool

    init(
        id: String,
        title: String,
        artist: String,
        album: String? = nil,
        durationSeconds: Double = 0,
        thumbnailURL: URL? = nil,
        browseId: String? = nil,
        playlistId: String? = nil,
        isExplicit: Bool = false
    ) {
        self.id = id
        self.title = title
        self.artist = artist
        self.album = album
        self.durationSeconds = durationSeconds
        self.thumbnailURL = thumbnailURL
        self.browseId = browseId
        self.playlistId = playlistId
        self.isExplicit = isExplicit
    }

    var highResArtworkURL: URL? {
        guard let url = thumbnailURL else {
            return URL(string: "https://i.ytimg.com/vi/\(id)/hqdefault.jpg")
        }
        let raw = url.absoluteString
        if raw.contains("googleusercontent.com") {
            let upgraded = raw.replacingOccurrences(
                of: #"=w\d+-h\d+[^&]*"#,
                with: "=w1080-h1080-l90-rj",
                options: .regularExpression
            )
            return URL(string: upgraded) ?? url
        }
        return url
    }

    var formattedDuration: String {
        guard durationSeconds > 0 else { return "" }
        let total = Int(durationSeconds.rounded())
        let mins = total / 60
        let secs = total % 60
        return String(format: "%d:%02d", mins, secs)
    }
}

enum CollectionKind: String, Codable, Hashable, Sendable {
    case playlist
    case album
    case artist
    case likedSongs
}

struct MusicCollectionItem: Identifiable, Codable, Hashable, Sendable {
    let id: String // browseId or playlistId
    let title: String
    let subtitle: String
    let thumbnailURL: URL?
    let kind: CollectionKind
    let browseId: String

    var highResArtworkURL: URL? {
        guard let url = thumbnailURL else { return nil }
        let raw = url.absoluteString
        if raw.contains("googleusercontent.com") {
            let upgraded = raw.replacingOccurrences(
                of: #"=w\d+-h\d+[^&]*"#,
                with: "=w800-h800-l90-rj",
                options: .regularExpression
            )
            return URL(string: upgraded) ?? url
        }
        return url
    }
}

enum ShelfLayout: String, Sendable {
    case horizontalCards
    case quickPicksTracks
}

struct HomeShelf: Identifiable, Sendable {
    let id: String
    let title: String
    let subtitle: String?
    let layout: ShelfLayout
    let tracks: [Track]
    let collections: [MusicCollectionItem]

    var isEmpty: Bool {
        tracks.isEmpty && collections.isEmpty
    }
}

struct CollectionDetail: Sendable {
    let item: MusicCollectionItem
    let description: String?
    let year: String?
    let tracks: [Track]
}

// MARK: - Search

enum SearchFilter: String, CaseIterable, Identifiable, Sendable {
    case songs = "Songs"
    case playlists = "Playlists"
    case albums = "Albums"
    case artists = "Artists"

    var id: String { rawValue }

    /// YouTube Music InnerTube search filter params
    var innerTubeParams: String {
        switch self {
        case .songs: return "EgWKAQIIAWoMEAMQBBAJEAoQBRAV"
        case .albums: return "EgWKAQIYAWoMEAMQBBAJEAoQBRAV"
        case .artists: return "EgWKAQIgAWoMEAMQBBAJEAoQBRAV"
        case .playlists: return "EgeKAQQoAEABagwQAxAEEAkQChAFEBU="
        }
    }
}

struct SearchResults: Sendable {
    let tracks: [Track]
    let collections: [MusicCollectionItem]
}

// MARK: - Lyrics

struct LyricLine: Identifiable, Equatable, Sendable {
    let id: Int
    let timeSeconds: Double?
    let text: String
}

struct TrackLyrics: Sendable {
    let lines: [LyricLine]
    let isSynced: Bool
    let source: String
}

// MARK: - Playback & Audio Settings

enum AudioQuality: String, CaseIterable, Identifiable, Codable, Sendable {
    case high = "High (AAC 128-256k)"
    case balanced = "Balanced (AAC 128k)"
    case dataSaver = "Data Saver (HE-AAC 48k)"

    var id: String { rawValue }

    var shortBadge: String {
        switch self {
        case .high: return "HI-RES AAC"
        case .balanced: return "AAC 128K"
        case .dataSaver: return "HE-AAC"
        }
    }
}

enum RepeatMode: Int, CaseIterable, Codable, Sendable {
    case off = 0
    case all = 1
    case one = 2

    var next: RepeatMode {
        switch self {
        case .off: return .all
        case .all: return .one
        case .one: return .off
        }
    }

    var iconName: String {
        switch self {
        case .off: return "repeat"
        case .all: return "repeat"
        case .one: return "repeat.1"
        }
    }
}

enum LikeStatus: String, Sendable {
    case like = "LIKE"
    case indifferent = "INDIFFERENT"
    case dislike = "DISLIKE"
}

// MARK: - Authentication Session

struct YTMusicAccountProfile: Codable, Equatable, Sendable {
    let displayName: String
    let handle: String?
    let avatarURL: URL?
}

struct YTMusicSession: Codable, Equatable, Sendable {
    let cookies: [String: String]
    let updatedAt: Date
    var profile: YTMusicAccountProfile?

    var sapisid: String? {
        cookies["SAPISID"] ?? cookies["__Secure-3PAPISID"]
    }

    var cookieHeaderValue: String {
        cookies
            .sorted(by: { $0.key < $1.key })
            .map { "\($0.key)=\($0.value)" }
            .joined(separator: "; ")
    }

    var isValid: Bool {
        sapisid != nil && !cookies.isEmpty
    }
}

// MARK: - Offline Track Record

struct OfflineTrackRecord: Identifiable, Codable, Hashable, Sendable {
    let id: String // track.id
    let track: Track
    let localFilename: String
    let fileSizeBytes: Int64
    let downloadedAt: Date
}
