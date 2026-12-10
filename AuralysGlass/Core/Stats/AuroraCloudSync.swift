import Foundation

/// Cross-Device 1-Account Sync (`Aurora Sync Vault`) — identical `AURORA_SYNC_V1:` wire format across Windows, iOS & Android.
enum AuroraCloudSync {
    static let vaultPlaylistTitle = "Aurora Sync Vault"
    static let prefix = "AURORA_SYNC_V1:"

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

    struct CompactPlaylist: Codable, Sendable {
        let id: String
        let title: String
        let createdAt: Int64
        let rpid: String?
        let tracks: [CompactTrack]

        init(
            id: String,
            title: String,
            createdAt: Int64,
            rpid: String? = nil,
            tracks: [CompactTrack]
        ) {
            self.id = id
            self.title = title
            self.createdAt = createdAt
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

    static func buildPayload(from blob: PersistedStatsBlob) -> PayloadV1 {
        let uniqueDays = Array(Set(blob.activeDayKeys)).sorted().suffix(180)
        let totalSecs = Int(blob.trackStats.values.reduce(0.0) { $0 + $1.totalSeconds }.rounded())
        let topStats = blob.trackStats.values
            .sorted {
                if $0.playCount != $1.playCount { return $0.playCount > $1.playCount }
                return $0.totalSeconds > $1.totalSeconds
            }
            .prefix(28)
            .map { st in
                CompactStat(
                    id: st.track.id,
                    t: String(st.track.title.prefix(72)),
                    a: String(st.track.artist.prefix(48)),
                    th: (st.track.thumbnailURL?.absoluteString.count ?? 999) < 180 ? st.track.thumbnailURL?.absoluteString : nil,
                    d: st.track.durationSeconds > 0 ? Int(st.track.durationSeconds.rounded()) : nil,
                    c: max(1, st.playCount),
                    s: max(0, Int(st.totalSeconds.rounded())),
                    lp: Int64(st.lastPlayedAt.timeIntervalSince1970 * 1000)
                )
            }

        let playlists = blob.localPlaylists.prefix(10).map { pl in
            CompactPlaylist(
                id: pl.id,
                title: String(pl.title.prefix(48)),
                createdAt: Int64(pl.createdAt.timeIntervalSince1970 * 1000),
                rpid: pl.remotePlaylistId,
                tracks: pl.tracks.prefix(24).map { t in
                    CompactTrack(
                        id: t.id,
                        t: String(t.title.prefix(72)),
                        a: String(t.artist.prefix(48)),
                        th: (t.thumbnailURL?.absoluteString.count ?? 999) < 180 ? t.thumbnailURL?.absoluteString : nil,
                        d: t.durationSeconds > 0 ? Int(t.durationSeconds.rounded()) : nil
                    )
                }
            )
        }

        return PayloadV1(
            v: 1,
            updatedAt: Int64(Date().timeIntervalSince1970 * 1000),
            activeDayKeys: Array(uniqueDays),
            totalSeconds: max(0, totalSecs),
            topTracks: Array(topStats),
            playlists: Array(playlists)
        )
    }

    static func encode(_ payload: PayloadV1) -> String? {
        let encoder = JSONEncoder()
        let tiers: [(days: Int, tracks: Int, playlists: Int, plTracks: Int, keepThumbs: Bool)] = [
            (180, 28, 10, 24, true),
            (180, 16, 6, 10, true),
            (120, 12, 4, 8, false),
            (90, 8, 3, 5, false),
            (60, 5, 1, 4, false),
            (45, 3, 0, 0, false)
        ]
        for (idx, tier) in tiers.enumerated() {
            let candidate = PayloadV1(
                v: 1,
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
                playlists: payload.playlists.prefix(tier.playlists).map { pl in
                    CompactPlaylist(
                        id: pl.id,
                        title: pl.title,
                        createdAt: pl.createdAt,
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
            )
            if let data = try? encoder.encode(candidate) {
                let encoded = prefix + data.base64EncodedString()
                if encoded.count <= 4600 || idx == tiers.count - 1 {
                    return encoded
                }
            }
        }
        return nil
    }

    static func decode(from rawDescription: String) -> PayloadV1? {
        guard let range = rawDescription.range(of: prefix) else { return nil }
        let remainder = String(rawDescription[range.upperBound...])
        // Tolerate whitespace / line-wrapped Base64 and URL-safe Base64 characters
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
        guard !padded.isEmpty,
              let data = Data(base64Encoded: padded),
              let decoded = try? JSONDecoder().decode(PayloadV1.self, from: data),
              decoded.v == 1 else {
            return nil
        }
        return decoded
    }

    /// Conflict-free deterministic merge across Windows, iOS & Android
    static func merge(local: PersistedStatsBlob, remote: PayloadV1) -> PersistedStatsBlob {
        var next = local
        let mergedDays = Set(local.activeDayKeys).union(remote.activeDayKeys)
        next.activeDayKeys = Array(mergedDays).sorted().suffix(180).map { $0 }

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

        var plMap: [String: LocalPlaylist] = Dictionary(uniqueKeysWithValues: local.localPlaylists.map { ($0.id, $0) })
        for rpl in remote.playlists {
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
            if var existing = plMap[rpl.id] {
                let seen = Set(existing.tracks.map(\.id))
                let extras = expandedTracks.filter { !seen.contains($0.id) }
                existing.tracks.append(contentsOf: extras)
                if existing.remotePlaylistId == nil, let sanitizedRemoteId {
                    existing.remotePlaylistId = sanitizedRemoteId
                    existing.isSyncedWithYTMusic = true
                }
                plMap[rpl.id] = existing
            } else {
                plMap[rpl.id] = LocalPlaylist(
                    id: rpl.id,
                    title: rpl.title,
                    tracks: expandedTracks,
                    isSyncedWithYTMusic: sanitizedRemoteId != nil,
                    remotePlaylistId: sanitizedRemoteId,
                    createdAt: Date(timeIntervalSince1970: Double(rpl.createdAt) / 1000.0)
                )
            }
        }
        next.localPlaylists = plMap.values.sorted { $0.createdAt > $1.createdAt }
        return next
    }
}
