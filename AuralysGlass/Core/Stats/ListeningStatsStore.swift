import Foundation
import Observation

struct PersistedStatsBlob: Codable, Sendable {
    var history: [PlayHistoryEntry]
    var trackStats: [String: TrackPlayStat]
    var activeDayKeys: [String] // "yyyy-MM-dd"
    var localPlaylists: [LocalPlaylist]
    var deletedPlaylistIds: [String]
    var removedPlaylistTracks: [String: [String]]

    init(
        history: [PlayHistoryEntry],
        trackStats: [String: TrackPlayStat],
        activeDayKeys: [String],
        localPlaylists: [LocalPlaylist],
        deletedPlaylistIds: [String] = [],
        removedPlaylistTracks: [String: [String]] = [:]
    ) {
        self.history = history
        self.trackStats = trackStats
        self.activeDayKeys = activeDayKeys
        self.localPlaylists = localPlaylists
        self.deletedPlaylistIds = deletedPlaylistIds
        self.removedPlaylistTracks = removedPlaylistTracks
    }

    enum CodingKeys: String, CodingKey {
        case history, trackStats, activeDayKeys, localPlaylists, deletedPlaylistIds, removedPlaylistTracks
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.history = try c.decodeIfPresent([PlayHistoryEntry].self, forKey: .history) ?? []
        self.trackStats = try c.decodeIfPresent([String: TrackPlayStat].self, forKey: .trackStats) ?? [:]
        self.activeDayKeys = try c.decodeIfPresent([String].self, forKey: .activeDayKeys) ?? []
        self.localPlaylists = try c.decodeIfPresent([LocalPlaylist].self, forKey: .localPlaylists) ?? []
        self.deletedPlaylistIds = try c.decodeIfPresent([String].self, forKey: .deletedPlaylistIds) ?? []
        self.removedPlaylistTracks = try c.decodeIfPresent([String: [String]].self, forKey: .removedPlaylistTracks) ?? [:]
    }
}

