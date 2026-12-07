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

    // MARK: - Lyrics & Like State
    private(set) var currentLyrics: TrackLyrics?
    private(set) var isLoadingLyrics = false
    private(set) var likedTrackIDs: Set<String> = []
    private(set) var recentlyPlayed: [Track] = []

    // MARK: - Metrolist Audio & Playback Controls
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
    var preferredQuality: AudioQuality = .high {
        didSet {
            UserDefaults.standard.set(preferredQuality.rawValue, forKey: "aurora_audio_quality")
        }
    }
    var isPlayerExpanded = false

    // MARK: - Sleep Timer
    private(set) var sleepTimerRemainingSeconds: Int?
    private var sleepTimerTask: Task<Void, Never>?

    // MARK: - Internal AVPlayer + Failover Plumbing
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

    private var activeCandidates: [ResolvedAudioStream] = []
    private var activeCandidateIndex: Int = 0
    private var activeLoadGeneration: Int = 0

    private var sponsorSegments: [SponsorBlockSegment] = []
    private var lastSkippedSegmentEnd: Double = -1
    private var prefetchedNextTrackID: String?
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

    // MARK: - Public Controls

    func applyMoodPreset(_ preset: PlaybackMoodPreset) {
        pitchShiftWithSpeed = preset.pitchShiftEnabled
        playbackRate = preset.rate
    }

    func play(track: Track, inQueue newQueue: [Track]? = nil) {
        if let newQueue, !newQueue.isEmpty {
            queue = newQueue
            currentIndex = newQueue.firstIndex(where: { $0.id == track.id }) ?? 0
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
        startLoadingTrack(track, forceRefresh: true)
    }

    func playShuffled(tracks: [Track]) {
        guard !tracks.isEmpty else { return }
        isShuffleEnabled = true
        let shuffled = tracks.shuffled()
        play(track: shuffled[0], inQueue: shuffled)
    }

    func togglePlayPause() {
        guard currentTrack != nil else { return }
        if playbackError != nil && !isPlaying {
            retryCurrentTrack()
            return
        }

        if isUsingWebKitFallback {
            if isPlaying {
                webKitFallback.pause()
                isPlaying = false
            } else {
                configureAudioSession()
                webKitFallback.resume()
                isPlaying = true
            }
            updateNowPlayingPlaybackInfo()
            return
        }

        if isPlaying {
            player.pause()
            isPlaying = false
        } else {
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

        if isShuffleEnabled && queue.count > 1 {
            var nextIdx = Int.random(in: 0..<queue.count)
            if nextIdx == currentIndex {
                nextIdx = (currentIndex + 1) % queue.count
            }
            currentIndex = nextIdx
            startLoadingTrack(queue[currentIndex], forceRefresh: false)
            return
        }

        if currentIndex + 1 < queue.count {
            currentIndex += 1
            startLoadingTrack(queue[currentIndex], forceRefresh: false)
        } else if repeatMode == .all {
            currentIndex = 0
            startLoadingTrack(queue[0], forceRefresh: false)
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
    }

    func appendToQueue(_ track: Track) {
        if queue.isEmpty {
            play(track: track, inQueue: [track])
        } else {
            queue.append(track)
        }
    }

    func moveQueueItems(from source: IndexSet, to destination: Int) {
        let currentID = currentTrack?.id
        queue.move(fromOffsets: source, toOffset: destination)
        if let currentID, let newIdx = queue.firstIndex(where: { $0.id == currentID }) {
            currentIndex = newIdx
        }
    }

    func removeQueueItem(at offsets: IndexSet) {
        let currentID = currentTrack?.id
        queue.remove(atOffsets: offsets)
        if queue.isEmpty {
            pauseActiveBackend()
            isPlaying = false
            currentTrack = nil
            currentIndex = 0
            return
        }
        if let currentID, let idx = queue.firstIndex(where: { $0.id == currentID }) {
            currentIndex = idx
        } else {
            currentIndex = min(currentIndex, queue.count - 1)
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
                self?.pauseActiveBackend()
                self?.isPlaying = false
                self?.sleepTimerRemainingSeconds = nil
                self?.updateNowPlayingPlaybackInfo()
            }
        }
    }

    // MARK: - Internal Track Loader & Bulletproof Multi-Tier Failover

    private func startLoadingTrack(_ track: Track, forceRefresh: Bool) {
        activeLoadGeneration += 1
        let generation = activeLoadGeneration

        loadTask?.cancel()
        startupWatchdogTask?.cancel()
        lyricsTask?.cancel()
        itemStatusObservation?.invalidate()
        itemStatusObservation = nil

        player.pause()
        player.replaceCurrentItem(with: nil)
        webKitFallback.stop()
        isUsingWebKitFallback = false
        activeCandidates = []
        activeCandidateIndex = 0

        currentTrack = track
        playbackError = nil
        sponsorBlockNotice = nil
        sponsorSegments = []
        lastSkippedSegmentEnd = -1
        prefetchedNextTrackID = nil
        isBuffering = true
        isPlaying = false
        currentTime = 0
        duration = max(track.durationSeconds, 0)
        currentLyrics = nil
        artworkImageCache = nil
        recordRecentlyPlayed(track)
        statsManager?.recordTrackPlay(track)
        updateNowPlayingMetadata(track: track, artworkImage: nil)

        // Fetch lyrics concurrently
        lyricsTask = Task { [weak self] in
            guard let self else { return }
            self.isLoadingLyrics = true
            let session = self.authManager?.session
            let fetched = await LyricsService.shared.fetchLyrics(for: track, session: session)
            if !Task.isCancelled, self.currentTrack?.id == track.id {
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

        // Resolve local offline file OR Metrolist 2026 verified multi-tier stream plan
        loadTask = Task { [weak self] in
            guard let self else { return }
            if let localURL = await self.downloadManager?.localURL(for: track.id) {
                guard !Task.isCancelled, self.activeLoadGeneration == generation else { return }
                self.isPlayingOffline = true
                self.activeStreamBadge = "OFFLINE M4A"
                let item = AVPlayerItem(url: localURL)
                self.mountNativePlayerItem(item, isProgressive: false, track: track, generation: generation)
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

                if let resolvedDuration = plan.durationSeconds, resolvedDuration > 0, self.duration <= 0 {
                    self.duration = resolvedDuration
                }

                self.activeCandidates = plan.candidates
                self.activeCandidateIndex = 0
                self.playCandidate(at: 0, track: track, generation: generation)

                if self.queue.count <= 1 && self.autoplayEnabled {
                    Task {
                        await self.prefetchAutoplayIfSingle(from: track)
                    }
                }
            } catch {
                guard !Task.isCancelled, self.activeLoadGeneration == generation else { return }
                // Even if every anonymous InnerTube client rejects a strictly age-gated/private song,
                // seamlessly fall back to the authenticated hidden WKWebView audio player!
                self.activateWebKitFallback(track: track, generation: generation)
            }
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
        let kbps = max(48, stream.bitrate / 1000)
        if stream.isHLS {
            activeStreamBadge = "HLS AAC"
        } else if stream.isProgressiveFallback {
            activeStreamBadge = "MP4 AUDIO"
        } else {
            activeStreamBadge = "AAC \(kbps)K"
        }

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
                    if isProgressive {
                        for itemTrack in observedItem.tracks where itemTrack.assetTrack?.mediaType == .video {
                            itemTrack.isEnabled = false
                        }
                    }
                    if itemDuration.isFinite && itemDuration > 0 {
                        self.duration = itemDuration
                    }
                    self.playbackError = nil
                    self.isBuffering = false
                    self.player.playImmediately(atRate: self.playbackRate)
                    self.isPlaying = true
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
        player.automaticallyWaitsToMinimizeStalling = true
        player.replaceCurrentItem(with: item)
        player.playImmediately(atRate: playbackRate)

        // Startup stall watchdog: never allow an infinite spinner if CoreMedia hangs > 7s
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

        // Final 14s timeout so user always gets actionable feedback if offline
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
                self.prefetchNextTrackStreamIfNeeded(at: cur)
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

    private func prefetchAutoplayIfSingle(from track: Track) async {
        let generation = activeLoadGeneration
        do {
            let nextInfo = try await YTMusicClient.shared.fetchNextInfo(
                videoId: track.id,
                playlistId: track.playlistId,
                session: authManager?.session
            )
            guard activeLoadGeneration == generation, currentTrack?.id == track.id else { return }
            let additions = nextInfo.upNext.filter { candidate in
                !queue.contains(where: { $0.id == candidate.id })
            }
            if !additions.isEmpty {
                queue.append(contentsOf: additions.prefix(20))
            }
        } catch {
            // Best-effort autoplay prefetch
        }
    }

    private func loadAutoplayRadio(from track: Track) async {
        let generation = activeLoadGeneration
        do {
            let nextInfo = try await YTMusicClient.shared.fetchNextInfo(
                videoId: track.id,
                playlistId: track.playlistId,
                session: authManager?.session
            )
            guard activeLoadGeneration == generation, currentTrack?.id == track.id else { return }
            let additions = nextInfo.upNext.filter { candidate in
                !queue.contains(where: { $0.id == candidate.id })
            }
            guard let firstNew = additions.first else { return }
            let startIdx = queue.count
            queue.append(contentsOf: additions.prefix(20))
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
        let interval = CMTime(seconds: 0.35, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor in
                guard let self, !self.isUsingWebKitFallback else { return }
                let sec = time.seconds
                if sec.isFinite && sec >= 0 {
                    self.currentTime = sec
                    self.checkSponsorBlockSkip(at: sec)
                    self.prefetchNextTrackStreamIfNeeded(at: sec)
                }
                if let itemDuration = self.player.currentItem?.duration.seconds,
                   itemDuration.isFinite && itemDuration > 0 {
                    self.duration = itemDuration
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

    private func prefetchNextTrackStreamIfNeeded(at seconds: Double) {
        guard duration > 30, duration - seconds <= 20 else { return }
        let nextIdx = currentIndex + 1
        guard nextIdx < queue.count else { return }
        let nextTrack = queue[nextIdx]
        guard prefetchedNextTrackID != nextTrack.id else { return }
        prefetchedNextTrackID = nextTrack.id
        let quality = preferredQuality
        let session = authManager?.session
        Task {
            await StreamExtractor.shared.prefetch(videoId: nextTrack.id, quality: quality, session: session)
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

    // MARK: - Local Recent History & Preview Mode

    func loadDemoPreviewStateIfRequested() {
        let args = ProcessInfo.processInfo.arguments
        guard args.contains("--preview-demo") else { return }

        let demoTracks: [Track] = [
            Track(id: "5F28ye50-Kc", title: "Teh Hijau", artist: "Tulus", album: "Monokrom", durationSeconds: 213, thumbnailURL: URL(string: "https://i.ytimg.com/vi/5F28ye50-Kc/hqdefault.jpg")),
            Track(id: "khnokW3Mw24", title: "Instant Crush (feat. Julian Casablancas)", artist: "Daft Punk", album: "Random Access Memories", durationSeconds: 337, thumbnailURL: URL(string: "https://i.ytimg.com/vi/khnokW3Mw24/hqdefault.jpg")),
            Track(id: "4NRXx6U8ABQ", title: "Blinding Lights (Slowed)", artist: "The Weeknd", durationSeconds: 200, thumbnailURL: URL(string: "https://i.ytimg.com/vi/4NRXx6U8ABQ/hqdefault.jpg")),
            Track(id: "DyDfgMOUjCI", title: "bad guy (Sped Up)", artist: "Billie Eilish", durationSeconds: 194, thumbnailURL: URL(string: "https://i.ytimg.com/vi/DyDfgMOUjCI/hqdefault.jpg")),
            Track(id: "kJQP7kiw5Fk", title: "Despacito", artist: "Luis Fonsi", durationSeconds: 282, thumbnailURL: URL(string: "https://i.ytimg.com/vi/kJQP7kiw5Fk/hqdefault.jpg")),
            Track(id: "eVTXPUF4Oz4", title: "In The End", artist: "Linkin Park", durationSeconds: 216, thumbnailURL: URL(string: "https://i.ytimg.com/vi/eVTXPUF4Oz4/hqdefault.jpg"))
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
        if recentlyPlayed.count > 25 {
            recentlyPlayed = Array(recentlyPlayed.prefix(25))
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
