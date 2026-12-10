import Foundation

/// Cross-Device 1-Account Sync (`Aurora Sync Vault`) — identical `AURORA_SYNC_V2:` wire format across Windows, iOS & Android.
/// Encoding: UTF-8 JSON (`PayloadV2`) -> Raw Deflate (RFC 1951 via Apple `.zlib`) -> Base64 -> `"AURORA_SYNC_V2:"`.
/// Decoding seamlessly supports both `AURORA_SYNC_V2:` and legacy uncompressed `AURORA_SYNC_V1:`.
enum AuroraCloudSync {
    static let vaultPlaylistTitle = "Aurora Sync Vault"
    static let prefixV2 = "AURORA_SYNC_V2:"
    static let prefixV1 = "AURORA_SYNC_V1:"
    /// Legacy alias kept for backward compatibility with existing callers/tests.
    static let prefix = prefixV1

    struct CompactTrack: Codable, Sendable {
        let id: String
        let t: String
        let a: String
        let th: String?
        let d: Int?
    }

    struct CompactStat: Codable, Sendable {
        let id: String
        let t: String
        let a: String
        let th: String?
        let d: Int?
        let c: Int
        let s: Int
        let lp: Int64
    }

    struct CompactHistory: Codable, Sendable {
        let id: String
        let t: String
        let a: String
        let th: String?
        let d: Int?
        let pa: Int64
        let ls: Int
    }

    struct CompactPlaylist: Codable, Sendable {
        let id: String
        let title: String
        let createdAt: Int64
        let updatedAt: Int64?
        let rpid: String?
        let tracks: [CompactTrack]

        init(
            id: String,
            title: String,
            createdAt: Int64,
            updatedAt: Int64? = nil,
            rpid: String? = nil,
            tracks: [CompactTrack]
        ) {
            self.id = id
            self.title = title
            self.createdAt = createdAt
            self.updatedAt = updatedAt
            self.rpid = rpid
            self.tracks = tracks
        }
    }

    struct PayloadV1: Codable, Sendable {
        let v: Int
        let updatedAt: Int64
        let activeDayKeys: [String]
        let totalSeconds: Int
        let topTracks: [CompactStat]
        let playlists: [CompactPlaylist]
    }

    struct PayloadV2: Codable, Sendable {
        let v: Int
        let updatedAt: Int64
        let activeDayKeys: [String]
        let totalSeconds: Int
        let topTracks: [CompactStat]
        let history: [CompactHistory]
        let playlists: [CompactPlaylist]
        let deletedPlaylistIds: [String]
        let removedPlaylistTracks: [String: [String]]

        init(
            v: Int = 2,
            updatedAt: Int64,
            activeDayKeys: [String],
            totalSeconds: Int,
            topTracks: [CompactStat],
            history: [CompactHistory],
            playlists: [CompactPlaylist],
            deletedPlaylistIds: [String] = [],
            removedPlaylistTracks: [String: [String]] = [:]
        ) {
            self.v = v
            self.updatedAt = updatedAt
            self.activeDayKeys = activeDayKeys
            self.totalSeconds = totalSeconds
            self.topTracks = topTracks
            self.history = history
            self.playlists = playlists
            self.deletedPlaylistIds = deletedPlaylistIds
            self.removedPlaylistTracks = removedPlaylistTracks
        }

        enum CodingKeys: String, CodingKey {
            case v, updatedAt, activeDayKeys, totalSeconds, topTracks, history, playlists, deletedPlaylistIds, removedPlaylistTracks
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.v = try c.decode(Int.self, forKey: .v)
            self.updatedAt = try c.decodeIfPresent(Int64.self, forKey: .updatedAt) ?? 0
            self.activeDayKeys = try c.decodeIfPresent([String].self, forKey: .activeDayKeys) ?? []
            self.totalSeconds = try c.decodeIfPresent(Int.self, forKey: .totalSeconds) ?? 0
            self.topTracks = try c.decodeIfPresent([CompactStat].self, forKey: .topTracks) ?? []
            self.history = try c.decodeIfPresent([CompactHistory].self, forKey: .history) ?? []
            self.playlists = try c.decodeIfPresent([CompactPlaylist].self, forKey: .playlists) ?? []
            self.deletedPlaylistIds = try c.decodeIfPresent([String].self, forKey: .deletedPlaylistIds) ?? []
            self.removedPlaylistTracks = try c.decodeIfPresent([String: [String]].self, forKey: .removedPlaylistTracks) ?? [:]
        }
    }

    // MARK: - Identical Cross-OS Streak Formula