actor ListeningStatsStorageActor {
    private let fileURL: URL
    private var blob: PersistedStatsBlob

    init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let folder = docs.appendingPathComponent("AuroraStats", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        self.fileURL = folder.appendingPathComponent("aurora_stats_v2.json")
        self.blob = Self.loadSynchronously(from: fileURL)
    }

    func snapshot() -> PersistedStatsBlob {
        blob
    }

    func recordPlay(track: Track, listenedSeconds: Double = 30, dayKey: String) -> PersistedStatsBlob {
        let entry = PlayHistoryEntry(
            id: UUID().uuidString,
            track: track,
            playedAt: Date(),
            listenedSeconds: max(listenedSeconds, 1)
        )
        blob.history.insert(entry, at: 0)
        if blob.history.count > 400 {
            blob.history = Array(blob.history.prefix(400))
        }

        if var existing = blob.trackStats[track.id] {
            existing.playCount += 1
            existing.totalSeconds += max(listenedSeconds, 1)
            existing.lastPlayedAt = Date()
            blob.trackStats[track.id] = existing
        } else {
            blob.trackStats[track.id] = TrackPlayStat(
                track: track,
                playCount: 1,
                totalSeconds: max(listenedSeconds, 1),
                lastPlayedAt: Date()
            )
        }

        if !blob.activeDayKeys.contains(dayKey) {
            blob.activeDayKeys.append(dayKey)
            blob.activeDayKeys.sort()
        }

        persist()
        return blob
    }

    func addListenedSeconds(_ extraSeconds: Double, forTrackID trackID: String) -> PersistedStatsBlob {
        guard extraSeconds >= 1.0 else { return blob }
        if var existing = blob.trackStats[trackID] {
            existing.totalSeconds += extraSeconds
            blob.trackStats[trackID] = existing
        }
        if let first = blob.history.first, first.track.id == trackID {
            blob.history[0] = PlayHistoryEntry(
                id: first.id,
                track: first.track,
                playedAt: first.playedAt,
                listenedSeconds: first.listenedSeconds + extraSeconds
            )
        }
        persist()
        return blob
    }

    func addLocalPlaylist(_ playlist: LocalPlaylist) -> PersistedStatsBlob {
        // Clear deletion tombstone if a playlist with this ID is explicitly re-created
        blob.deletedPlaylistIds.removeAll { $0 == playlist.id }
        blob.localPlaylists.removeAll { $0.id == playlist.id }
        var stamped = playlist
        if stamped.updatedAt == nil {
            stamped.updatedAt = Date()
        }
        blob.localPlaylists.insert(stamped, at: 0)
        persist()
        return blob
    }

    func renamePlaylist(id: String, newTitle: String) -> PersistedStatsBlob {
        let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let idx = blob.localPlaylists.firstIndex(where: { $0.id == id }) else {
            return blob
        }
        blob.localPlaylists[idx].title = trimmed
        blob.localPlaylists[idx].updatedAt = Date()
        persist()
        return blob
    }

    func addTrack(_ track: Track, toPlaylistID id: String) -> PersistedStatsBlob {
        guard let idx = blob.localPlaylists.firstIndex(where: { $0.id == id }) else {
            return blob
        }
        // Clear any prior removal tombstone when user explicitly re-adds this track
        if var removed = blob.removedPlaylistTracks[id] {
            removed.removeAll { $0 == track.id }
            if removed.isEmpty {
                blob.removedPlaylistTracks.removeValue(forKey: id)
            } else {
                blob.removedPlaylistTracks[id] = removed
            }
        }
        if !blob.localPlaylists[idx].tracks.contains(where: { $0.id == track.id }) {
            blob.localPlaylists[idx].tracks.append(track)
            blob.localPlaylists[idx].updatedAt = Date()
            persist()
        }
        return blob
    }

    func removeTrack(trackID: String, fromPlaylistID id: String) -> PersistedStatsBlob {
        guard let idx = blob.localPlaylists.firstIndex(where: { $0.id == id }) else {
            return blob
        }
        let beforeCount = blob.localPlaylists[idx].tracks.count
        blob.localPlaylists[idx].tracks.removeAll { $0.id == trackID }
        guard blob.localPlaylists[idx].tracks.count != beforeCount else { return blob }

        blob.localPlaylists[idx].updatedAt = Date()
        var removed = blob.removedPlaylistTracks[id] ?? []
        if !removed.contains(trackID) {
            removed.append(trackID)
            blob.removedPlaylistTracks[id] = Array(removed.suffix(200))
        }
        persist()
        return blob
    }

    func moveTracks(inPlaylistID id: String, fromOffsets source: IndexSet, toOffset destination: Int) -> PersistedStatsBlob {
        guard let idx = blob.localPlaylists.firstIndex(where: { $0.id == id }) else {
            return blob
        }
        Self.moveElements(&blob.localPlaylists[idx].tracks, fromOffsets: source, toOffset: destination)
        blob.localPlaylists[idx].updatedAt = Date()
        persist()
        return blob
    }

    private static func moveElements<T>(_ array: inout [T], fromOffsets source: IndexSet, toOffset destination: Int) {
        let validIndices = source.filter { array.indices.contains($0) }.sorted()
        guard !validIndices.isEmpty else { return }
        let moving = validIndices.map { array[$0] }
        let removedBeforeDest = validIndices.filter { $0 < destination }.count
        for index in validIndices.reversed() {
            array.remove(at: index)
        }
        let insertAt = max(0, min(destination - removedBeforeDest, array.count))
        array.insert(contentsOf: moving, at: insertAt)
    }

    func deleteLocalPlaylist(id: String) -> PersistedStatsBlob {
        blob.localPlaylists.removeAll { $0.id == id }
        if !blob.deletedPlaylistIds.contains(id) {
            blob.deletedPlaylistIds.append(id)
            if blob.deletedPlaylistIds.count > 120 {
                blob.deletedPlaylistIds = Array(blob.deletedPlaylistIds.suffix(120))
            }
        }
        blob.removedPlaylistTracks.removeValue(forKey: id)
        persist()
        return blob
    }

    func clearHistory() -> PersistedStatsBlob {
        blob.history.removeAll()
        persist()
        return blob
    }

    func mergeCloudPayload(_ remote: AuroraCloudSync.PayloadV2) -> PersistedStatsBlob {
        blob = AuroraCloudSync.merge(local: blob, remote: remote)
        persist()
        return blob
    }

    func exportJSONData() -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try? encoder.encode(blob)
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(blob) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }

    private static func loadSynchronously(from url: URL) -> PersistedStatsBlob {
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(PersistedStatsBlob.self, from: data) else {
            return PersistedStatsBlob(history: [], trackStats: [:], activeDayKeys: [], localPlaylists: [])
        }
        return decoded
    }
}

