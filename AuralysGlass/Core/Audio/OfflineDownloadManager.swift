import Foundation
import Observation

enum OfflineDownloadError: LocalizedError {
    case invalidTrackIdentifier
    case hlsOfflineUnsupported

    var errorDescription: String? {
        switch self {
        case .invalidTrackIdentifier:
            return "Track identifier contains unsafe characters."
        case .hlsOfflineUnsupported:
            return "HLS streaming tracks cannot be saved directly as offline M4A files."
        }
    }
}

actor OfflineStorageActor {
    private let folderURL: URL
    private let indexURL: URL
    private var records: [String: OfflineTrackRecord] = [:]
    private var normalizedTrackIDs: Set<String> = []

    init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let folder = docs.appendingPathComponent("AuralysOffline", isDirectory: true)
        self.folderURL = folder
        self.indexURL = folder.appendingPathComponent("offline_index.json")

        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        self.records = Self.loadIndexSynchronously(from: indexURL)
    }

    private func validatedFileURL(forFilename filename: String) throws -> URL {
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-.")
        guard !filename.isEmpty,
              !filename.contains(".."),
              !filename.contains("/"),
              filename.unicodeScalars.allSatisfy({ allowed.contains($0) }) else {
            throw OfflineDownloadError.invalidTrackIdentifier
        }
        let destination = folderURL.appendingPathComponent(filename).standardizedFileURL
        let basePrefix = folderURL.standardizedFileURL.path + "/"
        guard destination.path.hasPrefix(basePrefix) else {
            throw OfflineDownloadError.invalidTrackIdentifier
        }
        return destination
    }

    func allRecords() -> [OfflineTrackRecord] {
        records.values.sorted { $0.downloadedAt > $1.downloadedAt }
    }

    func fileURL(for trackID: String) -> URL? {
        guard let rec = records[trackID],
              let url = try? validatedFileURL(forFilename: rec.localFilename),
              FileManager.default.fileExists(atPath: url.path) else {
            return nil
        }
        // Check & normalize previously downloaded YouTube fMP4 files at most once per session
        if normalizedTrackIDs.insert(trackID).inserted {
            MP4DurationNormalizer.normalizeFragmentedMP4File(at: url)
        }
        return url
    }

    func saveDownloadedFile(
        tempURL: URL,
        track: Track
    ) throws -> OfflineTrackRecord {
        let safeID = track.id.filter { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" }
        guard !safeID.isEmpty else {
            throw OfflineDownloadError.invalidTrackIdentifier
        }
        let filename = "\(safeID).m4a"
        let destination = try validatedFileURL(forFilename: filename)

        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.moveItem(at: tempURL, to: destination)
        // Patch YouTube fMP4 moov/mdhd duration so Apple AVPlayer always reads exact 1.0x length
        MP4DurationNormalizer.normalizeFragmentedMP4File(at: destination)

        let attrs = try? FileManager.default.attributesOfItem(atPath: destination.path)
        let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0

        let record = OfflineTrackRecord(
            id: track.id,
            track: track,
            localFilename: filename,
            fileSizeBytes: size,
            downloadedAt: Date()
        )
        records[track.id] = record
        try persistIndex()
        return record
    }

    func remove(trackID: String) throws {
        if let rec = records[trackID],
           let fileURL = try? validatedFileURL(forFilename: rec.localFilename) {
            try? FileManager.default.removeItem(at: fileURL)
        }
        records[trackID] = nil
        try persistIndex()
    }

    func removeAll() throws {
        for rec in records.values {
            if let fileURL = try? validatedFileURL(forFilename: rec.localFilename) {
                try? FileManager.default.removeItem(at: fileURL)
            }
        }
        records.removeAll()
        try persistIndex()
    }

    private func persistIndex() throws {
        let data = try JSONEncoder().encode(Array(records.values))
        try data.write(to: indexURL, options: .atomic)
    }

    private static func loadIndexSynchronously(from url: URL) -> [String: OfflineTrackRecord] {
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([OfflineTrackRecord].self, from: data) else {
            return [:]
        }
        return Dictionary(uniqueKeysWithValues: decoded.map { ($0.id, $0) })
    }
}

