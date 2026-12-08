import Foundation

/// YouTube Music-aligned Smart Shuffle & Queue Curator:
/// - Priority #1: Tracks from the user's YouTube Music listening history (`FEmusic_history`) & Liked Songs (`VLLM`)
///   that share the current track's vibe/radio/artist.
/// - Priority #2: Popular, high-view songs with matching mood/genre from YouTube Music's `RDAMVM` AutoMix radio
///   (filtering out obscure low-view noise & non-music lengths).
/// - Never repeats recently played tracks from the active session.
enum SmartQueueCurator {
    static let minimumPopularPlayCount: Int64 = 80_000
    static let minMusicDurationSeconds: Double = 45
    static let maxMusicDurationSeconds: Double = 660

    private static let vibeKeywords: [String] = [
        "slowed", "sped up", "reverb", "super slowed", "ultra slowed",
        "phonk", "brazilian", "funk", "remix", "mashup", "acoustic", "akustik",
        "lofi", "lo-fi", "live", "indie", "galau", "chill", "nightcore", "synthwave",
        "ballad", "sad", "senja", "rock", "metal", "jazz", "rnb", "r&b",
        "hip hop", "rap", "trap", "edm", "house", "kpop", "jpop", "anime",
        "ost", "dangdut", "koplo", "dj", "jedag", "piano", "orchestra", "instrumental"
    ]

    struct Context: Sendable {
        let seed: Track
        let radioCandidates: [Track]
        let ytMusicHistory: [Track]
        let likedTrackIDs: Set<String>
        let localRecent: [Track]
        let recentlyPlayedSessionIDs: Set<String>
        let allowJitter: Bool

        init(
            seed: Track,
            radioCandidates: [Track],
            ytMusicHistory: [Track],
            likedTrackIDs: Set<String>,
            localRecent: [Track],
            recentlyPlayedSessionIDs: Set<String>,
            allowJitter: Bool = true
        ) {
            self.seed = seed
            self.radioCandidates = radioCandidates
            self.ytMusicHistory = ytMusicHistory
            self.likedTrackIDs = likedTrackIDs
            self.localRecent = localRecent
            self.recentlyPlayedSessionIDs = recentlyPlayedSessionIDs
            self.allowJitter = allowJitter
        }
    }

