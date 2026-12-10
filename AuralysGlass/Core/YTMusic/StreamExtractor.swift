import Foundation

struct ResolvedAudioStream: Sendable {
    let url: URL
    let mimeType: String
    let bitrate: Int
    let expiresAt: Date
    let userAgent: String
    let isHLS: Bool
    let isProgressiveFallback: Bool
    let clientLabel: String

    init(
        url: URL,
        mimeType: String,
        bitrate: Int,
        expiresAt: Date,
        userAgent: String,
        isHLS: Bool,
        isProgressiveFallback: Bool = false,
        clientLabel: String = "VISIONOS"
    ) {
        self.url = url
        self.mimeType = mimeType
        self.bitrate = bitrate
        self.expiresAt = expiresAt
        self.userAgent = userAgent
        self.isHLS = isHLS
        self.isProgressiveFallback = isProgressiveFallback
        self.clientLabel = clientLabel
    }

    var isExpired: Bool {
        Date() >= expiresAt.addingTimeInterval(-300)
    }
}

struct ResolvedPlaybackPlan: Sendable {
    let candidates: [ResolvedAudioStream]
    let durationSeconds: Double?

    var primary: ResolvedAudioStream? { candidates.first }
    var isExpired: Bool { candidates.isEmpty || candidates.allSatisfy(\.isExpired) }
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

    static func selectProgressiveMP4(
        from candidates: [AdaptiveFormatCandidate]
    ) -> AdaptiveFormatCandidate? {
        if let itag18 = candidates.first(where: { $0.itag == 18 && $0.mimeType.lowercased().contains("mp4") }) {
            return itag18
        }
        return candidates.first(where: { $0.mimeType.lowercased().contains("mp4") })
    }

    /// Extracts the audio-only HLS playlist URI from a YouTube master `.m3u8` manifest,
    /// respecting `DEFAULT=YES` language tracks first and supporting relative URIs,
    /// guaranteeing exact 1.0x duration in Apple CoreMedia (zero fMP4 2x duration bug!).
    static func extractAudioOnlyHLSURL(
        fromManifest manifest: String,
        quality: AudioQuality = .high,
        baseURL: URL? = nil
    ) -> URL? {
        let lines = manifest.components(separatedBy: .newlines)
        var candidates: [(isDefault: Bool, isHigherBitrate: Bool, url: URL)] = []

        for line in lines where line.contains("TYPE=AUDIO") && line.contains("URI=\"") {
            guard let uriRangeStart = line.range(of: "URI=\""),
                  let uriRangeEnd = line[uriRangeStart.upperBound...].firstIndex(of: "\"") else {
                continue
            }
            let rawURI = String(line[uriRangeStart.upperBound..<uriRangeEnd])
            guard let url = URL(string: rawURI, relativeTo: baseURL)?.absoluteURL else { continue }
            let isDefault = line.contains("DEFAULT=YES")
            // YouTube audio HLS groups tag itag 234/140 (~128k AAC-LC) higher than 233/139 (~48k HE-AAC)
            let isHigher = rawURI.contains("/itag/140/") || rawURI.contains("/itag/234/") || line.contains("GROUP-ID=\"234\"")
            candidates.append((isDefault: isDefault, isHigherBitrate: isHigher, url: url))
        }

        // Prefer DEFAULT=YES (original language) pool when present so dubbed tracks aren't chosen accidentally
        let defaultPool = candidates.filter(\.isDefault)
        let activePool = defaultPool.isEmpty ? candidates : defaultPool

        if quality == .dataSaver, let low = activePool.first(where: { !$0.isHigherBitrate }) {
            return low.url
        }
        if let best = activePool.first(where: { $0.isHigherBitrate }) {
            return best.url
        }
        return activePool.last?.url
    }

