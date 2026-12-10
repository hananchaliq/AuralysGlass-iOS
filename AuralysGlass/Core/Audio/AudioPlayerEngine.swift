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
    /// Real-time smoothed RMS beat energy (`0.0...1.0`) fed from `AudioEQTapProcessor`.
    private(set) var audioEnergyLevel: Double = 0.0
    private(set) var bassEnergyLevel: Double = 0.0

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

    // MARK: - Metrolist & Spotify-Level Smart Shuffle Controls
    var shuffleMode: ShuffleMode = .off {
        didSet { UserDefaults.standard.set(shuffleMode.rawValue, forKey: "aurora_shuffle_mode") }
    }
    var isShuffleEnabled: Bool {
        get { shuffleMode != .off }
        set { shuffleMode = newValue ? .smart : .off }
    }
    private(set) var smartInjectedTrackIDs: Set<String> = []
    private(set) var shuffleToastMessage: String?
    private var shuffleToastTask: Task<Void, Never>?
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
    /// Transient micro-nudge multiplier (`0.985...1.015`) used solely by Listen Together zero-gap drift correction.
    private(set) var syncRateMultiplier: Float = 1.0
    private var effectivePlaybackRate: Float {
        max(0.5, min(2.0, playbackRate * syncRateMultiplier))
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
            if !isApplyingEffectTemplate && eqPreset != .custom {
                eqBandsDB = eqPreset.bandsDB
            }
        }
    }
    var eqBandsDB: [Double] = [0, 0, 0, 0, 0] {
        didSet {
            UserDefaults.standard.set(eqBandsDB, forKey: "aurora_eq_bands")
            guard !isApplyingEffectTemplate else { return }
            AudioEQTapProcessor.shared.updateGains(eqBandsDB)
            handleDSPParametersChanged()
        }
    }
    var effectTemplate: AudioEffectTemplate = .original {
        didSet { UserDefaults.standard.set(effectTemplate.rawValue, forKey: "aurora_effect_template") }
    }
    var spatial8DEnabled: Bool = false {
        didSet {
            UserDefaults.standard.set(spatial8DEnabled, forKey: "aurora_spatial_8d")
            guard !isApplyingEffectTemplate else { return }
            AudioEQTapProcessor.shared.updateDSP(spatial8DEnabled: spatial8DEnabled)
            handleDSPParametersChanged()
        }
    }
    var reverbWet: Double = 0.0 {
        didSet {
            UserDefaults.standard.set(reverbWet, forKey: "aurora_reverb_wet")
            guard !isApplyingEffectTemplate else { return }
            AudioEQTapProcessor.shared.updateDSP(reverbWet: reverbWet)
            handleDSPParametersChanged()
        }
    }
    var toneFilterMode: AudioToneFilterMode = .off {
        didSet {
            UserDefaults.standard.set(toneFilterMode.rawValue, forKey: "aurora_tone_filter")
            guard !isApplyingEffectTemplate else { return }
            AudioEQTapProcessor.shared.updateDSP(toneFilterMode: toneFilterMode)
            handleDSPParametersChanged()
        }
    }
    var isDSPActive: Bool {
        AudioEQTapProcessor.shared.isDSPActive
    }
    var preferredQuality: AudioQuality = .high {
        didSet {
            UserDefaults.standard.set(preferredQuality.rawValue, forKey: "aurora_audio_quality")
            invalidatePrewarmedNext()
        }
    }
    var isPlayerExpanded = false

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
    private var cloudSyncDebounceTask: Task<Void, Never>?
    private var userRequestedPause = false

    // Instant Zero-Gap pre-buffered next track
    private var prewarmedTrackID: String?
    private var prewarmedItem: AVPlayerItem?
    private var prewarmedPlan: ResolvedPlaybackPlan?

    // Smart Shuffle session memory (never repeats recent 12 tracks)
    private var playedSessionHistory: [String] = []

    private var activeCandidates: [ResolvedAudioStream] = []
    private var activeCandidateIndex: Int = 0
    private var activeCandidate: ResolvedAudioStream? {
        guard activeCandidates.indices.contains(activeCandidateIndex) else { return nil }
        return activeCandidates[activeCandidateIndex]
    }
    private var activeLoadGeneration: Int = 0
    private var activeItemGeneration: Int = 0
    private var activeInitialSeekIssuedForGen: Int = -1
    private var dspSwitchDebounceTask: Task<Void, Never>?
    private var pendingInitialSeekSeconds: Double?
    private var awaitingInitialSeekCompletion: Bool = false
    private var pendingStartPaused: Bool = false
    private var directMP4FailedForCurrentTrack: Bool = false
    private var isApplyingEffectTemplate: Bool = false
    private var knownTrackDuration: Double?
    private var hasTriggeredCrossfadeEnd = false
    private var isPlaylistContext = false
    private var queueSource: QueueSource = .home
    private var originalPlaylistOrder: [Track] = []
    private var isSeeking = false
    private var activeSeekID = 0
    private var seekRecoveryTask: Task<Void, Never>?

    // Accurate listening-stats session accumulator (records play only after real playback threshold)
    private var trackedPlaybackTrack: Track?
    private var accumulatedPlaySeconds: Double = 0
    private var lastPlaybackTickDate: Date?
    private var hasRecordedPlayThreshold: Bool = false
    private var reportedListenedSeconds: Double = 0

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
        if let savedTpl = defaults.string(forKey: "aurora_effect_template"),
           let parsedTpl = AudioEffectTemplate(rawValue: savedTpl) {
            self.effectTemplate = parsedTpl
        }
        self.spatial8DEnabled = defaults.bool(forKey: "aurora_spatial_8d")
        self.reverbWet = max(0, min(1, defaults.double(forKey: "aurora_reverb_wet")))
        if let savedFilter = defaults.string(forKey: "aurora_tone_filter"),
           let parsedFilter = AudioToneFilterMode(rawValue: savedFilter) {
            self.toneFilterMode = parsedFilter
        }
        AudioEQTapProcessor.shared.updateDSP(
            gainsDB: self.eqBandsDB,
            spatial8DEnabled: self.spatial8DEnabled,
            reverbWet: self.reverbWet,
            toneFilterMode: self.toneFilterMode
        )
        if defaults.object(forKey: "aurora_shuffle_mode") != nil,
           let savedShuffle = ShuffleMode(rawValue: defaults.integer(forKey: "aurora_shuffle_mode")) {
            self.shuffleMode = savedShuffle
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
        statsManager.onLocalStatsMutated = { [weak self] in
            guard let self, self.autoSyncAccount, self.authManager?.session?.isValid == true else { return }
            self.cloudSyncDebounceTask?.cancel()
            self.cloudSyncDebounceTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 4_000_000_000)
                guard !Task.isCancelled, let self, self.autoSyncAccount else { return }
                await self.statsManager?.syncWithCloudVault(session: self.authManager?.session)
            }
        }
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
            await self.statsManager?.syncWithCloudVault(session: session)
        }
        activeSyncTask = task
        await task.value
    }

    func clearSyncedAccountData() {
        activeSyncTask?.cancel()
        activeSyncTask = nil
        statsManager?.clearCloudSyncSessionState()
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

    func applyEffectTemplate(_ template: AudioEffectTemplate) {
        isApplyingEffectTemplate = true
        effectTemplate = template
        eqPreset = template.eqPreset
        eqBandsDB = template.bandsDB
        pitchShiftWithSpeed = template.pitchShift
        playbackRate = template.rate
        spatial8DEnabled = template.spatial8D
        reverbWet = template.reverbWet
        toneFilterMode = template.toneFilter
        isApplyingEffectTemplate = false
        AudioEQTapProcessor.shared.updateDSP(
            gainsDB: template.bandsDB,
            spatial8DEnabled: template.spatial8D,
            reverbWet: template.reverbWet,
            toneFilterMode: template.toneFilter
        )
        handleDSPParametersChanged()
    }

    func play(
        track: Track,
        inQueue newQueue: [Track]? = nil,
        fromPlaylist: Bool = false,
        source: QueueSource? = nil,
        startPaused: Bool = false
    ) {
        invalidatePrewarmedNext()

        // Search playback MUST NEVER trap the user in raw unrelated search results:
        // seed purely from the tapped song so Radio / Smart Shuffle weaves vibe-matched tracks!
        if source == .search {
            queueSource = .search
            isPlaylistContext = false
            smartInjectedTrackIDs = []
            originalPlaylistOrder = []
            queue = [track]
            currentIndex = 0
            startLoadingTrack(track, forceRefresh: false, startPaused: startPaused)
            return
        }

        if let newQueue, !newQueue.isEmpty {
            let resolvedSource: QueueSource = source ?? (fromPlaylist ? .playlist : .home)
            queueSource = resolvedSource
            isPlaylistContext = (resolvedSource == .playlist)
            smartInjectedTrackIDs = []
            originalPlaylistOrder = isPlaylistContext ? newQueue : []

            switch shuffleMode {
            case .off:
                queue = newQueue
                currentIndex = newQueue.firstIndex(where: { $0.id == track.id }) ?? 0
            case .standard:
                let remaining = newQueue.filter { $0.id != track.id }.shuffled()
                queue = [track] + remaining
                currentIndex = 0
            case .smart:
                let candidatePool: [Track] = isPlaylistContext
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
            }
        } else if let existingIdx = queue.firstIndex(where: { $0.id == track.id }) {
            // Preserve existing playlist / smart-shuffle context when jumping inside current queue
            currentIndex = existingIdx
        } else {
            queueSource = source ?? .home
            isPlaylistContext = false
            smartInjectedTrackIDs = []
            originalPlaylistOrder = []
            queue = [track]
            currentIndex = 0
        }

        startLoadingTrack(track, forceRefresh: false, startPaused: startPaused)
    }

    /// Jumps directly to an existing item in `queue` (used by QueueSheetView) without resetting playlist or Smart Shuffle state!
    func playQueueItem(at index: Int) {
        guard queue.indices.contains(index) else { return }
        invalidatePrewarmedNext()
        currentIndex = index
        startLoadingTrack(queue[index], forceRefresh: false)
    }

    func retryCurrentTrack() {
        guard let track = currentTrack else { return }
        invalidatePrewarmedNext()
        startLoadingTrack(track, forceRefresh: true)
    }

    /// Spotify-level Smart Shuffle: prioritizes YT Music history & popular vibe-coherent tracks!
    func playShuffled(tracks: [Track], fromPlaylist: Bool = true, smart: Bool = true) {
        guard !tracks.isEmpty else { return }
        shuffleMode = smart ? .smart : .standard
        queueSource = fromPlaylist ? .playlist : .home
        isPlaylistContext = fromPlaylist
        originalPlaylistOrder = fromPlaylist ? tracks : []
        smartInjectedTrackIDs = []
        invalidatePrewarmedNext()

        if smart {
            let historyPool = combinedYTMusicHistory
            let historyIDs = Set(historyPool.map(\.id))
            let preferredSeed = tracks.first(where: { track in
                historyIDs.contains(track.id) || likedTrackIDs.contains(track.id)
            }) ?? tracks[0]

            queue = SmartQueueCurator.smartShuffleQueue(
                tracks: tracks,
                currentTrack: preferredSeed,
                ytMusicHistory: historyPool,
                likedTrackIDs: likedTrackIDs,
                recentlyPlayedSessionIDs: Set(playedSessionHistory)
            )
        } else {
            queue = tracks.shuffled()
        }

        currentIndex = 0
        showShuffleToast(shuffleMode.toastSubtitle)
        startLoadingTrack(queue[0], forceRefresh: false)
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
                syncRateMultiplier = 1.0
                lastPlaybackTickDate = nil
                flushTrackedListeningSeconds(resetForNewPlay: false)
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
            syncRateMultiplier = 1.0
            lastPlaybackTickDate = nil
            flushTrackedListeningSeconds(resetForNewPlay: false)
            player.pause()
            isPlaying = false
        } else {
            userRequestedPause = false
            pendingStartPaused = false
            configureAudioSession()
            applyRateAndPitch()
            player.playImmediately(atRate: effectivePlaybackRate)
            isPlaying = true
        }
        updateNowPlayingPlaybackInfo()
    }

    /// Deterministically sets playing or paused state (used by Listen Together sync without accidental inversion).
    func setPlayingState(_ shouldPlay: Bool) {
        guard currentTrack != nil else { return }
        if isPlaying != shouldPlay {
            togglePlayPause()
        }
    }

    /// Applies a subtle micro playback-rate nudge (`0.985x...1.015x`) for zero-gap Listen Together alignment
    /// without altering or persisting the user's `playbackRate`.
    func setSyncRateMultiplier(_ multiplier: Float) {
        let clamped = max(0.985, min(1.015, multiplier))
        guard abs(syncRateMultiplier - clamped) > 0.0005 else { return }
        syncRateMultiplier = clamped
        applyRateAndPitch()
    }

    /// Restores playback rate cleanly back to the user's configured `playbackRate`.
    func resetSyncRateMultiplier() {
        guard abs(syncRateMultiplier - 1.0) > 0.0005 else { return }
        syncRateMultiplier = 1.0
        applyRateAndPitch()
    }

    func seek(to seconds: Double, forceResume: Bool = false) {
        let safeCeiling = duration > 1 ? max(0, duration - 0.35) : max(duration, 1)
        let clamped = max(0, min(seconds, safeCeiling))
        if forceResume {
            userRequestedPause = false
        }
        let shouldResume = forceResume || (!userRequestedPause && (isPlaying || player.timeControlStatus != .paused))
        currentTime = clamped
        hasTriggeredCrossfadeEnd = false

        if isUsingWebKitFallback {
            webKitFallback.seek(to: clamped, resume: shouldResume)
            if shouldResume {
                isPlaying = true
            }
            updateNowPlayingPlaybackInfo()
            return
        }

        if !isUsingWebKitFallback && player.currentItem == nil {
            if forceResume, let track = currentTrack {
                startLoadingTrack(track, forceRefresh: false)
            }
            return
        }

        // If the current item is still loading (e.g. during HLS->Direct DSP switch),
        // update pendingInitialSeekSeconds so .readyToPlay seeks to the user's new target instead of stale time.
        if player.currentItem?.status != .readyToPlay {
            activeSeekID += 1
            seekRecoveryTask?.cancel()
            pendingInitialSeekSeconds = clamped
            awaitingInitialSeekCompletion = true
            if forceResume {
                pendingStartPaused = false
            }
            isSeeking = true
            if !isPlayingOffline {
                isBuffering = true
            }
            updateNowPlayingPlaybackInfo()
            return
        }

        activeSeekID += 1
        let seekID = activeSeekID
        seekRecoveryTask?.cancel()
        pendingInitialSeekSeconds = nil
        awaitingInitialSeekCompletion = false
        isSeeking = true
        if !isPlayingOffline {
            isBuffering = true
        }

        player.currentItem?.cancelPendingSeeks()
        player.automaticallyWaitsToMinimizeStalling = true

        let cmTime = CMTime(seconds: clamped, preferredTimescale: 600)
        // Use instant non-stalling keyframe tolerance on remote HLS/MP4 streams; exact zero on local offline files
        let tolerance: CMTime = isPlayingOffline
            ? .zero
            : CMTime(seconds: 0.15, preferredTimescale: 600)

        player.seek(to: cmTime, toleranceBefore: tolerance, toleranceAfter: tolerance) { [weak self] finished in
            Task { @MainActor [weak self] in
                guard let self, self.activeSeekID == seekID else { return }
                self.isSeeking = false
                guard self.player.currentItem != nil else {
                    self.isBuffering = false
                    return
                }
                if !finished && !forceResume {
                    self.isBuffering = false
                    return
                }
                if shouldResume && !self.userRequestedPause {
                    self.configureAudioSession()
                    self.player.automaticallyWaitsToMinimizeStalling = true
                    self.player.currentItem?.audioTimePitchAlgorithm = self.pitchShiftWithSpeed ? .varispeed : .spectral
                    // Use `player.rate = playbackRate` (NOT playImmediately!) so AVPlayer honors
                    // `automaticallyWaitsToMinimizeStalling = true`, buffers the new HLS/MP4 segment,
                    // and resumes playback smoothly without ever stalling!
                    self.player.rate = self.effectivePlaybackRate
                    self.isPlaying = true
                    self.isBuffering = (self.player.timeControlStatus == .waitingToPlayAtSpecifiedRate)

                    // Safety kick: if CoreMedia settled in paused state right after a segment seek, nudge rate cleanly
                    self.seekRecoveryTask = Task { [weak self] in
                        try? await Task.sleep(nanoseconds: 420_000_000)
                        guard !Task.isCancelled, let self,
                              self.activeSeekID == seekID,
                              !self.userRequestedPause,
                              !self.isUsingWebKitFallback else { return }
                        if self.player.timeControlStatus == .paused || self.player.rate == 0 {
                            self.player.automaticallyWaitsToMinimizeStalling = true
                            self.player.rate = self.effectivePlaybackRate
                            self.isPlaying = true
                        }
                        self.isBuffering = (self.player.timeControlStatus == .waitingToPlayAtSpecifiedRate)
                    }
                } else {
                    self.isBuffering = false
                }
                self.updateNowPlayingPlaybackInfo()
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
            lastPlaybackTickDate = nil
            flushTrackedListeningSeconds(resetForNewPlay: false)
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

    /// Cycles Spotify-style 3-State Shuffle: Off -> Standard Shuffle -> Smart Shuffle ✨ (Vibe + YT Music History)
    func toggleShuffle() {
        cycleShuffleMode()
    }

    func cycleShuffleMode() {
        setShuffleMode(shuffleMode.next)
    }

    func setShuffleMode(_ newMode: ShuffleMode) {
        shuffleMode = newMode
        showShuffleToast(newMode.toastSubtitle)
        guard let current = currentTrack else { return }

        switch newMode {
        case .off:
            let previouslyInjected = smartInjectedTrackIDs
            smartInjectedTrackIDs = []
            if isPlaylistContext && !originalPlaylistOrder.isEmpty {
                if let idx = originalPlaylistOrder.firstIndex(where: { $0.id == current.id }) {
                    queue = originalPlaylistOrder
                    currentIndex = idx
                } else {
                    // Current track was a Smart-injected song absent from the original playlist: keep it at index 0
                    queue = [current] + originalPlaylistOrder
                    currentIndex = 0
                }
            } else if !previouslyInjected.isEmpty {
                let filtered = queue.filter { $0.id == current.id || !previouslyInjected.contains($0.id) }
                if !filtered.isEmpty {
                    queue = filtered
                    currentIndex = queue.firstIndex(where: { $0.id == current.id }) ?? 0
                }
            }
            invalidatePrewarmedNext()
            schedulePrewarmNextTracks()

        case .standard:
            smartInjectedTrackIDs = []
            if queueSource == .search {
                // Even in Standard Shuffle from Search, never play raw unrelated search results:
                // rebuild queue from vibe-matched radio tracks so shuffle actually works!
                queue = [current]
                currentIndex = 0
                invalidatePrewarmedNext()
                Task { [weak self] in
                    await self?.enrichSmartShuffleQueue(from: current, mode: .standard)
                }
            } else {
                let baseList = (isPlaylistContext && !originalPlaylistOrder.isEmpty) ? originalPlaylistOrder : queue
                let tail = baseList.filter { $0.id != current.id }.shuffled()
                queue = [current] + tail
                currentIndex = 0
                invalidatePrewarmedNext()
                schedulePrewarmNextTracks()
            }

        case .smart:
            let historyPool = combinedYTMusicHistory
            if isPlaylistContext {
                let baseList = !originalPlaylistOrder.isEmpty ? originalPlaylistOrder : queue
                if baseList.count > 1 {
                    let smartOrdered = SmartQueueCurator.smartShuffleQueue(
                        tracks: baseList,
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
                // Spotify-style Smart Shuffle: weave vibe-matched ✨ Smart tracks between playlist tracks!
                Task { [weak self] in
                    await self?.enrichSmartShuffleQueue(from: current, mode: .smart)
                }
            } else {
                // Search / Home / Library Smart Shuffle: prioritize YT Music history & vibe-matched popular hits!
                if queueSource == .search {
                    queue = [current]
                    currentIndex = 0
                } else {
                    let basePool = deduplicatedTracks(queue + historyPool)
                    if basePool.count > 1 {
                        queue = SmartQueueCurator.smartShuffleQueue(
                            tracks: basePool,
                            currentTrack: current,
                            ytMusicHistory: historyPool,
                            likedTrackIDs: likedTrackIDs,
                            recentlyPlayedSessionIDs: Set(playedSessionHistory)
                        )
                        currentIndex = 0
                    }
                }
                invalidatePrewarmedNext()
                Task { [weak self] in
                    await self?.enrichSmartShuffleQueue(from: current, mode: .smart)
                }
            }
        }
    }

    private func showShuffleToast(_ message: String) {
        shuffleToastTask?.cancel()
        shuffleToastMessage = message
        shuffleToastTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            guard !Task.isCancelled else { return }
            self?.shuffleToastMessage = nil
        }
    }

    private func deduplicatedTracks(_ list: [Track]) -> [Track] {
        var seen = Set<String>()
        return list.filter { seen.insert($0.id).inserted }
    }

    /// Rebuilds or appends upcoming tracks (`currentIndex + 1 ...`) by combining the user's YouTube Music
    /// watch/listen history (Priority #1) with signed-in `RDAMVM` vibe-matched popular hits (Priority #2)!
    private func enrichSmartShuffleQueue(from track: Track, mode: ShuffleMode? = nil, replaceTail: Bool = true) async {
        let generation = activeLoadGeneration
        let activeMode = mode ?? shuffleMode
        if ytMusicHistory.isEmpty && authManager?.isSignedIn == true {
            await syncYTMusicAccountData()
        }
        guard activeLoadGeneration == generation, currentTrack?.id == track.id, shuffleMode == activeMode else { return }

        let nextInfo = try? await YTMusicClient.shared.fetchNextInfo(
            videoId: track.id,
            playlistId: nil,
            preferPopularFamiliarMix: true,
            session: authManager?.session
        )
        guard activeLoadGeneration == generation, currentTrack?.id == track.id, shuffleMode == activeMode else { return }

        let rawRadio = nextInfo?.upNext ?? []
        let curated = SmartQueueCurator.curateNextTracks(
            context: SmartQueueCurator.Context(
                seed: track,
                radioCandidates: rawRadio,
                ytMusicHistory: combinedYTMusicHistory,
                likedTrackIDs: likedTrackIDs,
                localRecent: recentlyPlayed,
                recentlyPlayedSessionIDs: Set(playedSessionHistory)
            ),
            limit: 25
        )
        guard !curated.isEmpty else {
            schedulePrewarmNextTracks()
            return
        }

        if isPlaylistContext && activeMode == .smart {
            // Interleave ✨ Smart tracks into the shuffled playlist tail (Spotify Smart Shuffle behavior!)
            let prefix = Array(queue.prefix(currentIndex + 1))
            let existingPlaylistTail = queue.dropFirst(currentIndex + 1).filter { !smartInjectedTrackIDs.contains($0.id) }
            let prefixIDs = Set(prefix.map(\.id))
            let cleanRecs = curated.filter { !prefixIDs.contains($0.id) }
            let interleaved = SmartQueueCurator.interleaveSmartRecommendations(
                playlistTail: Array(existingPlaylistTail),
                recommendations: cleanRecs,
                every: 2
            )
            queue = prefix + interleaved.tracks
            smartInjectedTrackIDs = interleaved.injectedIDs
        } else if replaceTail {
            let prefix = Array(queue.prefix(currentIndex + 1))
            let prefixIDs = Set(prefix.map(\.id))
            let freshTail = curated.filter { !prefixIDs.contains($0.id) }
            guard !freshTail.isEmpty else {
                schedulePrewarmNextTracks()
                return
            }
            queue = prefix + freshTail
            smartInjectedTrackIDs = (activeMode == .smart) ? Set(freshTail.map(\.id)) : []
        } else {
            // Append seamlessly without ever wiping manually enqueued/reordered upcoming tracks!
            let existingIDs = Set(queue.map(\.id))
            let additions = curated.filter { !existingIDs.contains($0.id) }
            if !additions.isEmpty {
                queue.append(contentsOf: additions)
                if activeMode == .smart {
                    smartInjectedTrackIDs.formUnion(additions.map(\.id))
                }
            }
        }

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
        var tagged = queue.enumerated().map { (isCurrent: $0.offset == currentIndex, track: $0.element) }
        tagged.move(fromOffsets: source, toOffset: destination)
        queue = tagged.map(\.track)
        if let newIdx = tagged.firstIndex(where: \.isCurrent) {
            currentIndex = newIdx
        }
        invalidatePrewarmedNext()
        schedulePrewarmNextTracks()
    }

    func removeQueueItem(at offsets: IndexSet) {
        var tagged = queue.enumerated().map { (isCurrent: $0.offset == currentIndex, track: $0.element) }
        tagged.remove(atOffsets: offsets)
        queue = tagged.map(\.track)
        if queue.isEmpty {
            flushTrackedListeningSeconds(resetForNewPlay: true)
            pauseActiveBackend()
            isPlaying = false
            currentTrack = nil
            currentIndex = 0
            invalidatePrewarmedNext()
            return
        }
        if let idx = tagged.firstIndex(where: \.isCurrent) {
            currentIndex = idx
            invalidatePrewarmedNext()
            schedulePrewarmNextTracks()
        } else {
            currentIndex = min(currentIndex, queue.count - 1)
            invalidatePrewarmedNext()
            startLoadingTrack(queue[currentIndex], forceRefresh: false)
        }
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
                self?.lastPlaybackTickDate = nil
                self?.flushTrackedListeningSeconds(resetForNewPlay: false)
                self?.pauseActiveBackend()
                self?.isPlaying = false
                self?.sleepTimerRemainingSeconds = nil
                self?.updateNowPlayingPlaybackInfo()
            }
        }
    }

    // MARK: - Internal Track Loader & Instant Zero-Gap Handoff

    /// Minimum real listening time before crediting a play: `>= 15s`, or `>= 40%` for tracks shorter than 38s.
    nonisolated static func playCountThresholdSeconds(forTrackDuration duration: Double) -> Double {
        if duration > 0 && duration < 38.0 {
            return max(1.0, duration * 0.40)
        }
        return 15.0
    }

    private func beginTrackingPlayback(for track: Track) {
        trackedPlaybackTrack = track
        accumulatedPlaySeconds = 0
        lastPlaybackTickDate = nil
        hasRecordedPlayThreshold = false
        reportedListenedSeconds = 0
    }

    private func accumulateListeningProgress(isActivelyPlaying: Bool) {
        guard isActivelyPlaying, let track = trackedPlaybackTrack ?? currentTrack else {
            lastPlaybackTickDate = nil
            return
        }
        let now = Date()
        defer { lastPlaybackTickDate = now }
        guard let prev = lastPlaybackTickDate else { return }

        let dt = now.timeIntervalSince(prev)
        guard dt > 0, dt <= 2.0 else { return }
        accumulatedPlaySeconds += dt

        let effectiveDuration = duration > 0 ? duration : track.durationSeconds
        let threshold = Self.playCountThresholdSeconds(forTrackDuration: effectiveDuration)

        if !hasRecordedPlayThreshold && accumulatedPlaySeconds >= threshold {
            hasRecordedPlayThreshold = true
            reportedListenedSeconds = accumulatedPlaySeconds
            statsManager?.recordTrackPlay(track, listenedSeconds: accumulatedPlaySeconds)
        } else if hasRecordedPlayThreshold && (accumulatedPlaySeconds - reportedListenedSeconds) >= 30.0 {
            let delta = accumulatedPlaySeconds - reportedListenedSeconds
            reportedListenedSeconds = accumulatedPlaySeconds
            statsManager?.addListenedSeconds(delta, forTrackID: track.id)
        }
    }

    private func flushTrackedListeningSeconds(resetForNewPlay: Bool) {
        lastPlaybackTickDate = nil
        if hasRecordedPlayThreshold, let track = trackedPlaybackTrack {
            let extra = accumulatedPlaySeconds - reportedListenedSeconds
            if extra >= 1.0 {
                reportedListenedSeconds = accumulatedPlaySeconds
                statsManager?.addListenedSeconds(extra, forTrackID: track.id)
            }
        }
        if resetForNewPlay {
            accumulatedPlaySeconds = 0
            hasRecordedPlayThreshold = false
            reportedListenedSeconds = 0
        }
    }

    private func handleDSPParametersChanged() {
        let dspNowActive = isDSPActive
        if let warmPrimary = prewarmedPlan?.primary, dspNowActive && warmPrimary.isHLS {
            invalidatePrewarmedNext()
            schedulePrewarmNextTracks()
        }
        guard dspNowActive else {
            dspSwitchDebounceTask?.cancel()
            dspSwitchDebounceTask = nil
            return
        }
        guard let track = currentTrack,
              !isPlayingOffline,
              !isUsingWebKitFallback,
              !directMP4FailedForCurrentTrack,
              activeCandidate?.isHLS == true else {
            return
        }

        dspSwitchDebounceTask?.cancel()
        let targetTrackID = track.id
        let loadGen = activeLoadGeneration
        dspSwitchDebounceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled, let self else { return }
            guard self.isDSPActive,
                  self.activeLoadGeneration == loadGen,
                  self.currentTrack?.id == targetTrackID,
                  !self.isPlayingOffline,
                  !self.isUsingWebKitFallback,
                  !self.directMP4FailedForCurrentTrack,
                  self.activeCandidate?.isHLS == true else {
                return
            }
            await self.seamlesslySwitchCurrentHLSToDirectForDSP(track: track, expectedLoadGeneration: loadGen)
        }
    }

    /// Seamlessly transitions a live HLS stream to direct `audio/mp4` when the user enables EQ/8D/Reverb/Tone FX,
    /// preserving exact playback position, play/pause state, lyrics, and accumulated listening stats.
    private func seamlesslySwitchCurrentHLSToDirectForDSP(track: Track, expectedLoadGeneration: Int) async {
        guard !directMP4FailedForCurrentTrack else { return }
        guard let plan = try? await StreamExtractor.shared.resolvePlaybackPlan(
            videoId: track.id,
            quality: preferredQuality,
            session: authManager?.session,
            forceRefresh: false,
            preferDirectForDSP: true
        ) else {
            return
        }
        guard !Task.isCancelled,
              activeLoadGeneration == expectedLoadGeneration,
              currentTrack?.id == track.id,
              isDSPActive,
              !isPlayingOffline,
              !isUsingWebKitFallback,
              !directMP4FailedForCurrentTrack,
              activeCandidate?.isHLS == true,
              let directPrimary = plan.primary,
              !directPrimary.isHLS else {
            return
        }

        let asset = AVURLAsset(
            url: directPrimary.url,
            options: [
                AVURLAssetHTTPUserAgentKey: directPrimary.userAgent,
                AVURLAssetPreferPreciseDurationAndTimingKey: true
            ]
        )
        let audioMix: AVAudioMix?
        if let audioTracks = try? await asset.loadTracks(withMediaType: .audio),
           let firstAudio = audioTracks.first {
            audioMix = AudioEQTapProcessor.shared.makeAudioMix(for: firstAudio)
        } else {
            audioMix = nil
        }

        guard !Task.isCancelled,
              activeLoadGeneration == expectedLoadGeneration,
              currentTrack?.id == track.id,
              isDSPActive,
              !isPlayingOffline,
              !isUsingWebKitFallback,
              !directMP4FailedForCurrentTrack,
              activeCandidate?.isHLS == true else {
            return
        }

        let liveSec = player.currentTime().seconds
        let resumeTime = (liveSec.isFinite && liveSec >= 0) ? liveSec : currentTime
        let wasPaused = !isPlaying || userRequestedPause

        activeItemGeneration += 1
        let itemGen = activeItemGeneration
        seekRecoveryTask?.cancel()
        lastPlaybackTickDate = nil
        isBuffering = true

        if let resolvedDur = plan.durationSeconds, resolvedDur > 5 {
            knownTrackDuration = resolvedDur
            duration = resolvedDur
        }
        activeCandidates = plan.candidates
        activeCandidateIndex = 0
        applyBadge(for: directPrimary)

        let item = AVPlayerItem(asset: asset)
        if let audioMix {
            item.audioMix = audioMix
        }
        mountNativePlayerItem(
            item,
            isProgressive: directPrimary.isProgressiveFallback,
            isHLS: false,
            track: track,
            itemGeneration: itemGen,
            initialSeekSeconds: resumeTime > 0.2 ? resumeTime : nil,
            startPaused: wasPaused
        )
    }

    private func startLoadingTrack(_ track: Track, forceRefresh: Bool, startPaused: Bool = false) {
        flushTrackedListeningSeconds(resetForNewPlay: false)

        activeLoadGeneration += 1
        activeItemGeneration += 1
        let generation = activeLoadGeneration
        let itemGeneration = activeItemGeneration
        userRequestedPause = startPaused
        syncRateMultiplier = 1.0
        isSeeking = false
        pendingInitialSeekSeconds = nil
        awaitingInitialSeekCompletion = false
        pendingStartPaused = startPaused
        directMP4FailedForCurrentTrack = false
        activeSeekID += 1
        seekRecoveryTask?.cancel()
        dspSwitchDebounceTask?.cancel()
        dspSwitchDebounceTask = nil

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
        beginTrackingPlayback(for: track)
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
        // Skip prewarmed HLS item if DSP was activated after prewarm so MTAudioProcessingTap attaches cleanly.
        if !forceRefresh,
           prewarmedTrackID == track.id,
           let warmItem = prewarmedItem,
           warmItem.status != .failed,
           let warmPlan = prewarmedPlan,
           !warmPlan.isExpired,
           let primary = warmPlan.primary,
           !(isDSPActive && primary.isHLS) {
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
            mountNativePlayerItem(
                warmItem,
                isProgressive: primary.isProgressiveFallback,
                isHLS: primary.isHLS,
                track: track,
                itemGeneration: itemGeneration,
                startPaused: startPaused
            )
            schedulePostLoadQueueAndPrewarm(from: track)
            return
        }

        // Standard fast path (clear stale prewarm so skipPrevious doesn't race old next item)
        invalidatePrewarmedNext()
        player.replaceCurrentItem(with: nil)
        isBuffering = true
        isPlaying = false

        let preferDirectForDSP = isDSPActive
        loadTask = Task { [weak self] in
            guard let self else { return }
            if let localURL = await self.downloadManager?.localURL(for: track.id) {
                guard !Task.isCancelled, self.activeLoadGeneration == generation, self.activeItemGeneration == itemGeneration else { return }
                self.isPlayingOffline = true
                self.activeStreamBadge = "OFFLINE M4A"
                let item = AVPlayerItem(url: localURL)
                self.mountNativePlayerItem(
                    item,
                    isProgressive: false,
                    isHLS: false,
                    track: track,
                    itemGeneration: itemGeneration,
                    startPaused: startPaused
                )
                self.schedulePostLoadQueueAndPrewarm(from: track)
                return
            }

            self.isPlayingOffline = false
            do {
                let plan = try await StreamExtractor.shared.resolvePlaybackPlan(
                    videoId: track.id,
                    quality: self.preferredQuality,
                    session: self.authManager?.session,
                    forceRefresh: forceRefresh,
                    preferDirectForDSP: preferDirectForDSP
                )
                guard !Task.isCancelled, self.activeLoadGeneration == generation, self.activeItemGeneration == itemGeneration else { return }

                if let resolvedDuration = plan.durationSeconds, resolvedDuration > 5 {
                    self.knownTrackDuration = resolvedDuration
                    self.duration = resolvedDuration
                }

                // Re-apply latest DSP ordering in case DSP was toggled while resolvePlaybackPlan was in flight
                self.activeCandidates = AudioStreamSelector.orderedCandidates(
                    plan.candidates,
                    preferDirectForDSP: self.isDSPActive
                )
                self.activeCandidateIndex = 0
                self.playCandidate(
                    at: 0,
                    track: track,
                    itemGeneration: itemGeneration,
                    startPaused: startPaused
                )
                self.schedulePostLoadQueueAndPrewarm(from: track)
            } catch {
                guard !Task.isCancelled, self.activeLoadGeneration == generation, self.activeItemGeneration == itemGeneration else { return }
                self.activateWebKitFallback(track: track, itemGeneration: itemGeneration)
            }
        }
    }

    private func schedulePostLoadQueueAndPrewarm(from track: Track) {
        if shuffleMode == .smart {
            if isPlaylistContext && smartInjectedTrackIDs.isEmpty {
                Task { [weak self] in
                    await self?.enrichSmartShuffleQueue(from: track, mode: .smart, replaceTail: true)
                }
                return
            }
            if !isPlaylistContext && (queue.count - currentIndex <= 3 || (queueSource == .search && queue.count <= 1)) {
                let shouldReplace = (queueSource == .search && queue.count <= 1)
                Task { [weak self] in
                    await self?.enrichSmartShuffleQueue(from: track, mode: .smart, replaceTail: shouldReplace)
                }
                return
            }
        }
        if queueSource == .search && queue.count <= 2 {
            Task { [weak self] in
                if self?.shuffleMode != .off {
                    await self?.enrichSmartShuffleQueue(from: track, replaceTail: false)
                } else {
                    await self?.prefetchSmartRadioQueue(from: track)
                    self?.schedulePrewarmNextTracks()
                }
            }
            return
        }
        if queue.count - currentIndex <= 2 && autoplayEnabled {
            if shuffleMode != .off && !isPlaylistContext {
                Task { [weak self] in
                    await self?.enrichSmartShuffleQueue(from: track, replaceTail: false)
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
        let preferDirect = isDSPActive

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
                    forceRefresh: false,
                    preferDirectForDSP: preferDirect
                ), !Task.isCancelled, let primary = plan.primary, !(self.isDSPActive && primary.isHLS) {
                    let asset = AVURLAsset(
                        url: primary.url,
                        options: [
                            AVURLAssetHTTPUserAgentKey: primary.userAgent,
                            AVURLAssetPreferPreciseDurationAndTimingKey: true
                        ]
                    )
                    // Pre-load metadata/moov atoms off-main-thread before creating AVPlayerItem
                    _ = try? await asset.load(.isPlayable, .duration)
                    guard !Task.isCancelled, !(self.isDSPActive && primary.isHLS) else { return }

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
                    session: session,
                    preferDirectForDSP: preferDirect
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

    private func playCandidate(
        at index: Int,
        track: Track,
        itemGeneration: Int,
        initialSeekSeconds: Double? = nil,
        startPaused: Bool = false
    ) {
        guard activeItemGeneration == itemGeneration else { return }
        guard index < activeCandidates.count else {
            activateWebKitFallback(track: track, itemGeneration: itemGeneration)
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
        mountNativePlayerItem(
            item,
            isProgressive: stream.isProgressiveFallback,
            isHLS: stream.isHLS,
            track: track,
            itemGeneration: itemGeneration,
            initialSeekSeconds: initialSeekSeconds,
            startPaused: startPaused
        )
    }

    private func mountNativePlayerItem(
        _ item: AVPlayerItem,
        isProgressive: Bool,
        isHLS: Bool,
        track: Track,
        itemGeneration: Int,
        initialSeekSeconds: Double? = nil,
        startPaused: Bool = false
    ) {
        guard activeItemGeneration == itemGeneration else { return }

        itemStatusObservation?.invalidate()
        startupWatchdogTask?.cancel()

        item.audioTimePitchAlgorithm = pitchShiftWithSpeed ? .varispeed : .spectral
        item.preferredForwardBufferDuration = 12

        let targetInitialSeek = (initialSeekSeconds ?? 0) > 0.2 ? initialSeekSeconds : nil
        activeInitialSeekIssuedForGen = -1
        pendingInitialSeekSeconds = targetInitialSeek
        awaitingInitialSeekCompletion = (targetInitialSeek != nil)
        pendingStartPaused = startPaused
        if targetInitialSeek != nil {
            isSeeking = true
            isBuffering = true
        }

        itemStatusObservation = item.observe(\.status, options: [.new, .initial]) { [weak self] observedItem, _ in
            let status = observedItem.status
            let itemDuration = observedItem.duration.seconds
            Task { @MainActor [weak self] in
                guard let self, self.activeItemGeneration == itemGeneration else { return }
                switch status {
                case .readyToPlay:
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
                    // Attach genuine 5-band real-time biquad EQ & DSP tap strictly on non-HLS assets (offline M4A & direct MP4)
                    if !isHLS, let currentItem = self.player.currentItem, currentItem.audioMix == nil {
                        let asset = currentItem.asset
                        Task { [weak self] in
                            guard let tracks = try? await asset.loadTracks(withMediaType: .audio),
                                  let firstAudioTrack = tracks.first else { return }
                            let mix = AudioEQTapProcessor.shared.makeAudioMix(for: firstAudioTrack)
                            await MainActor.run {
                                guard let self, self.activeItemGeneration == itemGeneration,
                                      let liveItem = self.player.currentItem,
                                      liveItem.audioMix == nil else { return }
                                liveItem.audioMix = mix
                            }
                        }
                    }
                    self.playbackError = nil

                    if let seekSeconds = self.pendingInitialSeekSeconds,
                       self.activeInitialSeekIssuedForGen != itemGeneration {
                        self.activeInitialSeekIssuedForGen = itemGeneration
                        self.awaitingInitialSeekCompletion = true
                        let safeCeiling = self.duration > 1 ? max(0, self.duration - 0.35) : max(seekSeconds, 1)
                        let clamped = max(0, min(seekSeconds, safeCeiling))
                        let cmTime = CMTime(seconds: clamped, preferredTimescale: 600)
                        let tol = CMTime(seconds: 0.15, preferredTimescale: 600)
                        let keepPaused = self.pendingStartPaused || self.userRequestedPause
                        let initialSeekToken = self.activeSeekID
                        self.player.seek(to: cmTime, toleranceBefore: tol, toleranceAfter: tol) { [weak self] finished in
                            Task { @MainActor [weak self] in
                                guard let self,
                                      self.activeItemGeneration == itemGeneration,
                                      self.activeSeekID == initialSeekToken else { return }
                                guard finished else { return }
                                self.pendingInitialSeekSeconds = nil
                                self.awaitingInitialSeekCompletion = false
                                self.startupWatchdogTask?.cancel()
                                self.isSeeking = false
                                self.isBuffering = false
                                self.currentTime = clamped
                                if !keepPaused && !self.userRequestedPause {
                                    self.player.automaticallyWaitsToMinimizeStalling = true
                                    self.player.rate = self.effectivePlaybackRate
                                    self.isPlaying = true
                                } else {
                                    self.player.pause()
                                    self.isPlaying = false
                                }
                                self.updateNowPlayingPlaybackInfo()
                            }
                        }
                    } else if !self.awaitingInitialSeekCompletion {
                        self.startupWatchdogTask?.cancel()
                        self.isSeeking = false
                        self.isBuffering = false
                        if !self.userRequestedPause && !self.pendingStartPaused {
                            self.player.automaticallyWaitsToMinimizeStalling = true
                            self.player.rate = self.effectivePlaybackRate
                            self.isPlaying = true
                        } else {
                            self.player.pause()
                            self.isPlaying = false
                        }
                        self.updateNowPlayingPlaybackInfo()
                    }

                case .failed:
                    self.startupWatchdogTask?.cancel()
                    self.advanceToNextFallbackCandidate(track: track, itemGeneration: itemGeneration)

                case .unknown:
                    break

                @unknown default:
                    break
                }
            }
        }

        configureAudioSession()
        // Keep automaticallyWaitsToMinimizeStalling = true + player.rate = playbackRate so HLS & MP4
        // both start smoothly AND auto-resume cleanly after every manual seek!
        player.automaticallyWaitsToMinimizeStalling = true
        player.replaceCurrentItem(with: item)
        if targetInitialSeek != nil || startPaused {
            player.pause()
        } else {
            player.rate = effectivePlaybackRate
        }

        if !isPlayingOffline {
            let startItemTime = player.currentTime().seconds
            startupWatchdogTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 7_000_000_000)
                guard !Task.isCancelled else { return }
                guard let self, self.activeItemGeneration == itemGeneration else { return }
                let ready = self.player.currentItem?.status == .readyToPlay
                let isPausedIntentionally = self.userRequestedPause || self.pendingStartPaused
                let liveItemTime = self.player.currentTime().seconds
                let itemProgressed = liveItemTime.isFinite && liveItemTime > 0.2
                    && (!startItemTime.isFinite || abs(liveItemTime - startItemTime) > 0.15)
                let flowing = !self.awaitingInitialSeekCompletion
                    && (isPausedIntentionally || self.player.timeControlStatus == .playing || itemProgressed)
                if !ready || !flowing {
                    self.advanceToNextFallbackCandidate(track: track, itemGeneration: itemGeneration)
                }
            }
        }
    }

    private func advanceToNextFallbackCandidate(track: Track, itemGeneration: Int) {
        guard activeItemGeneration == itemGeneration else { return }
        if isPlayingOffline {
            isSeeking = false
            pendingInitialSeekSeconds = nil
            awaitingInitialSeekCompletion = false
            isBuffering = false
            isPlaying = false
            playbackError = "File offline rusak. Hapus lalu unduh ulang lagu ini."
            return
        }
        let nextIndex = activeCandidateIndex + 1
        if activeCandidate?.isHLS == false && (nextIndex >= activeCandidates.count || activeCandidates[nextIndex].isHLS) {
            directMP4FailedForCurrentTrack = true
        }
        let carrySeek: Double? = pendingInitialSeekSeconds ?? (currentTime > 1.0 ? currentTime : nil)
        let carryPaused = pendingStartPaused || userRequestedPause
        if nextIndex < activeCandidates.count {
            playCandidate(
                at: nextIndex,
                track: track,
                itemGeneration: itemGeneration,
                initialSeekSeconds: carrySeek,
                startPaused: carryPaused
            )
        } else {
            isSeeking = false
            pendingInitialSeekSeconds = nil
            awaitingInitialSeekCompletion = false
            pendingStartPaused = false
            activateWebKitFallback(track: track, itemGeneration: itemGeneration)
        }
    }

    private func activateWebKitFallback(track: Track, itemGeneration: Int) {
        guard activeItemGeneration == itemGeneration else { return }
        itemStatusObservation?.invalidate()
        itemStatusObservation = nil
        startupWatchdogTask?.cancel()

        player.pause()
        player.replaceCurrentItem(with: nil)

        isUsingWebKitFallback = true
        activeStreamBadge = "YT WEB AUDIO"
        isBuffering = true
        configureAudioSession()
        webKitFallback.play(videoId: track.id, playbackRate: effectivePlaybackRate)

        startupWatchdogTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 14_000_000_000)
            guard !Task.isCancelled else { return }
            guard let self, self.activeItemGeneration == itemGeneration, self.isUsingWebKitFallback else { return }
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
            if self.userRequestedPause || self.pendingStartPaused {
                self.webKitFallback.pause()
                self.isPlaying = false
            } else {
                self.isPlaying = true
            }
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
            self.accumulateListeningProgress(isActivelyPlaying: playing && !self.isBuffering)
            self.updateBeatEnergyMeter(isActivelyPlaying: playing && !self.isBuffering)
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
        AudioEQTapProcessor.shared.resetEnergyMeter()
        audioEnergyLevel = 0.0
        bassEnergyLevel = 0.0
    }

    private func updateBeatEnergyMeter(isActivelyPlaying: Bool) {
        guard isActivelyPlaying else {
            if audioEnergyLevel > 0.005 || bassEnergyLevel > 0.005 {
                audioEnergyLevel *= 0.55
                bassEnergyLevel *= 0.55
                if audioEnergyLevel < 0.01 { audioEnergyLevel = 0 }
                if bassEnergyLevel < 0.01 { bassEnergyLevel = 0 }
            }
            return
        }

        if let tap = AudioEQTapProcessor.shared.liveBeatEnergy() {
            audioEnergyLevel = tap.overall
            bassEnergyLevel = tap.bass
        } else {
            // Graceful playback-synced cadence fallback only when CoreMedia HLS/WebKit blocks MTAudioProcessingTap
            let t = currentTime * Double(max(0.5, playbackRate))
            let pulse = 0.5 + 0.5 * sin(t * 7.8) * cos(t * 3.1)
            let accent = pow(max(0, sin(t * 4.2)), 4.0) * 0.35
            let target = min(0.88, max(0.18, 0.28 + pulse * 0.34 + accent))
            audioEnergyLevel += (target - audioEnergyLevel) * 0.35
            bassEnergyLevel += (min(1.0, target * 1.1) - bassEnergyLevel) * 0.35
        }
    }

    private func applyRateAndPitch() {
        let rate = effectivePlaybackRate
        if isUsingWebKitFallback {
            webKitFallback.setRate(rate)
            updateNowPlayingPlaybackInfo()
            return
        }
        player.currentItem?.audioTimePitchAlgorithm = pitchShiftWithSpeed ? .varispeed : .spectral
        if isPlaying {
            player.rate = rate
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
        let interval = CMTime(seconds: 0.05, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            MainActor.assumeIsolated {
                guard let self, !self.isUsingWebKitFallback, let currentItem = self.player.currentItem else { return }
                let sec = time.seconds
                if !self.isSeeking, sec.isFinite && sec >= 0 {
                    self.currentTime = sec
                    self.checkSponsorBlockSkip(at: sec)
                }
                let itemDuration = currentItem.duration.seconds
                if itemDuration.isFinite && itemDuration > 0 {
                    let cleanDuration = self.sanitizedDuration(reported: itemDuration)
                    self.duration = cleanDuration
                    // Belt-and-suspenders guard: if an fMP4 container reported 2x duration, end right at 1.0x!
                    if !self.isSeeking,
                       let known = self.knownTrackDuration, known > 10, itemDuration > known * 1.18,
                       sec >= known - 0.20, !self.hasTriggeredCrossfadeEnd {
                        self.hasTriggeredCrossfadeEnd = true
                        self.player.pause()
                        self.handleTrackEnded()
                        return
                    }
                }
                // Smooth Auvalys-style Crossfade ramp near track end (pauses cleanly to avoid volume spike / double end!)
                if !self.isSeeking,
                   self.crossfadeSeconds >= 1.0,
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
                let activelyPlaying = (status == .playing && !self.isSeeking && !self.isBuffering)
                self.accumulateListeningProgress(isActivelyPlaying: activelyPlaying)
                self.updateBeatEnergyMeter(isActivelyPlaying: activelyPlaying)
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
                let itemGen = self.activeItemGeneration
                self.advanceToNextFallbackCandidate(track: track, itemGeneration: itemGen)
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
                self.player.playImmediately(atRate: self.effectivePlaybackRate)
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
                    self.lastPlaybackTickDate = nil
                    self.flushTrackedListeningSeconds(resetForNewPlay: false)
                    self.pauseActiveBackend()
                    self.isPlaying = false
                    self.updateNowPlayingPlaybackInfo()
                case .ended:
                    if shouldResume {
                        if self.isUsingWebKitFallback {
                            self.webKitFallback.resume()
                        } else {
                            self.player.playImmediately(atRate: self.effectivePlaybackRate)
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
                self?.lastPlaybackTickDate = nil
                self?.flushTrackedListeningSeconds(resetForNewPlay: false)
                self?.pauseActiveBackend()
                self?.isPlaying = false
                self?.updateNowPlayingPlaybackInfo()
            }
        }
    }

    private func handleTrackEnded() {
        if repeatMode == .one {
            flushTrackedListeningSeconds(resetForNewPlay: true)
            hasTriggeredCrossfadeEnd = false
            player.volume = 1.0
            seek(to: 0, forceResume: true)
        } else {
            flushTrackedListeningSeconds(resetForNewPlay: false)
            skipNext()
        }
    }

    private func updateNowPlayingMetadata(track: Track, artworkImage: UIImage?) {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: track.artist,
            MPMediaItemPropertyPlaybackDuration: max(duration, track.durationSeconds),
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? Double(effectivePlaybackRate) : 0.0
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
        audioEnergyLevel = 0.58
        bassEnergyLevel = 0.62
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
