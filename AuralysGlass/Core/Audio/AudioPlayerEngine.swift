import AVFoundation
import Foundation
import MediaPlayer
import Observation
import SwiftUI
import UIKit

@Observable
@MainActor
final class AudioPlayerEngine {
    // MARK: - Playback State
    private(set) var currentTrack: Track?
    private(set) var queue: [Track] = []
    private(set) var currentIndex: Int = 0
    private(set) var isPlaying = false
    private(set) var isBuffering = false
    private(set) var currentTime: Double = 0
    private(set) var duration: Double = 0
    private(set) var playbackError: String?
    private(set) var activeStreamBadge: String = "AAC"
    private(set) var isPlayingOffline = false
    private(set) var sponsorBlockNotice: String?

    // MARK: - Lyrics, Like & Full YT Music Account Sync State
    private(set) var currentLyrics: TrackLyrics?
    private(set) var isLoadingLyrics = false
    private(set) var likedTrackIDs: Set<String> = []
    private(set) var recentlyPlayed: [Track] = []
    private(set) var ytMusicHistory: [Track] = []
    private(set) var syncedPlaylists: [MusicCollectionItem] = []
    private(set) var syncedAlbums: [MusicCollectionItem] = []
    private(set) var syncedLikedSongs: [Track] = []
    private(set) var isSyncingAccountLibrary = false

    // MARK: - Metrolist Audio & Smart Shuffle Controls
    var isShuffleEnabled = false
    var repeatMode: RepeatMode = .off
    var autoplayEnabled = true
    var autoSyncAccount = true {
        didSet { UserDefaults.standard.set(autoSyncAccount, forKey: "aurora_auto_sync") }
    }
    var sponsorBlockEnabled = true {
        didSet { UserDefaults.standard.set(sponsorBlockEnabled, forKey: "aurora_sponsorblock") }
    }
    var playbackRate: Float = 1.0 {
        didSet {
            UserDefaults.standard.set(playbackRate, forKey: "aurora_playback_rate")
            applyRateAndPitch()
        }
    }
    /// When true, changing speed also shifts pitch (authentic Slowed / Sped Up sound via `.varispeed`)!
    var pitchShiftWithSpeed: Bool = false {
        didSet {
            UserDefaults.standard.set(pitchShiftWithSpeed, forKey: "aurora_pitch_shift")
            applyRateAndPitch()
        }
    }
    var lyricsTimingOffsetSeconds: Double = 0.0
    var crossfadeSeconds: Double = 0.0 {
        didSet { UserDefaults.standard.set(crossfadeSeconds, forKey: "aurora_crossfade_sec") }
    }
    var eqPreset: AudioEQPreset = .flat {
        didSet {
            UserDefaults.standard.set(eqPreset.rawValue, forKey: "aurora_eq_preset")
            if eqPreset != .custom {
                eqBandsDB = eqPreset.bandsDB
            }
        }
    }
    var eqBandsDB: [Double] = [0, 0, 0, 0, 0] {
        didSet {
            UserDefaults.standard.set(eqBandsDB, forKey: "aurora_eq_bands")
            AudioEQTapProcessor.shared.updateGains(eqBandsDB)
        }
    }
    var dynamicIslandLyricsEnabled: Bool = false {
        didSet { UserDefaults.standard.set(dynamicIslandLyricsEnabled, forKey: "aurora_dynamic_island") }
    }
    var preferredQuality: AudioQuality = .high {
        didSet {
            UserDefaults.standard.set(preferredQuality.rawValue, forKey: "aurora_audio_quality")
            invalidatePrewarmedNext()
        }
    }
    var isPlayerExpanded = false

    /// Real-time active karaoke lyric line for Auvalys-style Dynamic Island floating capsule
    var activeLyricLineText: String? {
        guard let lyrics = currentLyrics, lyrics.isSynced, !lyrics.lines.isEmpty else { return nil }
        let now = currentTime + 0.15 + lyricsTimingOffsetSeconds
        var matched: String?
        for line in lyrics.lines {
            if let t = line.timeSeconds, t <= now {
                matched = line.text
            } else {
                break
            }
        }
        return matched
    }

    /// Combined YouTube Music account history (`FEmusic_history` + "Dengarkan lagi / Listen again" + Liked + Top local)
    var combinedYTMusicHistory: [Track] {
        var merged: [Track] = []
        var seen = Set<String>()
        for t in ytMusicHistory where seen.insert(t.id).inserted { merged.append(t) }
        for t in syncedLikedSongs where seen.insert(t.id).inserted { merged.append(t) }
        if let top = statsManager?.topTracks {
            for stat in top where seen.insert(stat.track.id).inserted { merged.append(stat.track) }
        }
        return merged
    }

    // MARK: - Sleep Timer
    private(set) var sleepTimerRemainingSeconds: Int?
    private var sleepTimerTask: Task<Void, Never>?

    // MARK: - Internal AVPlayer + Zero-Gap Pre-Buffer + Failover Plumbing
    private let player = AVPlayer()
    private let webKitFallback = WebKitAudioFallbackPlayer()
    private var isUsingWebKitFallback = false
    private var timeObserver: Any?
    private var itemStatusObservation: NSKeyValueObservation?
    private var timeControlObservation: NSKeyValueObservation?
    private var endObserver: NSObjectProtocol?
    private var failedToEndObserver: NSObjectProtocol?
    private var stalledObserver: NSObjectProtocol?
    private var interruptionObserver: NSObjectProtocol?
    private var routeChangeObserver: NSObjectProtocol?
    private var loadTask: Task<Void, Never>?
    private var startupWatchdogTask: Task<Void, Never>?
    private var lyricsTask: Task<Void, Never>?
    private var prewarmTask: Task<Void, Never>?
    private var activeSyncTask: Task<Void, Never>?
    private var userRequestedPause = false

    // Instant Zero-Gap pre-buffered next track
    private var prewarmedTrackID: String?
    private var prewarmedItem: AVPlayerItem?
    private var prewarmedPlan: ResolvedPlaybackPlan?

    // Smart Shuffle session memory (never repeats recent 12 tracks)
    private var playedSessionHistory: [String] = []

    private var activeCandidates: [ResolvedAudioStream] = []
    private var activeCandidateIndex: Int = 0
    private var activeLoadGeneration: Int = 0
    private var knownTrackDuration: Double?
    private var hasTriggeredCrossfadeEnd = false
    private var isPlaylistContext = false

    private var sponsorSegments: [SponsorBlockSegment] = []
    private var lastSkippedSegmentEnd: Double = -1
    private var artworkImageCache: UIImage?

    private weak var authManager: YTMusicAuthManager?
    private weak var downloadManager: OfflineDownloadManager?
    private weak var statsManager: ListeningStatsManager?

