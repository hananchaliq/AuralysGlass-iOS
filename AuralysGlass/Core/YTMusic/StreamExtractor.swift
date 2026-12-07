import Foundation

struct ResolvedAudioStream: Sendable {
    let url: URL
    let mimeType: String
    let bitrate: Int
    let expiresAt: Date
    let userAgent: String
    let isHLS: Bool

    var isExpired: Bool {
        Date() >= expiresAt.addingTimeInterval(-300)
    }
}

enum StreamExtractionError: LocalizedError {
    case unplayable(String)
    case noCompatibleAudioFormat

    var errorDescription: String? {
        switch self {
        case .unplayable(let reason):
            return "Lagu tidak tersedia: \(reason)"
        case .noCompatibleAudioFormat:
            return "Stream audio iOS tidak ditemukan untuk lagu ini."
        }
    }
}

enum AudioStreamSelector {
    struct AdaptiveFormatCandidate: Sendable {
        let itag: Int
        let url: URL
        let mimeType: String
        let bitrate: Int
    }

    static func selectBestCandidate(
        from candidates: [AdaptiveFormatCandidate],
        quality: AudioQuality
    ) -> AdaptiveFormatCandidate? {
        let mp4Audio = candidates.filter { candidate in
            candidate.mimeType.lowercased().hasPrefix("audio/mp4")
        }
        guard !mp4Audio.isEmpty else { return nil }

        let sortedAsc = mp4Audio.sorted { $0.bitrate < $1.bitrate }

        switch quality {
        case .dataSaver:
            return sortedAsc.first
        case .balanced:
            if let itag140 = sortedAsc.first(where: { $0.itag == 140 }) {
                return itag140
            }
            return sortedAsc.first(where: { $0.bitrate >= 96_000 }) ?? sortedAsc.last
        case .high:
            return sortedAsc.last
        }
    }

    static func parseExpiryDate(from url: URL) -> Date {
        if let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
           let expireItem = components.queryItems?.first(where: { $0.name == "expire" }),
           let raw = expireItem.value,
           let epoch = TimeInterval(raw) {
            return Date(timeIntervalSince1970: epoch)
        }
        return Date().addingTimeInterval(3 * 3600)
    }
}

/// Metrolist-inspired multi-client ad-free stream extractor with pre-fetch caching.
actor StreamExtractor {
    static let shared = StreamExtractor()

    private var cache: [String: ResolvedAudioStream] = [:]

    private init() {}

    func clearCache() {
        cache.removeAll()
    }

    func cachedTrackCount() -> Int {
        cache.count
    }

    func prefetch(videoId: String, quality: AudioQuality, session: YTMusicSession?) async {
        _ = try? await resolveStream(videoId: videoId, quality: quality, session: session, forceRefresh: false)
    }

    func resolveStream(
        videoId: String,
        quality: AudioQuality,
        session: YTMusicSession?,
        forceRefresh: Bool = false
    ) async throws -> ResolvedAudioStream {
        let cacheKey = "\(videoId)_\(quality.rawValue)"
        if !forceRefresh, let cached = cache[cacheKey], !cached.isExpired {
            return cached
        }

        // Metrolist fallback cascade tuned for native iOS AVPlayer audio/mp4 & HLS:
        // 1) IOS (signed-in -> anonymous)
        // 2) IOS_MUSIC (signed-in)
        // 3) ANDROID_VR
        // 4) TVHTML5_SIMPLY_EMBEDDED_PLAYER
        var attempts: [(InnerTubeClientProfile, YTMusicSession?)] = []
        if let session, session.isValid {
            attempts.append((.ios, session))
            attempts.append((.iosMusic, session))
        }
        attempts.append((.ios, nil))
        attempts.append((.androidVR, session))
        attempts.append((.tvEmbedded, session))

        var lastReason = "Gagal memuat stream audio."

        for (profile, attemptSession) in attempts {
            do {
                let json = try await YTMusicClient.shared.post(
                    endpoint: "player",
                    body: [
                        "videoId": videoId,
                        "contentCheckOk": true,
                        "racyCheckOk": true
                    ],
                    profile: profile,
                    session: attemptSession
                )

                if let playability = json["playabilityStatus"] as? [String: Any],
                   let status = playability["status"] as? String,
                   status != "OK" {
                    lastReason = (playability["reason"] as? String) ?? status
                    continue
                }

                guard let streamingData = json["streamingData"] as? [String: Any] else {
                    continue
                }

                if let adaptive = streamingData["adaptiveFormats"] as? [[String: Any]] {
                    let candidates: [AudioStreamSelector.AdaptiveFormatCandidate] = adaptive.compactMap { fmt in
                        guard let rawURL = fmt["url"] as? String,
                              let url = URL(string: rawURL),
                              let mime = fmt["mimeType"] as? String else {
                            return nil
                        }
                        return AudioStreamSelector.AdaptiveFormatCandidate(
                            itag: fmt["itag"] as? Int ?? 0,
                            url: url,
                            mimeType: mime,
                            bitrate: fmt["bitrate"] as? Int ?? 0
                        )
                    }

                    if let best = AudioStreamSelector.selectBestCandidate(from: candidates, quality: quality) {
                        let resolved = ResolvedAudioStream(
                            url: best.url,
                            mimeType: best.mimeType,
                            bitrate: best.bitrate,
                            expiresAt: AudioStreamSelector.parseExpiryDate(from: best.url),
                            userAgent: profile.userAgent,
                            isHLS: false
                        )
                        cache[cacheKey] = resolved
                        return resolved
                    }
                }

                if let hlsRaw = streamingData["hlsManifestUrl"] as? String,
                   let hlsURL = URL(string: hlsRaw) {
                    let resolved = ResolvedAudioStream(
                        url: hlsURL,
                        mimeType: "application/x-mpegURL",
                        bitrate: 128_000,
                        expiresAt: Date().addingTimeInterval(2 * 3600),
                        userAgent: profile.userAgent,
                        isHLS: true
                    )
                    cache[cacheKey] = resolved
                    return resolved
                }
            } catch {
                lastReason = error.localizedDescription
            }
        }

        throw StreamExtractionError.unplayable(lastReason)
    }
}