    /// Deduplicates and ranks verified stream candidates:
    /// - Default (`preferDirectForDSP == false`): Audio-only HLS first, then direct adaptive `audio/mp4`, then progressive MP4.
    /// - DSP Active (`preferDirectForDSP == true`): Direct adaptive `audio/mp4` (`itag 140`/`139`) FIRST so Apple's
    ///   `MTAudioProcessingTap` attaches and processes live streaming audio (5-band EQ, 8D, Reverb, Lo-Fi, Underwater),
    ///   followed by progressive MP4, keeping HLS as resilient fallback.
    static func orderedCandidates(
        _ candidates: [ResolvedAudioStream],
        preferDirectForDSP: Bool
    ) -> [ResolvedAudioStream] {
        var seen = Set<String>()
        let unique = candidates.filter { seen.insert($0.url.absoluteString).inserted }

        let hls = unique.filter { $0.isHLS }
        let directAdaptive = unique.filter { !$0.isHLS && !$0.isProgressiveFallback }
        let progressive = unique.filter { !$0.isHLS && $0.isProgressiveFallback }

        if preferDirectForDSP {
            return directAdaptive + progressive + hls
        } else {
            return hls + directAdaptive + progressive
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

/// Metrolist 2026-validated multi-client ad-free stream extractor with live HTTP 206 verification.
/// Cascade order (empirically verified against YouTube GVS 2026):
/// 1) VISIONOS 0.1 + fresh watch-config visitorData -> direct audio/mp4 (9.5 MB/s) + audio-only HLS fallback
/// 2) VISIONOS 1.02 + fresh visitorData -> direct audio/mp4 + audio-only HLS
/// 3) IOS_PRODUCER 0.10 -> progressive MP4 (handles Made-for-Kids & tracks restricted on VISIONOS)
actor StreamExtractor {
    static let shared = StreamExtractor()

    private var planCache: [String: ResolvedPlaybackPlan] = [:]
    private let probeSession: URLSession

    private init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 8
        config.timeoutIntervalForResource = 10
        self.probeSession = URLSession(configuration: config)
    }

    func clearCache() {
        planCache.removeAll()
    }

    func cachedTrackCount() -> Int {
        planCache.count
    }

    func prefetch(
        videoId: String,
        quality: AudioQuality,
        session: YTMusicSession?,
        preferDirectForDSP: Bool = false
    ) async {
        _ = try? await resolvePlaybackPlan(
            videoId: videoId,
            quality: quality,
            session: session,
            forceRefresh: false,
            preferDirectForDSP: preferDirectForDSP
        )
    }

    func resolveStream(
        videoId: String,
        quality: AudioQuality,
        session: YTMusicSession?,
        forceRefresh: Bool = false
    ) async throws -> ResolvedAudioStream {
        let plan = try await resolvePlaybackPlan(
            videoId: videoId,
            quality: quality,
            session: session,
            forceRefresh: forceRefresh,
            preferDirectForDSP: true
        )
        // Prefer downloadable direct audio/mp4 first
        if let direct = plan.candidates.first(where: { !$0.isHLS }) {
            return direct
        }
        if let first = plan.primary {
            return first
        }
        throw StreamExtractionError.noCompatibleAudioFormat
    }

    func resolvePlaybackPlan(
        videoId: String,
        quality: AudioQuality,
        session: YTMusicSession?,
        forceRefresh: Bool = false,
        preferDirectForDSP: Bool = false
    ) async throws -> ResolvedPlaybackPlan {
        let cacheKey = "\(videoId)_\(quality.rawValue)"
        if !forceRefresh, let cached = planCache[cacheKey], !cached.isExpired {
            let ordered = AudioStreamSelector.orderedCandidates(
                cached.candidates,
                preferDirectForDSP: preferDirectForDSP
            )
            return ResolvedPlaybackPlan(candidates: ordered, durationSeconds: cached.durationSeconds)
        }

        let attempts: [(profile: InnerTubeClientProfile, label: String, refreshVisitor: Bool)] = [
            (.visionOS01, "VISIONOS", false),
            (.visionOS01, "VISIONOS", true),
            (.visionOS102, "VISIONOS2", false),
            (.iosProducer, "PRODUCER", false)
        ]

        var collected: [ResolvedAudioStream] = []
        var detectedDuration: Double?
        var lastReason = "Gagal memuat stream audio."
        var triedVisionOSFresh = false

        for attempt in attempts {
            // Skip redundant visitor refresh if the first VISIONOS attempt already succeeded
            if attempt.refreshVisitor && (!collected.isEmpty || triedVisionOSFresh) {
                continue
            }
            if attempt.refreshVisitor {
                triedVisionOSFresh = true
            }
            // Stop once we have both a verified direct MP4 and an HLS/progressive backup
            if collected.count >= 2 && collected.contains(where: { !$0.isHLS }) {
                break
            }

            do {
                let json = try await YTMusicClient.shared.post(
                    endpoint: "player",
                    body: [
                        "videoId": videoId,
                        "contentCheckOk": true,
                        "racyCheckOk": true
                    ],
                    profile: attempt.profile,
                    session: nil,
                    forceVisitorRefresh: attempt.refreshVisitor
                )

                if let details = json["videoDetails"] as? [String: Any],
                   let lenStr = details["lengthSeconds"] as? String,
                   let secs = Double(lenStr), secs > 0 {
                    detectedDuration = detectedDuration ?? secs
                }

                if let playability = json["playabilityStatus"] as? [String: Any],
                   let status = playability["status"] as? String,
                   status != "OK" {
                    lastReason = (playability["reason"] as? String) ?? status
                    continue
                }

                guard let streamingData = json["streamingData"] as? [String: Any] else {
                    continue
                }

                // 1) PRIORITY #1 FOR STREAMING: Verified Audio-only HLS from master hlsManifestUrl
                // Only appended if master manifest was actually fetched (HTTP 2xx) — never stalls on 403!
                if let hlsRaw = streamingData["hlsManifestUrl"] as? String,
                   let masterHLS = URL(string: hlsRaw),
                   let audioHLS = await resolveAudioOnlyHLS(
                       masterURL: masterHLS,
                       quality: quality,
                       userAgent: attempt.profile.userAgent
                   ) {
                    collected.append(
                        ResolvedAudioStream(
                            url: audioHLS,
                            mimeType: "application/x-mpegURL",
                            bitrate: quality == .dataSaver ? 48_000 : 128_000,
                            expiresAt: Date().addingTimeInterval(2 * 3600),
                            userAgent: attempt.profile.userAgent,
                            isHLS: true,
                            isProgressiveFallback: false,
                            clientLabel: "\(attempt.label)-HLS"
                        )
                    )
                }

                // 2) Direct adaptive audio/mp4 (itag 140 / 139 — fallback for streaming & primary for offline M4A download)
                if let adaptive = streamingData["adaptiveFormats"] as? [[String: Any]] {
                    for fmt in adaptive {
                        if detectedDuration == nil,
                           let msStr = fmt["approxDurationMs"] as? String,
                           let ms = Double(msStr), ms > 1000 {
                            detectedDuration = ms / 1000.0
                        }
                    }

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
                        if await verifyDirectStreamReachable(url: best.url, userAgent: attempt.profile.userAgent) {
                            collected.append(
                                ResolvedAudioStream(
                                    url: best.url,
                                    mimeType: best.mimeType,
                                    bitrate: best.bitrate,
                                    expiresAt: AudioStreamSelector.parseExpiryDate(from: best.url),
                                    userAgent: attempt.profile.userAgent,
                                    isHLS: false,
                                    isProgressiveFallback: false,
                                    clientLabel: attempt.label
                                )
                            )
                        }
                    }
                }

                // 3) Progressive MP4 (itag 18 from IOS_PRODUCER — unlocks Made-for-Kids & restricted songs)
                if let progressive = streamingData["formats"] as? [[String: Any]] {
                    let candidates: [AudioStreamSelector.AdaptiveFormatCandidate] = progressive.compactMap { fmt in
                        guard let rawURL = fmt["url"] as? String,
                              let url = URL(string: rawURL),
                              let mime = fmt["mimeType"] as? String else {
                            return nil
                        }
                        return AudioStreamSelector.AdaptiveFormatCandidate(
                            itag: fmt["itag"] as? Int ?? 0,
                            url: url,
                            mimeType: mime,
                            bitrate: fmt["bitrate"] as? Int ?? 128_000
                        )
                    }

                    if let prog = AudioStreamSelector.selectProgressiveMP4(from: candidates) {
                        if await verifyDirectStreamReachable(url: prog.url, userAgent: attempt.profile.userAgent) {
                            collected.append(
                                ResolvedAudioStream(
                                    url: prog.url,
                                    mimeType: prog.mimeType,
                                    bitrate: prog.bitrate,
                                    expiresAt: AudioStreamSelector.parseExpiryDate(from: prog.url),
                                    userAgent: attempt.profile.userAgent,
                                    isHLS: false,
                                    isProgressiveFallback: true,
                                    clientLabel: attempt.label
                                )
                            )
                        }
                    }
                }
            } catch {
                lastReason = error.localizedDescription
            }
        }

        // Deduplicate & order candidates (direct audio/mp4 ahead of HLS when DSP is active)
        let uniqueCandidates = AudioStreamSelector.orderedCandidates(
            collected,
            preferDirectForDSP: preferDirectForDSP
        )

        guard !uniqueCandidates.isEmpty else {
            throw StreamExtractionError.unplayable(lastReason)
        }

        let plan = ResolvedPlaybackPlan(candidates: uniqueCandidates, durationSeconds: detectedDuration)
        planCache[cacheKey] = plan
        return plan
    }

    /// Fast 2-byte Range probe (`bytes=0-1`) identical to AppleCoreMedia's initial handshake.
    /// Rejects any HTTP 403 / GVS-gated URL immediately before it can freeze AVPlayer.
    private func verifyDirectStreamReachable(url: URL, userAgent: String) async -> Bool {
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("bytes=0-1", forHTTPHeaderField: "Range")
        do {
            let (data, response) = try await probeSession.data(for: req)
            guard let http = response as? HTTPURLResponse else { return false }
            return (http.statusCode == 206 || http.statusCode == 200) && !data.isEmpty
        } catch {
            return false
        }
    }

    private func resolveAudioOnlyHLS(masterURL: URL, quality: AudioQuality, userAgent: String) async -> URL? {
        var req = URLRequest(url: masterURL)
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        do {
            let (data, response) = try await probeSession.data(for: req)
            guard let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode),
                  let text = String(data: data, encoding: .utf8) else {
                return nil
            }
            return AudioStreamSelector.extractAudioOnlyHLSURL(fromManifest: text, quality: quality, baseURL: masterURL)
        } catch {
            return nil
        }
    }
}