/// Manages Aurora's Metrolist-grade Listening Streak, History, Top Songs/Artists Recap, and Local Playlists.
@Observable
@MainActor
final class ListeningStatsManager {
    private(set) var history: [PlayHistoryEntry] = []
    private(set) var trackStats: [TrackPlayStat] = []
    private(set) var streakDays: Int = 0
    private(set) var listenedToday: Bool = false
    private(set) var localPlaylists: [LocalPlaylist] = []
    private(set) var lastCloudSyncDate: Date?
    private(set) var isSyncingCloudVault = false

    private let storage = ListeningStatsStorageActor()
    private var vaultPlaylistId: String?
    private var needsFollowUpSync = false
    var onLocalStatsMutated: (() -> Void)?

    var topTracks: [TrackPlayStat] {
        trackStats.sorted {
            if $0.playCount != $1.playCount { return $0.playCount > $1.playCount }
            return $0.lastPlayedAt > $1.lastPlayedAt
        }
    }

    var topArtists: [(artist: String, playCount: Int, artworkURL: URL?)] {
        var counts: [String: (Int, URL?)] = [:]
        for stat in trackStats {
            let primary = stat.track.artist.components(separatedBy: ",").first?.trimmingCharacters(in: .whitespaces) ?? stat.track.artist
            let prev = counts[primary] ?? (0, stat.track.thumbnailURL)
            counts[primary] = (prev.0 + stat.playCount, prev.1 ?? stat.track.thumbnailURL)
        }
        return counts
            .map { (artist: $0.key, playCount: $0.value.0, artworkURL: $0.value.1) }
            .sorted { $0.playCount > $1.playCount }
    }

    var totalMinutesListened: Int {
        let secs = trackStats.reduce(0.0) { $0 + $1.totalSeconds }
        return max(0, Int(secs / 60.0))
    }

    var weeklyTopTracks: [Track] {
        let cutoff = Calendar.current.date(byAdding: .day, value: -7, to: Date()) ?? Date()
        return rankTracksSince(cutoff)
    }

    var monthlyTopTracks: [Track] {
        let cutoff = Calendar.current.date(byAdding: .day, value: -30, to: Date()) ?? Date()
        return rankTracksSince(cutoff)
    }

    init() {
        Task {
            await reload()
        }
    }

    func reload() async {
        let blob = await storage.snapshot()
        apply(blob)
    }

    func recordTrackPlay(_ track: Track, listenedSeconds: Double? = nil) {
        let dayKey = Self.dayKey(for: Date())
        let fallback = track.durationSeconds > 15 ? track.durationSeconds : 30
        let actual = max(1, listenedSeconds ?? fallback)
        Task {
            let blob = await storage.recordPlay(track: track, listenedSeconds: actual, dayKey: dayKey)
            apply(blob)
            onLocalStatsMutated?()
        }
    }

    func addListenedSeconds(_ extraSeconds: Double, forTrackID trackID: String) {
        guard extraSeconds >= 1.0 else { return }
        Task {
            let blob = await storage.addListenedSeconds(extraSeconds, forTrackID: trackID)
            apply(blob)
            onLocalStatsMutated?()
        }
    }

