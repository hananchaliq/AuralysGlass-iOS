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

    // MARK: - Lyrics & Like State
    private(set) var currentLyrics: TrackLyrics?
    private(set) var isLoadingLyrics = false
    private(set) var likedTrackIDs: Set<String> = []
    private(set) var recentlyPlayed: [Track] = []

    // MARK: - Modes & Preferences
    var isShuffleEnabled = false
    var repeatMode: RepeatMode = .off
    var autoplayEnabled = true
    var preferredQuality: AudioQuality = .high {
        didSet {
            UserDefaults.standard.set(preferredQuality.rawValue, forKey: "auralys_audio_quality")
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
    private var artworkImageCache: UIImage?

    private weak var authManager: YTMusicAuthManager?
    private weak var downloadManager: OfflineDownloadManager?

    init() {
        if let saved = UserDefaults.standard.string(forKey: "auralys_audio_quality"),
           let parsed = AudioQuality(rawValue: saved) {
            self.preferredQuality = parsed
        }
        configureAudioSession()
        configureTimeObserver()
        configureRemoteCommands()
        configureNotifications()
        loadRecentlyPlayed()
    }

    func attach(authManager: YTMusicAuthManager, downloadManager: OfflineDownloadManager) {
        self.authManager = authManager
        self.downloadManager = downloadManager
    }

    // MARK: - Public Controls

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
            player.play()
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

        guard let session = authManager?.session, session.isValid else { return }
        do {
            try await YTMusicClient.shared.setLikeStatus(
                videoId: track.id,
                status: currentlyLiked ? .indifferent : .like,
                session: session
            )
        } catch {
            // Keep optimistic state if offline, revert only on explicit auth failure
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
        isBuffering = true
        currentTime = 0
        duration = max(track.durationSeconds, 0)
        currentLyrics = nil
        artworkImageCache = nil
        recordRecentlyPlayed(track)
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

        // Fetch artwork for Lock Screen & Control Center
        Task { [weak self] in
            guard let self, let artURL = track.highResArtworkURL else { return }
            if let img = await ImageCacheStore.shared.image(for: artURL),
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

                self.configureAudioSession()
                self.player.automaticallyWaitsToMinimizeStalling = true
                self.player.replaceCurrentItem(with: playerItem)
                self.player.play()
                self.isPlaying = true
                self.isBuffering = false
                self.updateNowPlayingPlaybackInfo()

                // Pre-populate autoplay queue if user started a single track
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
            // Silent fallback — radio autoplay is best-effort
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
        let interval = CMTime(seconds: 0.25, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor in
                guard let self else { return }
                let sec = time.seconds
                if sec.isFinite && sec >= 0 {
                    self.currentTime = sec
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
                        self.player.play()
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
            player.play()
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
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0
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

    // MARK: - Local Recent History

    func loadDemoPreviewStateIfRequested() {
        let args = ProcessInfo.processInfo.arguments
        guard args.contains("--preview-demo") else { return }

        let demoTrack = Track(
            id: "khnokW3Mw24",
            title: "Instant Crush (feat. Julian Casablancas)",
            artist: "Daft Punk",
            album: "Random Access Memories",
            durationSeconds: 337,
            thumbnailURL: URL(string: "https://i.ytimg.com/vi/khnokW3Mw24/hqdefault.jpg")
        )
        currentTrack = demoTrack
        queue = [demoTrack]
        currentIndex = 0
        duration = 337
        currentTime = 94
        isPlaying = true
        isBuffering = false
        activeStreamBadge = "AAC 128K"
        likedTrackIDs.insert(demoTrack.id)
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
            UserDefaults.standard.set(data, forKey: "auralys_recent_tracks")
        }
    }

    private func loadRecentlyPlayed() {
        guard let data = UserDefaults.standard.data(forKey: "auralys_recent_tracks"),
              let decoded = try? JSONDecoder().decode([Track].self, from: data) else {
            return
        }
        recentlyPlayed = decoded
    }
}