@Observable
@MainActor
final class OfflineDownloadManager {
    private(set) var downloadedRecords: [OfflineTrackRecord] = []
    private(set) var activeDownloadIDs: Set<String> = []
    private(set) var batchDownloadTitle: String?
    private(set) var batchDownloadCompleted: Int = 0
    private(set) var batchDownloadTotal: Int = 0
    var lastDownloadError: String?

    private let storage = OfflineStorageActor()
    @ObservationIgnored private var batchDownloadTask: Task<Void, Never>?

    var isBatchDownloading: Bool {
        batchDownloadTask != nil && batchDownloadTotal > 0
    }

    var batchProgress: Double {
        guard batchDownloadTotal > 0 else { return 0 }
        return min(1.0, Double(batchDownloadCompleted) / Double(batchDownloadTotal))
    }

    var totalStorageFormatted: String {
        let bytes = downloadedRecords.reduce(Int64(0)) { $0 + $1.fileSizeBytes }
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    init() {
        Task {
            await reload()
        }
    }

    func reload() async {
        downloadedRecords = await storage.allRecords()
    }

    func isDownloaded(_ trackID: String) -> Bool {
        downloadedRecords.contains { $0.id == trackID }
    }

    func isDownloading(_ trackID: String) -> Bool {
        activeDownloadIDs.contains(trackID)
    }

    func localURL(for trackID: String) async -> URL? {
        await storage.fileURL(for: trackID)
    }

    func download(track: Track, session: YTMusicSession?, quality: AudioQuality) async {
        guard !isDownloaded(track.id), !activeDownloadIDs.contains(track.id) else { return }
        activeDownloadIDs.insert(track.id)
        defer { activeDownloadIDs.remove(track.id) }

        do {
            let stream = try await StreamExtractor.shared.resolveStream(
                videoId: track.id,
                quality: quality,
                session: session
            )
            guard !stream.isHLS else {
                throw OfflineDownloadError.hlsOfflineUnsupported
            }
            var request = URLRequest(url: stream.url)
            request.setValue(stream.userAgent, forHTTPHeaderField: "User-Agent")

            let (tempURL, response) = try await URLSession.shared.download(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                try? FileManager.default.removeItem(at: tempURL)
                throw YTMusicError.networkFailure((response as? HTTPURLResponse)?.statusCode ?? 0)
            }

            _ = try await storage.saveDownloadedFile(tempURL: tempURL, track: track)
            await reload()
            lastDownloadError = nil
        } catch {
            lastDownloadError = "Download failed for \(track.title): \(error.localizedDescription)"
        }
    }

    func downloadPlaylist(
        title: String,
        tracks: [Track],
        session: YTMusicSession?,
        quality: AudioQuality
    ) {
        let pending = tracks.filter { !isDownloaded($0.id) }
        guard !pending.isEmpty else { return }

        batchDownloadTask?.cancel()
        batchDownloadTitle = title
        batchDownloadCompleted = 0
        batchDownloadTotal = pending.count

        batchDownloadTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                self.batchDownloadTask = nil
                self.batchDownloadTitle = nil
                self.batchDownloadCompleted = 0
                self.batchDownloadTotal = 0
            }
            for track in pending {
                if Task.isCancelled { break }
                await self.download(track: track, session: session, quality: quality)
                if Task.isCancelled { break }
                self.batchDownloadCompleted += 1
            }
        }
    }

    func cancelBatchDownload() {
        batchDownloadTask?.cancel()
        batchDownloadTask = nil
        batchDownloadTitle = nil
        batchDownloadCompleted = 0
        batchDownloadTotal = 0
    }

    func delete(trackID: String) async {
        try? await storage.remove(trackID: trackID)
        await reload()
    }

    func clearAllDownloads() async {
        try? await storage.removeAll()
        await reload()
    }
}