    func syncWithCloudVault(session: YTMusicSession?) async {
        guard let session, session.isValid else { return }
        if isSyncingCloudVault {
            needsFollowUpSync = true
            return
        }
        isSyncingCloudVault = true
        defer { isSyncingCloudVault = false }

        repeat {
            needsFollowUpSync = false

            let pulled = await YTMusicClient.shared.readAuroraSyncVault(session: session)
            if let pid = pulled.playlistId {
                vaultPlaylistId = pid
            }

            var workingBlob = await storage.snapshot()
            if let raw = pulled.rawBlob, let remote = AuroraCloudSync.decode(from: raw) {
                workingBlob = await storage.mergeCloudPayload(remote)
                apply(workingBlob)
            }

            let payload = AuroraCloudSync.buildPayload(from: workingBlob)
            guard let encoded = AuroraCloudSync.encode(payload) else { continue }
            let pushed = await YTMusicClient.shared.writeAuroraSyncVault(
                encodedBlob: encoded,
                knownPlaylistId: vaultPlaylistId,
                session: session
            )
            if pushed.ok {
                if let pid = pushed.playlistId {
                    vaultPlaylistId = pid
                }
                lastCloudSyncDate = Date()
            } else {
                vaultPlaylistId = pushed.playlistId
            }
        } while needsFollowUpSync
    }

    func clearCloudSyncSessionState() {
        vaultPlaylistId = nil
        lastCloudSyncDate = nil
        needsFollowUpSync = false
    }

    func createPlaylist(
        title: String,
        syncWithYTMusic: Bool,
        session: YTMusicSession?
    ) async -> LocalPlaylist {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalTitle = trimmed.isEmpty ? "Playlist Baru" : trimmed
        var remoteId: String?

        if syncWithYTMusic, let session, session.isValid {
            remoteId = try? await YTMusicClient.shared.createPlaylist(title: finalTitle, session: session)
        }

        let now = Date()
        let created = LocalPlaylist(
            id: remoteId ?? UUID().uuidString,
            title: finalTitle,
            tracks: [],
            isSyncedWithYTMusic: remoteId != nil,
            remotePlaylistId: remoteId,
            createdAt: now,
            updatedAt: now
        )
        let blob = await storage.addLocalPlaylist(created)
        apply(blob)
        onLocalStatsMutated?()
        return created
    }

    /// Saves an already-matched imported playlist (e.g. Spotify Import) atomically without duplicate YT Music API calls.
    func saveImportedPlaylist(
        title: String,
        tracks: [Track],
        remotePlaylistId: String?
    ) async -> LocalPlaylist {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalTitle = trimmed.isEmpty ? "Spotify Import" : trimmed
        let now = Date()
        let created = LocalPlaylist(
            id: remotePlaylistId ?? UUID().uuidString,
            title: finalTitle,
            tracks: tracks,
            isSyncedWithYTMusic: remotePlaylistId != nil,
            remotePlaylistId: remotePlaylistId,
            createdAt: now,
            updatedAt: now
        )
        let blob = await storage.addLocalPlaylist(created)
        apply(blob)
        onLocalStatsMutated?()
        return created
    }

    func renamePlaylist(id: String, newTitle: String, session: YTMusicSession?) async {
        let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let remoteId = localPlaylists.first(where: { $0.id == id })?.remotePlaylistId
        let blob = await storage.renamePlaylist(id: id, newTitle: trimmed)
        apply(blob)
        onLocalStatsMutated?()
        if let remoteId, let session, session.isValid {
            try? await YTMusicClient.shared.renamePlaylist(
                playlistId: remoteId,
                title: trimmed,
                session: session
            )
        }
    }

    func addTrack(_ track: Track, to playlist: LocalPlaylist, session: YTMusicSession?) async {
        let blob = await storage.addTrack(track, toPlaylistID: playlist.id)
        apply(blob)
        onLocalStatsMutated?()
        if let remoteId = playlist.remotePlaylistId, let session, session.isValid {
            try? await YTMusicClient.shared.addTrackToPlaylist(
                playlistId: remoteId,
                videoId: track.id,
                session: session
            )
        }
    }

    func removeTrack(_ trackID: String, from playlist: LocalPlaylist) async {
        let blob = await storage.removeTrack(trackID: trackID, fromPlaylistID: playlist.id)
        apply(blob)
        onLocalStatsMutated?()
    }