    static func curateNextTracks(context: Context, limit: Int = 25) -> [Track] {
        let seedID = context.seed.id
        let seedArtists = normalizedArtists(from: context.seed.artist)
        let seedVibes = extractedVibeTags(from: context.seed.title)

        let historyIDs = Set(context.ytMusicHistory.map(\.id))
        let localRecentIDs = Set(context.localRecent.map(\.id))
        let radioOrder = Dictionary(
            context.radioCandidates.enumerated().map { ($0.element.id, $0.offset) },
            uniquingKeysWith: { first, _ in first }
        )
        let radioTopArtists: Set<String> = Set(
            context.radioCandidates.prefix(8).flatMap { normalizedArtists(from: $0.artist) }
        )

        // Merge candidate pool while preserving deterministic insertion order & richest metadata
        var poolByID: [String: Track] = [:]
        var orderedIDs: [String] = []
        func ingest(_ track: Track) {
            guard track.id != seedID, !context.recentlyPlayedSessionIDs.contains(track.id) else { return }
            if let existing = poolByID[track.id] {
                if (existing.playCountEstimate ?? 0) < (track.playCountEstimate ?? 0)
                    || (existing.durationSeconds <= 0 && track.durationSeconds > 0) {
                    poolByID[track.id] = track
                }
            } else {
                poolByID[track.id] = track
                orderedIDs.append(track.id)
            }
        }

        for t in context.radioCandidates { ingest(t) }
        for t in context.ytMusicHistory { ingest(t) }
        for t in context.localRecent { ingest(t) }

        var scored: [(track: Track, score: Double, order: Int)] = []
        for (orderIdx, id) in orderedIDs.enumerated() {
            guard let track = poolByID[id] else { continue }
            let isInYTHistory = historyIDs.contains(track.id)
            let isLiked = context.likedTrackIDs.contains(track.id)
            let isLocalRecent = localRecentIDs.contains(track.id)
            let isFamiliar = isInYTHistory || isLiked || isLocalRecent
            let radioRank = radioOrder[track.id]

            // Filter out non-music clips or obscure low-view noise unless familiar to the user
            if !isFamiliar {
                if track.durationSeconds > 0,
                   track.durationSeconds < minMusicDurationSeconds || track.durationSeconds > maxMusicDurationSeconds {
                    continue
                }
                if let plays = track.playCountEstimate, plays < minimumPopularPlayCount {
                    continue
                }
            }

            let trackArtists = normalizedArtists(from: track.artist)
            let trackVibes = extractedVibeTags(from: track.title)
            let sharesSeedArtist = !seedArtists.isDisjoint(with: trackArtists)
            let sharesRadioArtist = !radioTopArtists.isDisjoint(with: trackArtists)
            let sharesVibeTag = !seedVibes.isEmpty && !seedVibes.isDisjoint(with: trackVibes)

            var score: Double = 0

            // PRIORITY #1: User's YouTube Music listening history & Liked songs matching vibe/radio
            if isInYTHistory && (radioRank != nil || sharesSeedArtist || sharesRadioArtist || sharesVibeTag) {
                score += 1700
            } else if isLiked && (radioRank != nil || sharesSeedArtist || sharesRadioArtist || sharesVibeTag) {
                score += 1550
            } else if isInYTHistory {
                score += 1150
            } else if isLocalRecent && (radioRank != nil || sharesSeedArtist || sharesRadioArtist || sharesVibeTag) {
                score += 1050
            } else if isLiked {
                score += 950
            }

            // PRIORITY #2: Popular, high-view same-vibe hits from YouTube Music RDAMVM radio
            if let rank = radioRank {
                score += max(80.0, 520.0 - Double(rank) * 18.0)
            }

            if let plays = track.playCountEstimate, plays > 0 {
                if plays >= 100_000_000 {
                    score += 480
                } else if plays >= 10_000_000 {
                    score += 360
                } else if plays >= 1_000_000 {
                    score += 240
                } else if plays >= 250_000 {
                    score += 120
                }
            } else if radioRank != nil {
                // YT Music RDAMVM top slots default to popular mainstream matches when metric text is omitted
                score += 180
            }

            if sharesVibeTag {
                score += 160
            }
            if sharesSeedArtist {
                score += 140
            } else if sharesRadioArtist {
                score += 90
            }

            if context.allowJitter {
                score += Double.random(in: -35...35)
            }

            if score > 0 {
                scored.append((track, score, orderIdx))
            }
        }

        scored.sort {
            if $0.score == $1.score {
                return $0.order < $1.order
            }
            return $0.score > $1.score
        }

        // Smooth artist pacing: avoid >2 consecutive songs by the identical primary artist when alternatives exist
        var ordered: [Track] = []
        var remaining = scored.map(\.track)
        var lastArtist = primaryArtistKey(context.seed.artist)
        var consecutiveCount = 1

        while ordered.count < limit && !remaining.isEmpty {
            if let pickIdx = remaining.firstIndex(where: { candidate in
                let key = primaryArtistKey(candidate.artist)
                return !(key == lastArtist && consecutiveCount >= 2)
            }) {
                let chosen = remaining.remove(at: pickIdx)
                let key = primaryArtistKey(chosen.artist)
                if key == lastArtist {
                    consecutiveCount += 1
                } else {
                    lastArtist = key
                    consecutiveCount = 1
                }
                ordered.append(chosen)
            } else {
                ordered.append(remaining.removeFirst())
            }
        }

        return ordered
    }

