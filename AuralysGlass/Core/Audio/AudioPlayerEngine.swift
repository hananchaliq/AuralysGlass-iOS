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

    // MARK: - Internal AVPlayer Plumbing
    private let player = AVPlayer()
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var interruptionObserver: NSObjectProtocol?
    private var routeChangeObserver: NSObjectProtocol?
    private var loadTask: Task<Void, Never>?
    private var lyricsTask: Task<Void, Never>?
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

        startLoadingTrack(track)
    }

    func playShuffled(tracks: [Track]) {
        guard !tracks.isEmpty else { return }
        isShuffleEnabled = true
        let shuffled = tracks.shuffled()
        play(track: shuffled[0], inQueue: shuffled)
    }

    func togglePlayPause() {
        guard currentTrack != nil else { return }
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
        let cmTime = CMTime(seconds: clamped, preferredTimescale: 600)
        currentTime = clamped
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
            startLoadingTrack(queue[currentIndex])
            return
        }

        if currentIndex + 1 < queue.count {
            currentIndex += 1
            startLoadingTrack(queue[currentIndex])
        } else if repeatMode == .all {
            currentIndex = 0
            startLoadingTrack(queue[0])
        } else if autoplayEnabled, let lastTrack = currentTrack {
            Task {
                await loadAutoplayRadio(from: lastTrack)
            }
        } else {
            player.pause()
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
            startLoadingTrack(queue[currentIndex])
        } else if repeatMode == .all {
            currentIndex = queue.count - 1
            startLoadingTrack(queue[currentIndex])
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
            player.pause()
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
                self?.player.pause()
                self?.isPlaying = false
                self?.sleepTimerRemainingSeconds = nil
                self?.updateNowPlayingPlaybackInfo()
            }
        }
    }

    // MARK: - Internal Track Loader

    private func startLoadingTrack(_ track: Track) {
        loadTask?.cancel()
        lyricsTask?.cancel()

        currentTrack = track
        playbackError = nil
        sponsorBlockNotice = nil
        sponsorSegments = []
        lastSkippedSegmentEnd = -1
        prefetchedNextTrackID = nil
        isBuffering = true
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

        // Fetch SponsorBlock non-music segments concurrently (Metrolist feature)
        if sponsorBlockEnabled {
            Task { [weak self] in
                let segs = await SponsorBlockService.shared.segments(for: track.id)
                guard let self, self.currentTrack?.id == track.id else { return }
                self.sponsorSegments = segs
            }
        }

        // Fetch Lock Screen artwork concurrently
        Task { [weak self] in
            guard let self, let artURL = track.highResArtworkURL else { return }
            if let img = await ImageCacheStore.shared.image(for: artURL, maxPixelSize: 600),
               self.currentTrack?.id == track.id {
                self.artworkImageCache = img
                self.updateNowPlayingMetadata(track: track, artworkImage: img)
            }
        }

        // Resolve local offline file or live ad-free YouTube audio stream
        loadTask = Task { [weak self] in
            guard let self else { return }
            do {
                let playerItem: AVPlayerItem
                if let localURL = await self.downloadManager?.localURL(for: track.id) {
                    self.isPlayingOffline = true
                    self.activeStreamBadge = "OFFLINE M4A"
                    playerItem = AVPlayerItem(url: localURL)
                } else {
                    self.isPlayingOffline = false
                    let resolved = try await StreamExtractor.shared.resolveStream(
                        videoId: track.id,
                        quality: self.preferredQuality,
                        session: self.authManager?.session
                    )
                    if Task.isCancelled { return }

                    let kbps = max(48, resolved.bitrate / 1000)
                    self.activeStreamBadge = resolved.isHLS ? "HLS AUDIO" : "AAC \(kbps)K"

                    let headers = ["User-Agent": resolved.userAgent]
                    let asset = AVURLAsset(
                        url: resolved.url,
                        options: ["AVURLAssetHTTPHeaderFieldsKey": headers]
                    )
                    playerItem = AVPlayerItem(asset: asset)
                }

                if Task.isCancelled { return }

                playerItem.audioTimePitchAlgorithm = self.pitchShiftWithSpeed ? .varispeed : .spectral
                self.configureAudioSession()
                self.player.automaticallyWaitsToMinimizeStalling = true
                self.player.replaceCurrentItem(with: playerItem)
                self.player.playImmediately(atRate: self.playbackRate)
                self.isPlaying = true
                self.isBuffering = false
                self.updateNowPlayingPlaybackInfo()

                if self.queue.count <= 1 && self.autoplayEnabled {
                    Task {
                        await self.prefetchAutoplayIfSingle(from: track)
                    }
                }
            } catch {
                if !Task.isCancelled {
                    self.isBuffering = false
                    self.isPlaying = false
                    self.playbackError = error.localizedDescription
                }
            }
        }
    }

    private func applyRateAndPitch() {
        player.currentItem?.audioTimePitchAlgorithm = pitchShiftWithSpeed ? .varispeed : .spectral
        if isPlaying {
            player.rate = playbackRate
        }
        updateNowPlayingPlaybackInfo()
    }

    private func prefetchAutoplayIfSingle(from track: Track) async {
        do {
            let nextInfo = try await YTMusicClient.shared.fetchNextInfo(
                videoId: track.id,
                playlistId: track.playlistId,
                session: authManager?.session
            )
            let additions = nextInfo.upNext.filter { candidate in
                !queue.contains(where: { $0.id == candidate.id })
            }
            if !additions.isEmpty && currentTrack?.id == track.id {
                queue.append(contentsOf: additions.prefix(20))
            }
        } catch {
            // Best-effort autoplay prefetch
        }
    }

    private func loadAutoplayRadio(from track: Track) async {
        do {
            let nextInfo = try await YTMusicClient.shared.fetchNextInfo(
                videoId: track.id,
                playlistId: track.playlistId,
                session: authManager?.session
            )
            let additions = nextInfo.upNext.filter { candidate in
                !queue.contains(where: { $0.id == candidate.id })
            }
            guard let firstNew = additions.first else { return }
            let startIdx = queue.count
            queue.append(contentsOf: additions.prefix(20))
            currentIndex = startIdx
            startLoadingTrack(firstNew)
        } catch {
            isPlaying = false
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
                guard let self else { return }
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

    /// Pre-resolves the next queued song's stream URL 20 seconds before track end for zero-lag transition!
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
        ) { [weak self] _ in
            Task { @MainActor in
                self?.handleTrackEnded()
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
                    self.player.pause()
                    self.isPlaying = false
                    self.updateNowPlayingPlaybackInfo()
                case .ended:
                    if shouldResume {
                        self.player.playImmediately(atRate: self.playbackRate)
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
                self?.player.pause()
                self?.isPlaying = false
                self?.updateNowPlayingPlaybackInfo()
            }
        }
    }

    private func handleTrackEnded() {
        if repeatMode == .one {
            seek(to: 0)
            player.playImmediately(atRate: playbackRate)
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
            Track(id: "khnokW3Mw24", title: "Instant Crush (feat. Julian Casablancas)", artist: "Daft Punk", album: "Random Access Memories", durationSeconds: 337, thumbnailURL: URL(string: "https://i.ytimg.com/vi/khnokW3Mw24/hqdefault.jpg")),
            Track(id: "4NRXx6U8ABQ", title: "Blinding Lights (Slowed)", artist: "The Weeknd", durationSeconds: 200, thumbnailURL: URL(string: "https://i.ytimg.com/vi/4NRXx6U8ABQ/hqdefault.jpg")),
            Track(id: "DyDfgMOUjCI", title: "bad guy (Sped Up)", artist: "Billie Eilish", durationSeconds: 194, thumbnailURL: URL(string: "https://i.ytimg.com/vi/DyDfgMOUjCI/hqdefault.jpg")),
            Track(id: "kJQP7kiw5Fk", title: "Despacito", artist: "Luis Fonsi", durationSeconds: 282, thumbnailURL: URL(string: "https://i.ytimg.com/vi/kJQP7kiw5Fk/hqdefault.jpg")),
            Track(id: "JGwWNGJdvx8", title: "Shape of You (Slowed)", artist: "Ed Sheeran", durationSeconds: 233, thumbnailURL: URL(string: "https://i.ytimg.com/vi/JGwWNGJdvx8/hqdefault.jpg")),
            Track(id: "2Vv-BfVoq4g", title: "Perfect (Slowed + Reverb)", artist: "Ed Sheeran", durationSeconds: 263, thumbnailURL: URL(string: "https://i.ytimg.com/vi/2Vv-BfVoq4g/hqdefault.jpg"))
        ]
        recentlyPlayed = demoTracks
        currentTrack = demoTracks[0]
        queue = demoTracks
        currentIndex = 0
        duration = 337
        currentTime = 94
        isPlaying = true
        isBuffering = false
        activeStreamBadge = "AAC 128K"
        likedTrackIDs.insert(demoTracks[0].id)
        currentLyrics = TrackLyrics(
            lines: [
                LyricLine(id: 0, timeSeconds: 78, text: "I didn't want to be the one to forget"),
                LyricLine(id: 1, timeSeconds: 84, text: "I thought of everything I'd never regret"),
                LyricLine(id: 2, timeSeconds: 90, text: "A little time with you is all that I get"),
                LyricLine(id: 3, timeSeconds: 96, text: "That's all we need because it's all we can take"),
                LyricLine(id: 4, timeSeconds: 103, text: "One thing I never see the same when you're 'round"),
                LyricLine(id: 5, timeSeconds: 110, text: "I don't believe in him, his lips on the ground")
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