    init() {
        let defaults = UserDefaults.standard
        if let saved = defaults.string(forKey: "aurora_audio_quality"),
           let parsed = AudioQuality(rawValue: saved) {
            self.preferredQuality = parsed
        }
        if defaults.object(forKey: "aurora_sponsorblock") != nil {
            self.sponsorBlockEnabled = defaults.bool(forKey: "aurora_sponsorblock")
        }
        if defaults.object(forKey: "aurora_auto_sync") != nil {
            self.autoSyncAccount = defaults.bool(forKey: "aurora_auto_sync")
        }
        let savedRate = defaults.float(forKey: "aurora_playback_rate")
        if savedRate >= 0.5 && savedRate <= 2.0 {
            self.playbackRate = savedRate
        }
        self.pitchShiftWithSpeed = defaults.bool(forKey: "aurora_pitch_shift")
        self.crossfadeSeconds = max(0, min(8, defaults.double(forKey: "aurora_crossfade_sec")))
        if let savedEQ = defaults.string(forKey: "aurora_eq_preset"),
           let parsedEQ = AudioEQPreset(rawValue: savedEQ) {
            self.eqPreset = parsedEQ
        }
        if let savedBands = defaults.array(forKey: "aurora_eq_bands") as? [Double], savedBands.count == 5 {
            self.eqBandsDB = savedBands
        }
        AudioEQTapProcessor.shared.updateGains(self.eqBandsDB)
        if defaults.object(forKey: "aurora_dynamic_island") != nil {
            self.dynamicIslandLyricsEnabled = defaults.bool(forKey: "aurora_dynamic_island")
        }

        configureAudioSession()
        configureTimeObserver()
        configureRemoteCommands()
        configureNotifications()
        configureWebKitFallbackCallbacks()
        loadRecentlyPlayed()
    }

    func attach(
        authManager: YTMusicAuthManager,
        downloadManager: OfflineDownloadManager,
        statsManager: ListeningStatsManager
    ) {
        self.authManager = authManager
        self.downloadManager = downloadManager
        self.statsManager = statsManager
    }

    // MARK: - Full YouTube Music Account Sync (History + Liked + Playlists + Albums)

    func syncYTMusicAccountData() async {
        guard autoSyncAccount, let session = authManager?.session, session.isValid else { return }
        if let existingTask = activeSyncTask {
            await existingTask.value
            return
        }

        let task = Task { [weak self] in
            guard let self else { return }
            self.isSyncingAccountLibrary = true
            defer {
                self.isSyncingAccountLibrary = false
                self.activeSyncTask = nil
            }

            async let fetchedHistory = try? YTMusicClient.shared.fetchHistory(session: session)
            async let fetchedLiked = try? YTMusicClient.shared.fetchLikedSongs(session: session)
            async let fetchedPlaylists = try? YTMusicClient.shared.fetchLibraryPlaylists(session: session)
            async let fetchedAlbums = try? YTMusicClient.shared.fetchLibraryAlbums(session: session)

            let history = await fetchedHistory ?? []
            let liked = await fetchedLiked ?? []
            let playlists = await fetchedPlaylists ?? []
            let albums = await fetchedAlbums ?? []

            guard self.authManager?.isSignedIn == true else { return }

            if !history.isEmpty {
                self.ytMusicHistory = history
                var merged: [Track] = self.recentlyPlayed
                var seen = Set(merged.map(\.id))
                for track in history where seen.insert(track.id).inserted {
                    merged.append(track)
                }
                self.recentlyPlayed = Array(merged.prefix(35))
            }

            if !liked.isEmpty {
                self.syncedLikedSongs = liked
                self.likedTrackIDs = Set(liked.map(\.id))
            }
            if !playlists.isEmpty {
                self.syncedPlaylists = playlists
            }
            if !albums.isEmpty {
                self.syncedAlbums = albums
            }
        }
        activeSyncTask = task
        await task.value
    }

    func clearSyncedAccountData() {
        activeSyncTask?.cancel()
        activeSyncTask = nil
        ytMusicHistory = []
        syncedLikedSongs = []
        syncedPlaylists = []
        syncedAlbums = []
        likedTrackIDs = []
    }

    /// Absorbs personalized replay shelves ("Dengarkan lagi", "Listen again", "Pilihan cepat")
    /// loaded on Beranda so Smart Shuffle always mirrors the user's real YouTube Music watch/listen tastes.
    func absorbPersonalizedHomeShelves(_ shelves: [HomeShelf]) {
        let replayKeywords = [
            "dengarkan lagi", "listen again", "putar lagi", "pilihan cepat",
            "quick picks", "dari perpustakaan", "from your library",
            "favorit", "forgotten favorites", "sering diputar", "replay"
        ]
        var merged = ytMusicHistory
        var seen = Set(merged.map(\.id))
        var addedAny = false
        for shelf in shelves {
            let lower = shelf.title.lowercased()
            guard replayKeywords.contains(where: { lower.contains($0) }) else { continue }
            for track in shelf.tracks where seen.insert(track.id).inserted {
                merged.append(track)
                addedAny = true
            }
        }
        if addedAny {
            ytMusicHistory = Array(merged.prefix(80))
        }
    }

    // MARK: - Public Controls

    func applyMoodPreset(_ preset: PlaybackMoodPreset) {
        pitchShiftWithSpeed = preset.pitchShiftEnabled
        playbackRate = preset.rate
    }

    func play(track: Track, inQueue newQueue: [Track]? = nil, fromPlaylist: Bool = false) {
        invalidatePrewarmedNext()
        isPlaylistContext = fromPlaylist

        if let newQueue, !newQueue.isEmpty {
            if isShuffleEnabled {
                let candidatePool: [Track] = fromPlaylist
                    ? newQueue
                    : Array((newQueue + combinedYTMusicHistory).prefix(60))
                queue = SmartQueueCurator.smartShuffleQueue(
                    tracks: candidatePool,
                    currentTrack: track,
                    ytMusicHistory: combinedYTMusicHistory,
                    likedTrackIDs: likedTrackIDs,
                    recentlyPlayedSessionIDs: Set(playedSessionHistory)
                )
                currentIndex = 0
            } else {
                queue = newQueue
                currentIndex = newQueue.firstIndex(where: { $0.id == track.id }) ?? 0
            }
        } else if let existingIdx = queue.firstIndex(where: { $0.id == track.id }) {
            currentIndex = existingIdx
        } else {
            queue = [track]
            currentIndex = 0
        }

        startLoadingTrack(track, forceRefresh: false)
    }

    func retryCurrentTrack() {
        guard let track = currentTrack else { return }
        invalidatePrewarmedNext()
        startLoadingTrack(track, forceRefresh: true)
    }