    /// Reorders an existing playlist/queue intelligently when the user activates Shuffle:
    /// puts familiar history/liked tracks & high-view popular tracks matching the current song's vibe upfront.
    static func smartShuffleQueue(
        tracks: [Track],
        currentTrack: Track?,
        ytMusicHistory: [Track],
        likedTrackIDs: Set<String>,
        recentlyPlayedSessionIDs: Set<String>
    ) -> [Track] {
        guard tracks.count > 1 else { return tracks }
        let seed = currentTrack ?? tracks[0]
        let remaining = tracks.filter { $0.id != seed.id }

        let historyIDs = Set(ytMusicHistory.map(\.id))
        let seedArtists = normalizedArtists(from: seed.artist)
        let seedVibes = extractedVibeTags(from: seed.title)

        let scored: [(track: Track, score: Double)] = remaining.map { track in
            var score: Double = 0
            if historyIDs.contains(track.id) { score += 520 }
            if likedTrackIDs.contains(track.id) { score += 420 }
            if !seedArtists.isDisjoint(with: normalizedArtists(from: track.artist)) { score += 160 }
            if !seedVibes.isEmpty && !seedVibes.isDisjoint(with: extractedVibeTags(from: track.title)) { score += 180 }
            if let plays = track.playCountEstimate, plays >= 1_000_000 {
                score += min(320, log10(Double(plays)) * 42.0)
            }
            if recentlyPlayedSessionIDs.contains(track.id) {
                score -= 900
            }
            // Mild organic shuffle spread so each shuffle tap feels fresh while keeping vibe & priority intact
            score += Double.random(in: -140...140)
            return (track, score)
        }

        let orderedTail = scored.sorted { $0.score > $1.score }.map(\.track)
        return [seed] + orderedTail
    }

    /// Spotify-style Smart Shuffle Interleaver for Playlists:
    /// Keeps every shuffled playlist track intact and weaves vibe-matched recommendations
    /// every `interval` songs, returning both the combined queue tail and the injected track IDs.
    static func interleaveSmartRecommendations(
        playlistTail: [Track],
        recommendations: [Track],
        every interval: Int = 2
    ) -> (tracks: [Track], injectedIDs: Set<String>) {
        let step = max(1, interval)
        let existingIDs = Set(playlistTail.map(\.id))
        let freshRecs = recommendations.filter { !existingIDs.contains($0.id) }
        guard !freshRecs.isEmpty else {
            return (playlistTail, [])
        }
        guard !playlistTail.isEmpty else {
            return (freshRecs, Set(freshRecs.map(\.id)))
        }

        var combined: [Track] = []
        var injected = Set<String>()
        var recIndex = 0

        for (idx, track) in playlistTail.enumerated() {
            combined.append(track)
            if (idx + 1) % step == 0, recIndex < freshRecs.count {
                let rec = freshRecs[recIndex]
                combined.append(rec)
                injected.insert(rec.id)
                recIndex += 1
            }
        }
        // Handle 1-track tails (e.g., 2-song playlist) so Smart Shuffle still weaves at least 1 recommendation!
        if recIndex == 0, let firstRec = freshRecs.first {
            combined.append(firstRec)
            injected.insert(firstRec.id)
        }
        return (combined, injected)
    }

    // MARK: - Helpers

    private static func normalizedArtists(from raw: String) -> Set<String> {
        let separators = CharacterSet(charactersIn: ",&•·")
        let parts = raw
            .lowercased()
            .replacingOccurrences(of: " feat. ", with: ",")
            .replacingOccurrences(of: " ft. ", with: ",")
            .replacingOccurrences(of: " x ", with: ",")
            .components(separatedBy: separators)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.count >= 2 && $0 != "youtube music" }
        return Set(parts)
    }

    private static func primaryArtistKey(_ raw: String) -> String {
        normalizedArtists(from: raw).sorted().first ?? raw.lowercased()
    }

    private static func extractedVibeTags(from title: String) -> Set<String> {
        let lower = title.lowercased()
        let wordTokens = Set(
            lower.components(separatedBy: CharacterSet.alphanumerics.inverted)
                .filter { !$0.isEmpty }
        )
        return Set(vibeKeywords.filter { kw in
            if kw.contains(" ") || kw.contains("-") || kw.contains("&") {
                return lower.contains(kw)
            }
            return wordTokens.contains(kw)
        })
    }
}