    /// Exact consecutive streak count matching Android & Windows.
    /// Returns `0` when empty or broken (never forces `max(1, ...)`).
    static func computeStreakFromDayKeys(_ dayKeys: Set<String>, todayKey: String) -> Int {
        guard !dayKeys.isEmpty, let todayDate = parseDayKeyUTC(todayKey) else { return 0 }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt

        let startDate: Date
        if dayKeys.contains(todayKey) {
            startDate = todayDate
        } else if let yesterday = cal.date(byAdding: .day, value: -1, to: todayDate),
                  dayKeys.contains(formatDayKeyUTC(yesterday)) {
            startDate = yesterday
        } else {
            return 0
        }

        var count = 0
        var cursor = startDate
        while dayKeys.contains(formatDayKeyUTC(cursor)) {
            count += 1
            guard let prev = cal.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = prev
        }
        return count
    }

    private static func parseDayKeyUTC(_ key: String) -> Date? {
        let parts = key.split(separator: "-")
        guard parts.count == 3,
              let year = Int(parts[0]),
              let month = Int(parts[1]),
              let day = Int(parts[2]) else {
            return nil
        }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = day
        comps.hour = 12
        return cal.date(from: comps)
    }

    private static func formatDayKeyUTC(_ date: Date) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        let comps = cal.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", comps.year ?? 1970, comps.month ?? 1, comps.day ?? 1)
    }

    // MARK: - Build, Encode (V2 Raw Deflate) & Decode (V2 + Legacy V1)

    static func buildPayload(from blob: PersistedStatsBlob) -> PayloadV2 {
        let uniqueDays = Array(Set(blob.activeDayKeys)).sorted().suffix(365)
        let totalSecs = Int(blob.trackStats.values.reduce(0.0) { $0 + $1.totalSeconds }.rounded())

        let topStats = blob.trackStats.values
            .sorted {
                if $0.playCount != $1.playCount { return $0.playCount > $1.playCount }
                return $0.totalSeconds > $1.totalSeconds
            }
            .prefix(60)
            .map { st in
                CompactStat(
                    id: st.track.id,
                    t: String(st.track.title.prefix(72)),
                    a: String(st.track.artist.prefix(48)),
                    th: compactThumb(st.track.thumbnailURL),
                    d: st.track.durationSeconds > 0 ? Int(st.track.durationSeconds.rounded()) : nil,
                    c: max(1, st.playCount),
                    s: max(0, Int(st.totalSeconds.rounded())),
                    lp: Int64((st.lastPlayedAt.timeIntervalSince1970 * 1000).rounded())
                )
            }

        let compactHistory = blob.history
            .sorted { $0.playedAt > $1.playedAt }
            .prefix(60)
            .map { entry in
                CompactHistory(
                    id: entry.track.id,
                    t: String(entry.track.title.prefix(72)),
                    a: String(entry.track.artist.prefix(48)),
                    th: compactThumb(entry.track.thumbnailURL),
                    d: entry.track.durationSeconds > 0 ? Int(entry.track.durationSeconds.rounded()) : nil,
                    pa: Int64((entry.playedAt.timeIntervalSince1970 * 1000).rounded()),
                    ls: max(1, Int(entry.listenedSeconds.rounded()))
                )
            }

        let playlists = blob.localPlaylists.prefix(24).map { pl in
            CompactPlaylist(
                id: pl.id,
                title: String(pl.title.prefix(56)),
                createdAt: Int64((pl.createdAt.timeIntervalSince1970 * 1000).rounded()),
                updatedAt: pl.updatedAt.map { Int64(($0.timeIntervalSince1970 * 1000).rounded()) },
                rpid: pl.remotePlaylistId,
                tracks: pl.tracks.prefix(60).map { t in
                    CompactTrack(
                        id: t.id,
                        t: String(t.title.prefix(72)),
                        a: String(t.artist.prefix(48)),
                        th: compactThumb(t.thumbnailURL),
                        d: t.durationSeconds > 0 ? Int(t.durationSeconds.rounded()) : nil
                    )
                }
            )
        }

        let deletedIds = Array(Set(blob.deletedPlaylistIds)).sorted().suffix(80)
        var removedMap: [String: [String]] = [:]
        let activePlIds = Set(playlists.map(\.id))
        for (plId, trackIds) in blob.removedPlaylistTracks where activePlIds.contains(plId) {
            let unique = Array(Set(trackIds)).sorted().suffix(80)
            if !unique.isEmpty {
                removedMap[plId] = Array(unique)
            }
        }

        return PayloadV2(
            v: 2,
            updatedAt: Int64((Date().timeIntervalSince1970 * 1000).rounded()),
            activeDayKeys: Array(uniqueDays),
            totalSeconds: max(0, totalSecs),
            topTracks: Array(topStats),
            history: Array(compactHistory),
            playlists: Array(playlists),
            deletedPlaylistIds: Array(deletedIds),
            removedPlaylistTracks: removedMap
        )
    }

    static func encode(_ payload: PayloadV2) -> String? {
        let encoder = JSONEncoder()
        let tiers: [(days: Int, tracks: Int, history: Int, playlists: Int, plTracks: Int, keepThumbs: Bool)] = [
            (365, 60, 60, 24, 60, true),
            (365, 45, 50, 18, 40, true),
            (240, 32, 36, 14, 28, false),
            (180, 20, 24, 10, 18, false),
            (120, 12, 12, 6, 10, false),
            (90, 6, 6, 2, 6, false),
            (60, 3, 3, 0, 0, false)
        ]

        for (idx, tier) in tiers.enumerated() {
            let slicedPlaylists = payload.playlists.prefix(tier.playlists).map { pl in
                CompactPlaylist(
                    id: pl.id,
                    title: pl.title,
                    createdAt: pl.createdAt,
                    updatedAt: pl.updatedAt,
                    rpid: pl.rpid,
                    tracks: pl.tracks.prefix(tier.plTracks).map {
                        CompactTrack(
                            id: $0.id, t: $0.t, a: $0.a,
                            th: tier.keepThumbs ? $0.th : nil,
                            d: $0.d
                        )
                    }
                )
            }
            let keptPlaylistIds = Set(slicedPlaylists.map(\.id))
            let filteredRemoved = payload.removedPlaylistTracks.filter { keptPlaylistIds.contains($0.key) }

            let candidate = PayloadV2(
                v: 2,
                updatedAt: payload.updatedAt,
                activeDayKeys: Array(payload.activeDayKeys.suffix(tier.days)),
                totalSeconds: payload.totalSeconds,
                topTracks: payload.topTracks.prefix(tier.tracks).map {
                    CompactStat(
                        id: $0.id, t: $0.t, a: $0.a,
                        th: tier.keepThumbs ? $0.th : nil,
                        d: $0.d, c: $0.c, s: $0.s, lp: $0.lp
                    )
                },
                history: payload.history.prefix(tier.history).map {
                    CompactHistory(
                        id: $0.id, t: $0.t, a: $0.a,
                        th: tier.keepThumbs ? $0.th : nil,
                        d: $0.d, pa: $0.pa, ls: $0.ls
                    )
                },
                playlists: slicedPlaylists,
                deletedPlaylistIds: Array(payload.deletedPlaylistIds.suffix(60)),
                removedPlaylistTracks: filteredRemoved
            )

            guard let jsonData = try? encoder.encode(candidate),
                  let compressed = try? (jsonData as NSData).compressed(using: .zlib) as Data else {
                continue
            }
            let encoded = prefixV2 + compressed.base64EncodedString()
            if encoded.count <= 4600 || idx == tiers.count - 1 {
                return encoded
            }
        }
        return nil
    }

    static func decode(from rawDescription: String) -> PayloadV2? {
        if let v2Data = extractBase64Data(from: rawDescription, marker: prefixV2),
           let decompressed = try? (v2Data as NSData).decompressed(using: .zlib) as Data,
           let decoded = try? JSONDecoder().decode(PayloadV2.self, from: decompressed),
           decoded.v == 2 {
            return decoded
        }

        // Backward-compatible legacy AURORA_SYNC_V1: decoder (uncompressed JSON)
        if let v1Data = extractBase64Data(from: rawDescription, marker: prefixV1),
           let legacy = try? JSONDecoder().decode(PayloadV1.self, from: v1Data),
           legacy.v == 1 {
            return PayloadV2(
                v: 2,
                updatedAt: legacy.updatedAt,
                activeDayKeys: legacy.activeDayKeys,
                totalSeconds: legacy.totalSeconds,
                topTracks: legacy.topTracks,
                history: [],
                playlists: legacy.playlists,
                deletedPlaylistIds: [],
                removedPlaylistTracks: [:]
            )
        }

        return nil
    }

    // MARK: - Conflict-Free Deterministic Cross-OS Merge

    static func merge(local: PersistedStatsBlob, remote: PayloadV2) -> PersistedStatsBlob {
        var next = local

        // 1. Active day keys (streak source of truth across iOS, Android & Windows)
        let mergedDays = Set(local.activeDayKeys).union(remote.activeDayKeys)
        next.activeDayKeys = Array(mergedDays).sorted().suffix(365).map { $0 }

        // 2. Track play statistics
        for rt in remote.topTracks {
            let remoteDate = Date(timeIntervalSince1970: Double(rt.lp) / 1000.0)
            if var existing = next.trackStats[rt.id] {
                existing.playCount = max(existing.playCount, rt.c)
                existing.totalSeconds = max(existing.totalSeconds, Double(rt.s))
                existing.lastPlayedAt = max(existing.lastPlayedAt, remoteDate)
                next.trackStats[rt.id] = existing
            } else {
                let track = Track(
                    id: rt.id,
                    title: rt.t,
                    artist: rt.a,
                    durationSeconds: Double(rt.d ?? 0),
                    thumbnailURL: rt.th.flatMap(URL.init(string:))
                )
                next.trackStats[rt.id] = TrackPlayStat(
                    track: track,
                    playCount: max(1, rt.c),
                    totalSeconds: Double(max(0, rt.s)),
                    lastPlayedAt: remoteDate
                )
            }
        }

        // 3. Play history merge deduplicated by (trackId, minuteBucket), sorted descending, capped to 400 locally
        let remoteHistoryEntries: [PlayHistoryEntry] = remote.history.map { h in
            let track = Track(
                id: h.id,
                title: h.t,
                artist: h.a,
                durationSeconds: Double(h.d ?? 0),
                thumbnailURL: h.th.flatMap(URL.init(string:))
            )
            return PlayHistoryEntry(
                id: "sync_\(h.id)_\(h.pa)",
                track: track,
                playedAt: Date(timeIntervalSince1970: Double(h.pa) / 1000.0),
                listenedSeconds: Double(max(1, h.ls))
            )
        }
        next.history = mergeHistory(local: local.history, remote: remoteHistoryEntries, limit: 400)

        // 4. Playlists + deletion/removal tombstones
        let mergedDeletedIds = Set(local.deletedPlaylistIds).union(remote.deletedPlaylistIds)
        var mergedRemovedMap: [String: Set<String>] = [:]
        for (plId, ids) in local.removedPlaylistTracks {
            mergedRemovedMap[plId, default: []].formUnion(ids)
        }
        for (plId, ids) in remote.removedPlaylistTracks {
            mergedRemovedMap[plId, default: []].formUnion(ids)
        }

        var plMap: [String: LocalPlaylist] = [:]
        for pl in local.localPlaylists where !mergedDeletedIds.contains(pl.id) {
            plMap[pl.id] = pl
        }

        for rpl in remote.playlists where !mergedDeletedIds.contains(rpl.id) {
            let expandedTracks = rpl.tracks.map {
                Track(
                    id: $0.id,
                    title: $0.t,
                    artist: $0.a,
                    durationSeconds: Double($0.d ?? 0),
                    thumbnailURL: $0.th.flatMap(URL.init(string:))
                )
            }
            let sanitizedRemoteId = (rpl.rpid?.isEmpty == false) ? rpl.rpid : nil
            let remoteCreated = Date(timeIntervalSince1970: Double(rpl.createdAt) / 1000.0)
            let remoteUpdated = rpl.updatedAt.map { Date(timeIntervalSince1970: Double($0) / 1000.0) }
            let remoteRemovedSet = Set(remote.removedPlaylistTracks[rpl.id] ?? [])
            let localRemovedSet = Set(local.removedPlaylistTracks[rpl.id] ?? [])

            if var existing = plMap[rpl.id] {
                let localUpdated = existing.updatedAt ?? existing.createdAt
                let effectiveRemoteUpdated = remoteUpdated ?? remoteCreated
                let remoteIsNewer = effectiveRemoteUpdated > localUpdated
                let localIsNewer = localUpdated > effectiveRemoteUpdated

                // If remote is newer and explicitly contains a track without a remote tombstone, treat as re-added
                if remoteIsNewer {
                    if !rpl.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        existing.title = rpl.title
                    }
                    for track in expandedTracks where !remoteRemovedSet.contains(track.id) {
                        mergedRemovedMap[rpl.id]?.remove(track.id)
                    }
                    existing.updatedAt = effectiveRemoteUpdated
                } else if localIsNewer {
                    // Local is strictly newer: tracks kept locally (without a local tombstone) clear older remote tombstones
                    for track in existing.tracks where !localRemovedSet.contains(track.id) {
                        mergedRemovedMap[rpl.id]?.remove(track.id)
                    }
                } else {
                    // Tie on timestamps: only clear if neither side tombstoned the track
                    for track in existing.tracks where !localRemovedSet.contains(track.id) && !remoteRemovedSet.contains(track.id) {
                        mergedRemovedMap[rpl.id]?.remove(track.id)
                    }
                }

                let tombstones = mergedRemovedMap[rpl.id] ?? []
                existing.tracks.removeAll { tombstones.contains($0.id) }
                let seen = Set(existing.tracks.map(\.id))
                let extras = expandedTracks.filter { !seen.contains($0.id) && !tombstones.contains($0.id) }
                existing.tracks.append(contentsOf: extras)

                if existing.remotePlaylistId == nil, let sanitizedRemoteId {
                    existing.remotePlaylistId = sanitizedRemoteId
                    existing.isSyncedWithYTMusic = true
                }
                plMap[rpl.id] = existing
            } else {
                let tombstones = mergedRemovedMap[rpl.id] ?? []
                let filteredTracks = expandedTracks.filter { !tombstones.contains($0.id) }
                plMap[rpl.id] = LocalPlaylist(
                    id: rpl.id,
                    title: rpl.title,
                    tracks: filteredTracks,
                    isSyncedWithYTMusic: sanitizedRemoteId != nil,
                    remotePlaylistId: sanitizedRemoteId,
                    createdAt: remoteCreated,
                    updatedAt: remoteUpdated
                )
            }
        }

        // Apply remote track removals even to local-only playlists present in remote tombstones
        for (plId, var existing) in plMap {
            if let tombstones = mergedRemovedMap[plId], !tombstones.isEmpty {
                existing.tracks.removeAll { tombstones.contains($0.id) }
                plMap[plId] = existing
            }
        }

        next.localPlaylists = plMap.values.sorted { $0.createdAt > $1.createdAt }
        next.deletedPlaylistIds = Array(mergedDeletedIds).sorted().suffix(120).map { $0 }

        var finalRemoved: [String: [String]] = [:]
        for (plId, set) in mergedRemovedMap where !mergedDeletedIds.contains(plId) && !set.isEmpty {
            finalRemoved[plId] = Array(set).sorted().suffix(200).map { $0 }
        }
        next.removedPlaylistTracks = finalRemoved
        return next
    }

    // MARK: - Internal Helpers

    private struct HistoryBucketKey: Hashable {
        let trackId: String
        let minuteBucket: Int64
    }

    static func mergeHistory(
        local: [PlayHistoryEntry],
        remote: [PlayHistoryEntry],
        limit: Int = 400
    ) -> [PlayHistoryEntry] {
        var byBucket: [HistoryBucketKey: PlayHistoryEntry] = [:]
        for entry in local + remote {
            let bucket = Int64(floor(entry.playedAt.timeIntervalSince1970 / 60.0))
            let key = HistoryBucketKey(trackId: entry.track.id, minuteBucket: bucket)
            if let existing = byBucket[key] {
                let preferNew: Bool
                if entry.listenedSeconds != existing.listenedSeconds {
                    preferNew = entry.listenedSeconds > existing.listenedSeconds
                } else if entry.playedAt != existing.playedAt {
                    preferNew = entry.playedAt > existing.playedAt
                } else {
                    preferNew = (existing.track.thumbnailURL == nil && entry.track.thumbnailURL != nil)
                }
                if preferNew {
                    byBucket[key] = entry
                }
            } else {
                byBucket[key] = entry
            }
        }
        return byBucket.values
            .sorted { $0.playedAt > $1.playedAt }
            .prefix(limit)
            .map { $0 }
    }

    private static func compactThumb(_ url: URL?) -> String? {
        guard let raw = url?.absoluteString, raw.count < 180 else { return nil }
        return raw
    }

    private static func extractBase64Data(from rawDescription: String, marker: String) -> Data? {
        guard let range = rawDescription.range(of: marker) else { return nil }
        let remainder = String(rawDescription[range.upperBound...])
        var b64Chars = ""
        for ch in remainder {
            if ch.isWhitespace { continue }
            if ch.isASCII && (ch.isLetter || ch.isNumber || ch == "+" || ch == "/" || ch == "=" || ch == "-" || ch == "_") {
                b64Chars.append(ch)
            } else {
                break
            }
        }
        let normalized = b64Chars
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let padCount = (4 - (normalized.count % 4)) % 4
        let padded = normalized + String(repeating: "=", count: padCount)
        guard !padded.isEmpty else { return nil }
        return Data(base64Encoded: padded)
    }
}