    func moveTracks(in playlistID: String, fromOffsets source: IndexSet, toOffset destination: Int) async {
        let blob = await storage.moveTracks(inPlaylistID: playlistID, fromOffsets: source, toOffset: destination)
        apply(blob)
        onLocalStatsMutated?()
    }

    func deleteLocalPlaylist(id: String) async {
        let blob = await storage.deleteLocalPlaylist(id: id)
        apply(blob)
        onLocalStatsMutated?()
    }

    func clearHistory() async {
        let blob = await storage.clearHistory()
        apply(blob)
    }

    func exportBackupJSON() async -> String? {
        guard let data = await storage.exportJSONData() else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func loadDemoPreviewStatsIfRequested() {
        guard ProcessInfo.processInfo.arguments.contains("--preview-demo") else { return }
        streakDays = 14
        listenedToday = true
        let demoTracks: [Track] = [
            Track(id: "khnokW3Mw24", title: "Instant Crush (feat. Julian Casablancas)", artist: "Daft Punk", durationSeconds: 337, thumbnailURL: URL(string: "https://i.ytimg.com/vi/khnokW3Mw24/hqdefault.jpg")),
            Track(id: "4NRXx6U8ABQ", title: "Blinding Lights", artist: "The Weeknd", durationSeconds: 200, thumbnailURL: URL(string: "https://i.ytimg.com/vi/4NRXx6U8ABQ/hqdefault.jpg")),
            Track(id: "DyDfgMOUjCI", title: "bad guy", artist: "Billie Eilish", durationSeconds: 194, thumbnailURL: URL(string: "https://i.ytimg.com/vi/DyDfgMOUjCI/hqdefault.jpg")),
            Track(id: "kJQP7kiw5Fk", title: "Despacito", artist: "Luis Fonsi", durationSeconds: 282, thumbnailURL: URL(string: "https://i.ytimg.com/vi/kJQP7kiw5Fk/hqdefault.jpg")),
            Track(id: "fHI8X4OXluQ", title: "Blinding Lights (Slowed)", artist: "The Weeknd", durationSeconds: 235, thumbnailURL: URL(string: "https://i.ytimg.com/vi/4NRXx6U8ABQ/hqdefault.jpg")),
            Track(id: "JGwWNGJdvx8", title: "Shape of You", artist: "Ed Sheeran", durationSeconds: 233, thumbnailURL: URL(string: "https://i.ytimg.com/vi/JGwWNGJdvx8/hqdefault.jpg"))
        ]
        trackStats = demoTracks.enumerated().map { idx, t in
            TrackPlayStat(track: t, playCount: 28 - idx * 4, totalSeconds: Double((28 - idx * 4) * 210), lastPlayedAt: Date())
        }
        history = demoTracks.map {
            PlayHistoryEntry(id: $0.id, track: $0, playedAt: Date(), listenedSeconds: $0.durationSeconds)
        }
    }

    private func apply(_ blob: PersistedStatsBlob) {
        history = blob.history
        trackStats = Array(blob.trackStats.values)
        localPlaylists = blob.localPlaylists
        let computed = Self.computeStreak(activeDays: Set(blob.activeDayKeys))
        streakDays = computed.days
        listenedToday = computed.listenedToday
    }

    private func rankTracksSince(_ cutoff: Date) -> [Track] {
        var counts: [String: (track: Track, count: Int)] = [:]
        for entry in history where entry.playedAt >= cutoff {
            let prev = counts[entry.track.id]
            counts[entry.track.id] = (entry.track, (prev?.count ?? 0) + 1)
        }
        return counts.values
            .sorted { $0.count > $1.count }
            .map(\.track)
    }

    nonisolated static func dayKey(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    nonisolated static func computeStreak(activeDays: Set<String>, today: Date = Date()) -> (days: Int, listenedToday: Bool) {
        let todayKey = dayKey(for: today)
        let didListenToday = activeDays.contains(todayKey)
        let count = AuroraCloudSync.computeStreakFromDayKeys(activeDays, todayKey: todayKey)
        return (count, didListenToday)
    }
}