    /// Smart YouTube Music Shuffle: prioritizes user's YT Music history & popular vibe-coherent tracks!
    func playShuffled(tracks: [Track], fromPlaylist: Bool = true) {
        guard !tracks.isEmpty else { return }
        isShuffleEnabled = true
        isPlaylistContext = fromPlaylist
        invalidatePrewarmedNext()

        let historyPool = combinedYTMusicHistory
        let historyIDs = Set(historyPool.map(\.id))
        let preferredSeed = tracks.first(where: { track in
            historyIDs.contains(track.id) || likedTrackIDs.contains(track.id)
        }) ?? tracks[0]

        let smartOrder = SmartQueueCurator.smartShuffleQueue(
            tracks: tracks,
            currentTrack: preferredSeed,
            ytMusicHistory: historyPool,
            likedTrackIDs: likedTrackIDs,
            recentlyPlayedSessionIDs: Set(playedSessionHistory)
        )
        queue = smartOrder
        currentIndex = 0
        startLoadingTrack(smartOrder[0], forceRefresh: false)
    }

    func togglePlayPause() {
        guard currentTrack != nil else { return }
        if playbackError != nil && !isPlaying {
            retryCurrentTrack()
            return
        }

        if isUsingWebKitFallback {
            if isPlaying {
                userRequestedPause = true
                webKitFallback.pause()
                isPlaying = false
            } else {
                userRequestedPause = false
                configureAudioSession()
                webKitFallback.resume()
                isPlaying = true
            }
            updateNowPlayingPlaybackInfo()
            return
        }

        if isPlaying {
            userRequestedPause = true
            player.pause()
            isPlaying = false
        } else {
            userRequestedPause = false
            configureAudioSession()
            applyRateAndPitch()
            player.playImmediately(atRate: playbackRate)
            isPlaying = true
        }
        updateNowPlayingPlaybackInfo()
    }

    func seek(to seconds: Double) {
        let clamped = max(0, min(seconds, max(duration, 1)))
        currentTime = clamped
        hasTriggeredCrossfadeEnd = false

        if isUsingWebKitFallback {
            webKitFallback.seek(to: clamped)
            updateNowPlayingPlaybackInfo()
            return
        }

        let cmTime = CMTime(seconds: clamped, preferredTimescale: 600)
        player.seek(to: cmTime, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in
                self?.updateNowPlayingPlaybackInfo()
            }
        }
    }

    func skipNext() {
        guard !queue.isEmpty else { return }

        if currentIndex + 1 < queue.count {
            currentIndex += 1
            startLoadingTrack(queue[currentIndex], forceRefresh: false)
        } else if repeatMode == .all {
            if isShuffleEnabled, let seed = currentTrack {
                let reshuffled = SmartQueueCurator.smartShuffleQueue(
                    tracks: queue,
                    currentTrack: seed,
                    ytMusicHistory: combinedYTMusicHistory,
                    likedTrackIDs: likedTrackIDs,
                    recentlyPlayedSessionIDs: Set(playedSessionHistory)
                )
                queue = reshuffled
                currentIndex = min(1, queue.count - 1)
            } else {
                currentIndex = 0
            }
            startLoadingTrack(queue[currentIndex], forceRefresh: false)
        } else if autoplayEnabled, let lastTrack = currentTrack {
            Task {
                await loadAutoplayRadio(from: lastTrack)
            }
        } else {
            pauseActiveBackend()
            isPlaying = false
            updateNowPlayingPlaybackInfo()
        }
    }

    func skipPrevious() {
        if currentTime > 3.5 {
            seek(to: 0)
            return
        }
        guard !queue.isEmpty else { return }
        if currentIndex > 0 {
            currentIndex -= 1
            startLoadingTrack(queue[currentIndex], forceRefresh: false)
        } else if repeatMode == .all {
            currentIndex = queue.count - 1
            startLoadingTrack(queue[currentIndex], forceRefresh: false)
        } else {
            seek(to: 0)
        }
    }

    func toggleShuffle() {
        isShuffleEnabled.toggle()
        guard let current = currentTrack else { return }

        if isShuffleEnabled {
            let historyPool = combinedYTMusicHistory
            let basePool: [Track] = isPlaylistContext
                ? queue
                : deduplicatedTracks(queue + historyPool)

            if basePool.count > 1 {
                let smartOrdered = SmartQueueCurator.smartShuffleQueue(
                    tracks: basePool,
                    currentTrack: current,
                    ytMusicHistory: historyPool,
                    likedTrackIDs: likedTrackIDs,
                    recentlyPlayedSessionIDs: Set(playedSessionHistory)
                )
                queue = smartOrdered
                currentIndex = 0
                invalidatePrewarmedNext()
                schedulePrewarmNextTracks()
            }

            // Also enrich live from signed-in YT Music RDAMVM AutoMix + History when not locked to a fixed playlist
            if !isPlaylistContext {
                Task { [weak self] in
                    await self?.enrichSmartShuffleQueue(from: current)
                }
            }
        }
    }

    private func deduplicatedTracks(_ list: [Track]) -> [Track] {
        var seen = Set<String>()
        return list.filter { seen.insert($0.id).inserted }
    }

    /// Rebuilds upcoming tracks (`currentIndex + 1 ...`) by combining the user's YouTube Music watch/listen history
    /// (Priority #1) with signed-in `RDAMVM` popular hits (Priority #2) so Shuffle always matches YT Music taste!
    private func enrichSmartShuffleQueue(from track: Track) async {
        let generation = activeLoadGeneration
        if ytMusicHistory.isEmpty && authManager?.isSignedIn == true {
            await syncYTMusicAccountData()
        }
        guard activeLoadGeneration == generation, currentTrack?.id == track.id, isShuffleEnabled else { return }

        let nextInfo = try? await YTMusicClient.shared.fetchNextInfo(
            videoId: track.id,
            playlistId: nil,
            preferPopularFamiliarMix: true,
            session: authManager?.session
        )
        guard activeLoadGeneration == generation, currentTrack?.id == track.id, isShuffleEnabled else { return }

        let curated = SmartQueueCurator.curateNextTracks(
            context: SmartQueueCurator.Context(
                seed: track,
                radioCandidates: (nextInfo?.upNext ?? []) + queue,
                ytMusicHistory: combinedYTMusicHistory,
                likedTrackIDs: likedTrackIDs,
                localRecent: recentlyPlayed,
                recentlyPlayedSessionIDs: Set(playedSessionHistory)
            ),
            limit: 25
        )
        guard !curated.isEmpty else { return }

        let prefix = Array(queue.prefix(currentIndex + 1))
        let prefixIDs = Set(prefix.map(\.id))
        let freshTail = curated.filter { !prefixIDs.contains($0.id) }
        guard !freshTail.isEmpty else { return }

        queue = prefix + freshTail
        invalidatePrewarmedNext()
        schedulePrewarmNextTracks()
    }

    func cycleRepeatMode() {
        repeatMode = repeatMode.next
    }

    // MARK: - Queue Operations

    func enqueueNext(_ track: Track) {
        if queue.isEmpty {
            play(track: track, inQueue: [track])
            return
        }
        let insertIdx = min(currentIndex + 1, queue.count)
        queue.insert(track, at: insertIdx)
        invalidatePrewarmedNext()
        schedulePrewarmNextTracks()
    }

    func appendToQueue(_ track: Track) {
        if queue.isEmpty {
            play(track: track, inQueue: [track])
        } else {
            queue.append(track)
            if currentIndex + 1 == queue.count - 1 {
                schedulePrewarmNextTracks()
            }
        }
    }

    func moveQueueItems(from source: IndexSet, to destination: Int) {
        let currentID = currentTrack?.id
        queue.move(fromOffsets: source, toOffset: destination)
        if let currentID, let newIdx = queue.firstIndex(where: { $0.id == currentID }) {
            currentIndex = newIdx
        }
        invalidatePrewarmedNext()
        schedulePrewarmNextTracks()
    }

    func removeQueueItem(at offsets: IndexSet) {
        let currentID = currentTrack?.id
        queue.remove(atOffsets: offsets)
        if queue.isEmpty {
            pauseActiveBackend()
            isPlaying = false
            currentTrack = nil
            currentIndex = 0
            invalidatePrewarmedNext()
            return
        }
        if let currentID, let idx = queue.firstIndex(where: { $0.id == currentID }) {
            currentIndex = idx
        } else {
            currentIndex = min(currentIndex, queue.count - 1)
        }
        invalidatePrewarmedNext()
        schedulePrewarmNextTracks()
    }

    // MARK: - Like Sync with YouTube Music

    func isLiked(_ trackID: String) -> Bool {
        likedTrackIDs.contains(trackID)
    }

    func registerLikedTrackIDs(_ ids: [String]) {
        likedTrackIDs.formUnion(ids)
    }

    func toggleLike(for track: Track) async {
        let currentlyLiked = likedTrackIDs.contains(track.id)
        if currentlyLiked {
            likedTrackIDs.remove(track.id)
        } else {
            likedTrackIDs.insert(track.id)
        }

        guard autoSyncAccount, let session = authManager?.session, session.isValid else { return }
        do {
            try await YTMusicClient.shared.setLikeStatus(
                videoId: track.id,
                status: currentlyLiked ? .indifferent : .like,
                session: session
            )
        } catch {
            if case YTMusicError.notAuthenticated = error {
                if currentlyLiked { likedTrackIDs.insert(track.id) }
                else { likedTrackIDs.remove(track.id) }
            }
        }
    }

    // MARK: - Sleep Timer

    func setSleepTimer(minutes: Int?) {
        sleepTimerTask?.cancel()
        sleepTimerTask = nil

        guard let minutes, minutes > 0 else {
            sleepTimerRemainingSeconds = nil
            return
        }

        sleepTimerRemainingSeconds = minutes * 60
        sleepTimerTask = Task { [weak self] in
            while let self, let remaining = self.sleepTimerRemainingSeconds, remaining > 0 {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                if Task.isCancelled { return }
                self.sleepTimerRemainingSeconds = remaining - 1
            }
            if !Task.isCancelled {
                self?.pauseActiveBackend()
                self?.isPlaying = false
                self?.sleepTimerRemainingSeconds = nil
                self?.updateNowPlayingPlaybackInfo()
            }
        }
    }

    // MARK: - Internal Track Loader & Instant Zero-Gap Handoff

    private func startLoadingTrack(_ track: Track, forceRefresh: Bool) {
        activeLoadGeneration += 1
        let generation = activeLoadGeneration
        userRequestedPause = false

        loadTask?.cancel()
        startupWatchdogTask?.cancel()
        lyricsTask?.cancel()
        itemStatusObservation?.invalidate()
        itemStatusObservation = nil

        player.pause()
        webKitFallback.stop()
        isUsingWebKitFallback = false
        activeCandidates = []
        activeCandidateIndex = 0

        currentTrack = track
        playbackError = nil
        sponsorBlockNotice = nil
        sponsorSegments = []
        lastSkippedSegmentEnd = -1
        hasTriggeredCrossfadeEnd = false
        currentTime = 0
        knownTrackDuration = track.durationSeconds > 5 ? track.durationSeconds : nil
        duration = max(track.durationSeconds, 0)
        player.volume = 1.0
        currentLyrics = nil
        artworkImageCache = nil
        recordSessionPlay(track.id)
        recordRecentlyPlayed(track)
        statsManager?.recordTrackPlay(track)
        updateNowPlayingMetadata(track: track, artworkImage: nil)

        // Fetch lyrics concurrently
        lyricsTask = Task { [weak self] in
            guard let self else { return }
            self.isLoadingLyrics = true
            let session = self.authManager?.session
            let fetched = await LyricsService.shared.fetchLyrics(for: track, session: session)
            if !Task.isCancelled, self.activeLoadGeneration == generation {
                self.currentLyrics = fetched
                self.isLoadingLyrics = false
            }
        }

        // Fetch SponsorBlock non-music segments concurrently
        if sponsorBlockEnabled {
            Task { [weak self] in
                let segs = await SponsorBlockService.shared.segments(for: track.id)
                guard let self, self.activeLoadGeneration == generation else { return }
                self.sponsorSegments = segs
            }
        }

        // Fetch Lock Screen artwork concurrently
        Task { [weak self] in
            guard let self, let artURL = track.highResArtworkURL else { return }
            if let img = await ImageCacheStore.shared.image(for: artURL, maxPixelSize: 600),
               self.activeLoadGeneration == generation {
                self.artworkImageCache = img
                self.updateNowPlayingMetadata(track: track, artworkImage: img)
            }
        }

        // ZERO-GAP FAST PATH: If the next track was already pre-buffered in memory, play INSTANTLY (~0ms)!
        if !forceRefresh,
           prewarmedTrackID == track.id,
           let warmItem = prewarmedItem,
           warmItem.status != .failed,
           let warmPlan = prewarmedPlan,
           !warmPlan.isExpired,
           let primary = warmPlan.primary {
            prewarmedTrackID = nil
            prewarmedItem = nil
            prewarmedPlan = nil

            isPlayingOffline = false
            isBuffering = (warmItem.status != .readyToPlay)
            activeCandidates = warmPlan.candidates
            activeCandidateIndex = 0
            if let dur = warmPlan.durationSeconds, dur > 5 {
                knownTrackDuration = dur
                duration = dur
            }
            applyBadge(for: primary)
            mountNativePlayerItem(warmItem, isProgressive: primary.isProgressiveFallback, track: track, generation: generation)
            schedulePostLoadQueueAndPrewarm(from: track)
            return
        }

        // Standard fast path (clear stale prewarm so skipPrevious doesn't race old next item)
        invalidatePrewarmedNext()
        player.replaceCurrentItem(with: nil)
        isBuffering = true
        isPlaying = false

        loadTask = Task { [weak self] in
            guard let self else { return }
            if let localURL = await self.downloadManager?.localURL(for: track.id) {
                guard !Task.isCancelled, self.activeLoadGeneration == generation else { return }
                self.isPlayingOffline = true
                self.activeStreamBadge = "OFFLINE M4A"
                let item = AVPlayerItem(url: localURL)
                self.mountNativePlayerItem(item, isProgressive: false, track: track, generation: generation)
                self.schedulePostLoadQueueAndPrewarm(from: track)
                return
            }

            self.isPlayingOffline = false
            do {
                let plan = try await StreamExtractor.shared.resolvePlaybackPlan(
                    videoId: track.id,
                    quality: self.preferredQuality,
                    session: self.authManager?.session,
                    forceRefresh: forceRefresh
                )
                guard !Task.isCancelled, self.activeLoadGeneration == generation else { return }

                if let resolvedDuration = plan.durationSeconds, resolvedDuration > 5 {
                    self.knownTrackDuration = resolvedDuration
                    self.duration = resolvedDuration
                }

                self.activeCandidates = plan.candidates
                self.activeCandidateIndex = 0
                self.playCandidate(at: 0, track: track, generation: generation)
                self.schedulePostLoadQueueAndPrewarm(from: track)
            } catch {
                guard !Task.isCancelled, self.activeLoadGeneration == generation else { return }
                self.activateWebKitFallback(track: track, generation: generation)
            }
        }
    }

    private func schedulePostLoadQueueAndPrewarm(from track: Track) {
        if queue.count - currentIndex <= 2 && autoplayEnabled {
            if isShuffleEnabled && !isPlaylistContext {
                Task { [weak self] in
                    await self?.enrichSmartShuffleQueue(from: track)
                }
            } else {
                Task { [weak self] in
                    await self?.prefetchSmartRadioQueue(from: track)
                    self?.schedulePrewarmNextTracks()
                }
            }
        } else {
            schedulePrewarmNextTracks()
        }
    }

    /// Defense-in-depth duration guard: prevents Apple CoreMedia's YouTube fMP4 2x duration bug
    /// from ever stretching the scrubber or playing half-track silence.
    private func sanitizedDuration(reported: Double) -> Double {
        if let known = knownTrackDuration, known > 10 {
            if reported > known * 1.18 {
                return known
            }
        }
        return reported
    }

    /// Immediately pre-resolves the next 2 tracks AND pre-buffers an AVPlayerItem for the immediate next track
    /// so song transitions feel instant with zero loading gap!
    private func schedulePrewarmNextTracks() {
        prewarmTask?.cancel()
        let nextIdx = currentIndex + 1
        guard nextIdx < queue.count else { return }

        let nextTrack = queue[nextIdx]
        if prewarmedTrackID == nextTrack.id && prewarmedItem != nil {
            return
        }

        let upcomingTwo = Array(queue[nextIdx..<min(queue.count, nextIdx + 2)])
        let quality = preferredQuality
        let session = authManager?.session

        prewarmTask = Task { [weak self] in
            // Tiny yield so the currently starting song gets full network priority first
            try? await Task.sleep(nanoseconds: 450_000_000)
            guard !Task.isCancelled, let self else { return }

            // 1) Resolve next track plan & pre-warm its AVURLAsset + AVPlayerItem in memory
            if await self.downloadManager?.localURL(for: nextTrack.id) == nil {
                if let plan = try? await StreamExtractor.shared.resolvePlaybackPlan(
                    videoId: nextTrack.id,
                    quality: quality,
                    session: session,
                    forceRefresh: false
                ), !Task.isCancelled, let primary = plan.primary {
                    let asset = AVURLAsset(
                        url: primary.url,
                        options: [
                            AVURLAssetHTTPUserAgentKey: primary.userAgent,
                            AVURLAssetPreferPreciseDurationAndTimingKey: true
                        ]
                    )
                    // Pre-load metadata/moov atoms off-main-thread before creating AVPlayerItem
                    _ = try? await asset.load(.isPlayable, .duration)
                    guard !Task.isCancelled else { return }

                    let item = AVPlayerItem(asset: asset)
                    item.preferredForwardBufferDuration = 12
                    item.audioTimePitchAlgorithm = self.pitchShiftWithSpeed ? .varispeed : .spectral

                    if self.queue.indices.contains(self.currentIndex + 1),
                       self.queue[self.currentIndex + 1].id == nextTrack.id {
                        self.prewarmedTrackID = nextTrack.id
                        self.prewarmedItem = item
                        self.prewarmedPlan = plan
                    }
                }
            }

            // 2) Also pre-resolve the track after next in StreamExtractor cache
            if upcomingTwo.count > 1, !Task.isCancelled {
                await StreamExtractor.shared.prefetch(
                    videoId: upcomingTwo[1].id,
                    quality: quality,
                    session: session
                )
            }
        }
    }

    private func invalidatePrewarmedNext() {
        prewarmTask?.cancel()
        prewarmTask = nil
        prewarmedTrackID = nil
        prewarmedItem = nil
        prewarmedPlan = nil
    }

    private func applyBadge(for stream: ResolvedAudioStream) {
        let kbps = max(48, stream.bitrate / 1000)
        if stream.isHLS {
            activeStreamBadge = "HLS AAC"
        } else if stream.isProgressiveFallback {
            activeStreamBadge = "MP4 AUDIO"
        } else {
            activeStreamBadge = "AAC \(kbps)K"
        }
    }

    private func playCandidate(at index: Int, track: Track, generation: Int) {
        guard activeLoadGeneration == generation else { return }
        guard index < activeCandidates.count else {
            activateWebKitFallback(track: track, generation: generation)
            return
        }

        activeCandidateIndex = index
        let stream = activeCandidates[index]
        applyBadge(for: stream)

        let asset = AVURLAsset(
            url: stream.url,
            options: [
                AVURLAssetHTTPUserAgentKey: stream.userAgent,
                AVURLAssetPreferPreciseDurationAndTimingKey: true
            ]
        )
        let item = AVPlayerItem(asset: asset)
        mountNativePlayerItem(item, isProgressive: stream.isProgressiveFallback, track: track, generation: generation)
    }

    private func mountNativePlayerItem(
        _ item: AVPlayerItem,
        isProgressive: Bool,
        track: Track,
        generation: Int
    ) {
        guard activeLoadGeneration == generation else { return }

        itemStatusObservation?.invalidate()
        startupWatchdogTask?.cancel()

        item.audioTimePitchAlgorithm = pitchShiftWithSpeed ? .varispeed : .spectral
        item.preferredForwardBufferDuration = 12

        itemStatusObservation = item.observe(\.status, options: [.new, .initial]) { [weak self] observedItem, _ in
            let status = observedItem.status
            let itemDuration = observedItem.duration.seconds
            Task { @MainActor [weak self] in
                guard let self, self.activeLoadGeneration == generation else { return }
                switch status {
                case .readyToPlay:
                    self.startupWatchdogTask?.cancel()
                    if isProgressive, let currentItem = self.player.currentItem {
                        for itemTrack in currentItem.tracks where itemTrack.assetTrack?.mediaType == .video {
                            itemTrack.isEnabled = false
                        }
                    }
                    if itemDuration.isFinite && itemDuration > 0 {
                        let cleanDuration = self.sanitizedDuration(reported: itemDuration)
                        self.duration = cleanDuration
                        // Clamp AVPlayerItem end time whenever CoreMedia doubled an fMP4 container
                        if let known = self.knownTrackDuration, known > 10, itemDuration > known * 1.18,
                           let currentItem = self.player.currentItem {
                            currentItem.forwardPlaybackEndTime = CMTime(seconds: known, preferredTimescale: 600)
                        }
                    }
                    // Attach genuine 5-band real-time biquad EQ tap on non-HLS assets (offline M4A & direct MP4)
                    if let currentItem = self.player.currentItem, currentItem.audioMix == nil {
                        let asset = currentItem.asset
                        Task { [weak self] in
                            guard let tracks = try? await asset.loadTracks(withMediaType: .audio),
                                  let firstAudioTrack = tracks.first else { return }
                            let mix = AudioEQTapProcessor.shared.makeAudioMix(for: firstAudioTrack)
                            await MainActor.run {
                                guard let self, self.activeLoadGeneration == generation,
                                      let liveItem = self.player.currentItem else { return }
                                liveItem.audioMix = mix
                            }
                        }
                    }
                    self.playbackError = nil
                    self.isBuffering = false
                    if !self.userRequestedPause {
                        self.player.playImmediately(atRate: self.playbackRate)
                        self.isPlaying = true
                    }
                    self.updateNowPlayingPlaybackInfo()

                case .failed:
                    self.startupWatchdogTask?.cancel()
                    self.advanceToNextFallbackCandidate(track: track, generation: generation)

                case .unknown:
                    break

                @unknown default:
                    break
                }
            }
        }

        configureAudioSession()
        player.automaticallyWaitsToMinimizeStalling = false
        player.replaceCurrentItem(with: item)
        player.playImmediately(atRate: playbackRate)

        if !isPlayingOffline {
            startupWatchdogTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 7_000_000_000)
                guard !Task.isCancelled else { return }
                guard let self, self.activeLoadGeneration == generation else { return }
                let ready = self.player.currentItem?.status == .readyToPlay
                let flowing = self.player.timeControlStatus == .playing || self.currentTime > 0.2
                if !ready || !flowing {
                    self.advanceToNextFallbackCandidate(track: track, generation: generation)
                }
            }
        }
    }

    private func advanceToNextFallbackCandidate(track: Track, generation: Int) {
        guard activeLoadGeneration == generation else { return }
        if isPlayingOffline {
            isBuffering = false
            isPlaying = false
            playbackError = "File offline rusak. Hapus lalu unduh ulang lagu ini."
            return
        }
        let nextIndex = activeCandidateIndex + 1
        if nextIndex < activeCandidates.count {
            playCandidate(at: nextIndex, track: track, generation: generation)
        } else {
            activateWebKitFallback(track: track, generation: generation)
        }
    }

    private func activateWebKitFallback(track: Track, generation: Int) {
        guard activeLoadGeneration == generation else { return }
        itemStatusObservation?.invalidate()
        itemStatusObservation = nil
        startupWatchdogTask?.cancel()

        player.pause()
        player.replaceCurrentItem(with: nil)

        isUsingWebKitFallback = true
        activeStreamBadge = "YT WEB AUDIO"
        isBuffering = true
        configureAudioSession()
        webKitFallback.play(videoId: track.id, playbackRate: playbackRate)

        startupWatchdogTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 14_000_000_000)
            guard !Task.isCancelled else { return }
            guard let self, self.activeLoadGeneration == generation, self.isUsingWebKitFallback else { return }
            if self.isBuffering && self.currentTime < 0.2 {
                self.isBuffering = false
                self.isPlaying = false
                self.playbackError = "Gagal memutar lagu. Cek koneksi internet lalu ketuk Putar untuk coba lagi."
            }
        }
    }

    private func configureWebKitFallbackCallbacks() {
        webKitFallback.onReady = { [weak self] in
            guard let self, self.isUsingWebKitFallback else { return }
            self.startupWatchdogTask?.cancel()
            self.isBuffering = false
            self.isPlaying = true
            self.playbackError = nil
            self.updateNowPlayingPlaybackInfo()
        }

        webKitFallback.onTimeUpdate = { [weak self] cur, dur, playing in
            guard let self, self.isUsingWebKitFallback else { return }
            if cur.isFinite && cur >= 0 {
                self.currentTime = cur
                self.checkSponsorBlockSkip(at: cur)
            }
            if dur.isFinite && dur > 0 {
                self.duration = dur
            }
            let playingChanged = self.isPlaying != playing
            self.isPlaying = playing
            if playing {
                self.isBuffering = false
            }
            if playingChanged {
                self.updateNowPlayingPlaybackInfo()
            }
        }

        webKitFallback.onEnded = { [weak self] in
            guard let self, self.isUsingWebKitFallback else { return }
            self.handleTrackEnded()
        }

        webKitFallback.onFailure = { [weak self] message in
            guard let self, self.isUsingWebKitFallback else { return }
            self.isBuffering = false
            self.isPlaying = false
            self.playbackError = "Gagal memuat audio: \(message)"
        }
    }

    private func pauseActiveBackend() {
        if isUsingWebKitFallback {
            webKitFallback.pause()
        } else {
            player.pause()
        }
    }

    private func applyRateAndPitch() {
        if isUsingWebKitFallback {
            webKitFallback.setRate(playbackRate)
            updateNowPlayingPlaybackInfo()
            return
        }
        player.currentItem?.audioTimePitchAlgorithm = pitchShiftWithSpeed ? .varispeed : .spectral
        if isPlaying {
            player.rate = playbackRate
        }
        updateNowPlayingPlaybackInfo()
    }

    // MARK: - Smart YouTube Music Radio Autoplay (History Priority #1 -> Popular High-View Priority #2)

    private func prefetchSmartRadioQueue(from track: Track) async {
        let generation = activeLoadGeneration
        do {
            let nextInfo = try await YTMusicClient.shared.fetchNextInfo(
                videoId: track.id,
                playlistId: track.playlistId,
                preferPopularFamiliarMix: true,
                session: authManager?.session
            )
            guard activeLoadGeneration == generation, currentTrack?.id == track.id else { return }

            let curated = SmartQueueCurator.curateNextTracks(
                context: SmartQueueCurator.Context(
                    seed: track,
                    radioCandidates: nextInfo.upNext,
                    ytMusicHistory: combinedYTMusicHistory,
                    likedTrackIDs: likedTrackIDs,
                    localRecent: recentlyPlayed,
                    recentlyPlayedSessionIDs: Set(playedSessionHistory)
                ),
                limit: 20
            )
            let additions = curated.filter { candidate in
                !queue.contains(where: { $0.id == candidate.id })
            }
            if !additions.isEmpty {
                queue.append(contentsOf: additions)
            }
        } catch {
            // Best-effort smart radio prefetch
        }
    }

    private func loadAutoplayRadio(from track: Track) async {
        let generation = activeLoadGeneration
        do {
            // Always pass playlistId: nil so autoplay transitions into YT Music's infinite RDAMVM AutoMix
            let nextInfo = try await YTMusicClient.shared.fetchNextInfo(
                videoId: track.id,
                playlistId: nil,
                preferPopularFamiliarMix: true,
                session: authManager?.session
            )
            guard activeLoadGeneration == generation, currentTrack?.id == track.id else { return }

            let curated = SmartQueueCurator.curateNextTracks(
                context: SmartQueueCurator.Context(
                    seed: track,
                    radioCandidates: nextInfo.upNext,
                    ytMusicHistory: combinedYTMusicHistory,
                    likedTrackIDs: likedTrackIDs,
                    localRecent: recentlyPlayed,
                    recentlyPlayedSessionIDs: Set(playedSessionHistory)
                ),
                limit: 20
            )
            let additions = curated.filter { candidate in
                !queue.contains(where: { $0.id == candidate.id })
            }
            guard let firstNew = additions.first else {
                isPlaying = false
                updateNowPlayingPlaybackInfo()
                return
            }
            let startIdx = queue.count
            queue.append(contentsOf: additions)
            currentIndex = startIdx
            startLoadingTrack(firstNew, forceRefresh: false)
        } catch {
            if activeLoadGeneration == generation {
                isPlaying = false
            }
        }
    }

    // MARK: - System Audio, Lock Screen & Dynamic Island Integration

    private func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default)
        try? session.setActive(true)
    }

    private func configureTimeObserver() {
        let interval = CMTime(seconds: 0.12, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            MainActor.assumeIsolated {
                guard let self, !self.isUsingWebKitFallback, let currentItem = self.player.currentItem else { return }
                let sec = time.seconds
                if sec.isFinite && sec >= 0 {
                    self.currentTime = sec
                    self.checkSponsorBlockSkip(at: sec)
                }
                let itemDuration = currentItem.duration.seconds
                if itemDuration.isFinite && itemDuration > 0 {
                    let cleanDuration = self.sanitizedDuration(reported: itemDuration)
                    self.duration = cleanDuration
                    // Belt-and-suspenders guard: if an fMP4 container reported 2x duration, end right at 1.0x!
                    if let known = self.knownTrackDuration, known > 10, itemDuration > known * 1.18,
                       sec >= known - 0.20, !self.hasTriggeredCrossfadeEnd {
                        self.hasTriggeredCrossfadeEnd = true
                        self.player.pause()
                        self.handleTrackEnded()
                        return
                    }
                }
                // Smooth Auvalys-style Crossfade ramp near track end (pauses cleanly to avoid volume spike / double end!)
                if self.crossfadeSeconds >= 1.0,
                   self.duration > self.crossfadeSeconds + 8.0,
                   self.isPlaying,
                   self.repeatMode != .one {
                    let remaining = self.duration - sec
                    if remaining <= self.crossfadeSeconds && remaining > 0.25 {
                        let fade = max(0.05, min(1.0, Float(remaining / self.crossfadeSeconds)))
                        self.player.volume = fade
                    } else if remaining <= 0.25 && !self.hasTriggeredCrossfadeEnd {
                        self.hasTriggeredCrossfadeEnd = true
                        self.player.pause()
                        self.handleTrackEnded()
                        return
                    } else if sec < min(1.5, self.crossfadeSeconds * 0.4) {
                        let fadeIn = max(0.25, min(1.0, Float(sec / max(0.4, min(1.5, self.crossfadeSeconds * 0.4)))))
                        self.player.volume = fadeIn
                    } else if self.player.volume < 0.99 {
                        self.player.volume = 1.0
                    }
                } else if self.player.volume < 0.99 {
                    self.player.volume = 1.0
                }
                let status = self.player.timeControlStatus
                self.isBuffering = (status == .waitingToPlayAtSpecifiedRate)
                if status == .playing {
                    self.isPlaying = true
                    self.isBuffering = false
                }
            }
        }

        timeControlObservation = player.observe(\.timeControlStatus, options: [.new]) { [weak self] avPlayer, _ in
            let status = avPlayer.timeControlStatus
            Task { @MainActor [weak self] in
                guard let self, !self.isUsingWebKitFallback else { return }
                switch status {
                case .playing:
                    self.isBuffering = false
                    self.isPlaying = true
                case .waitingToPlayAtSpecifiedRate:
                    self.isBuffering = true
                case .paused:
                    if self.player.currentItem?.status == .readyToPlay {
                        self.isBuffering = false
                    }
                @unknown default:
                    break
                }
            }
        }
    }

    private func checkSponsorBlockSkip(at seconds: Double) {
        guard sponsorBlockEnabled, !sponsorSegments.isEmpty else { return }
        for seg in sponsorSegments {
            if seconds >= seg.startSeconds && seconds < seg.endSeconds - 0.5 && abs(lastSkippedSegmentEnd - seg.endSeconds) > 0.5 {
                lastSkippedSegmentEnd = seg.endSeconds
                seek(to: seg.endSeconds)
                sponsorBlockNotice = "Melewati segmen \(seg.category)"
                Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: 2_600_000_000)
                    self?.sponsorBlockNotice = nil
                }
                break
            }
        }
    }

    private func configureRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()

        center.playCommand.isEnabled = true
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                if self?.isPlaying == false { self?.togglePlayPause() }
            }
            return .success
        }

        center.pauseCommand.isEnabled = true
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                if self?.isPlaying == true { self?.togglePlayPause() }
            }
            return .success
        }

        center.togglePlayPauseCommand.isEnabled = true
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlayPause() }
            return .success
        }

        center.nextTrackCommand.isEnabled = true
        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.skipNext() }
            return .success
        }

        center.previousTrackCommand.isEnabled = true
        center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.skipPrevious() }
            return .success
        }

        center.changePlaybackPositionCommand.isEnabled = true
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let posEvent = event as? MPChangePlaybackPositionCommandEvent else {
                return .commandFailed
            }
            let targetTime = posEvent.positionTime
            Task { @MainActor in
                self?.seek(to: targetTime)
            }
            return .success
        }
    }

    private func configureNotifications() {
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let item = notification.object as? AVPlayerItem
            Task { @MainActor in
                guard let self, !self.isUsingWebKitFallback, item === self.player.currentItem else { return }
                self.handleTrackEnded()
            }
        }

        failedToEndObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let item = notification.object as? AVPlayerItem
            Task { @MainActor in
                guard let self, !self.isUsingWebKitFallback, item === self.player.currentItem, let track = self.currentTrack else { return }
                let gen = self.activeLoadGeneration
                self.advanceToNextFallbackCandidate(track: track, generation: gen)
            }
        }

        stalledObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemPlaybackStalled,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let item = notification.object as? AVPlayerItem
            Task { @MainActor in
                guard let self, !self.isUsingWebKitFallback, item === self.player.currentItem, self.isPlaying else { return }
                self.player.playImmediately(atRate: self.playbackRate)
            }
        }

        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let userInfo = notification.userInfo,
                  let typeRaw = userInfo[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: typeRaw) else { return }
            let shouldResume: Bool
            if let optRaw = userInfo[AVAudioSessionInterruptionOptionKey] as? UInt {
                shouldResume = AVAudioSession.InterruptionOptions(rawValue: optRaw).contains(.shouldResume)
            } else {
                shouldResume = false
            }
            Task { @MainActor in
                guard let self else { return }
                switch type {
                case .began:
                    self.pauseActiveBackend()
                    self.isPlaying = false
                    self.updateNowPlayingPlaybackInfo()
                case .ended:
                    if shouldResume {
                        if self.isUsingWebKitFallback {
                            self.webKitFallback.resume()
                        } else {
                            self.player.playImmediately(atRate: self.playbackRate)
                        }
                        self.isPlaying = true
                        self.updateNowPlayingPlaybackInfo()
                    }
                @unknown default:
                    break
                }
            }
        }

        routeChangeObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let userInfo = notification.userInfo,
                  let reasonRaw = userInfo[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  let reason = AVAudioSession.RouteChangeReason(rawValue: reasonRaw),
                  reason == .oldDeviceUnavailable else { return }
            Task { @MainActor in
                self?.pauseActiveBackend()
                self?.isPlaying = false
                self?.updateNowPlayingPlaybackInfo()
            }
        }
    }

    private func handleTrackEnded() {
        if repeatMode == .one {
            hasTriggeredCrossfadeEnd = false
            player.volume = 1.0
            seek(to: 0)
            if isUsingWebKitFallback {
                webKitFallback.resume()
            } else {
                player.playImmediately(atRate: playbackRate)
            }
            isPlaying = true
            updateNowPlayingPlaybackInfo()
        } else {
            skipNext()
        }
    }

    private func updateNowPlayingMetadata(track: Track, artworkImage: UIImage?) {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: track.artist,
            MPMediaItemPropertyPlaybackDuration: max(duration, track.durationSeconds),
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? Double(playbackRate) : 0.0
        ]
        if let album = track.album {
            info[MPMediaItemPropertyAlbumTitle] = album
        }
        if let artworkImage {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: artworkImage.size) { _ in
                artworkImage
            }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func updateNowPlayingPlaybackInfo() {
        guard let track = currentTrack else { return }
        updateNowPlayingMetadata(track: track, artworkImage: artworkImageCache)
    }

    private func recordSessionPlay(_ trackID: String) {
        playedSessionHistory.removeAll { $0 == trackID }
        playedSessionHistory.append(trackID)
        if playedSessionHistory.count > 12 {
            playedSessionHistory.removeFirst(playedSessionHistory.count - 12)
        }
    }

    // MARK: - Local Recent History & Preview Mode

    func loadDemoPreviewStateIfRequested() {
        let args = ProcessInfo.processInfo.arguments
        guard args.contains("--preview-demo") else { return }

        let demoTracks: [Track] = [
            Track(id: "5F28ye50-Kc", title: "Teh Hijau", artist: "Tulus", album: "Monokrom", durationSeconds: 213, thumbnailURL: URL(string: "https://i.ytimg.com/vi/5F28ye50-Kc/hqdefault.jpg"), playCountEstimate: 267_000_000),
            Track(id: "khnokW3Mw24", title: "Instant Crush (feat. Julian Casablancas)", artist: "Daft Punk", album: "Random Access Memories", durationSeconds: 337, thumbnailURL: URL(string: "https://i.ytimg.com/vi/khnokW3Mw24/hqdefault.jpg"), playCountEstimate: 720_000_000),
            Track(id: "4NRXx6U8ABQ", title: "Blinding Lights (Slowed)", artist: "The Weeknd", durationSeconds: 200, thumbnailURL: URL(string: "https://i.ytimg.com/vi/4NRXx6U8ABQ/hqdefault.jpg"), playCountEstimate: 940_000_000),
            Track(id: "DyDfgMOUjCI", title: "bad guy (Sped Up)", artist: "Billie Eilish", durationSeconds: 194, thumbnailURL: URL(string: "https://i.ytimg.com/vi/DyDfgMOUjCI/hqdefault.jpg"), playCountEstimate: 1_300_000_000),
            Track(id: "kJQP7kiw5Fk", title: "Despacito", artist: "Luis Fonsi", durationSeconds: 282, thumbnailURL: URL(string: "https://i.ytimg.com/vi/kJQP7kiw5Fk/hqdefault.jpg"), playCountEstimate: 8_400_000_000),
            Track(id: "eVTXPUF4Oz4", title: "In The End", artist: "Linkin Park", durationSeconds: 216, thumbnailURL: URL(string: "https://i.ytimg.com/vi/eVTXPUF4Oz4/hqdefault.jpg"), playCountEstimate: 1_800_000_000)
        ]
        recentlyPlayed = demoTracks
        currentTrack = demoTracks[0]
        queue = demoTracks
        currentIndex = 0
        duration = 213
        currentTime = 72
        isPlaying = true
        isBuffering = false
        activeStreamBadge = "AAC 131K"
        likedTrackIDs.insert(demoTracks[0].id)
        currentLyrics = TrackLyrics(
            lines: [
                LyricLine(id: 0, timeSeconds: 58, text: "Seperti teh hijau di pagi hari"),
                LyricLine(id: 1, timeSeconds: 65, text: "Hangatnya menenangkan seluruh hati"),
                LyricLine(id: 2, timeSeconds: 72, text: "Langkah tenang di bawah cahaya fajar"),
                LyricLine(id: 3, timeSeconds: 79, text: "Semua nada mengalir tanpa jeda"),
                LyricLine(id: 4, timeSeconds: 86, text: "Aurora memutar musik bebas iklan")
            ],
            isSynced: true,
            source: "LRCLIB Synced"
        )
        if args.contains("--preview-player") || args.contains("--preview-lyrics") {
            isPlayerExpanded = true
        }
    }

    private func recordRecentlyPlayed(_ track: Track) {
        recentlyPlayed.removeAll { $0.id == track.id }
        recentlyPlayed.insert(track, at: 0)
        if recentlyPlayed.count > 35 {
            recentlyPlayed = Array(recentlyPlayed.prefix(35))
        }
        if let data = try? JSONEncoder().encode(recentlyPlayed) {
            UserDefaults.standard.set(data, forKey: "aurora_recent_tracks")
        }
    }

    private func loadRecentlyPlayed() {
        guard let data = UserDefaults.standard.data(forKey: "aurora_recent_tracks"),
              let decoded = try? JSONDecoder().decode([Track].self, from: data) else {
            return
        }
        recentlyPlayed = decoded
    }
}
