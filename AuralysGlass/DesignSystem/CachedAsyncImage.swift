import CryptoKit
import SwiftUI
import UIKit

/// High-performance memory + disk artwork cache with off-main-thread thumbnail downsampling
/// to keep scrolling locked at 60/120fps ProMotion with minimal RAM.
actor ImageCacheStore {
    static let shared = ImageCacheStore()

    private let memoryCache = NSCache<NSString, UIImage>()
    private var inFlight: [String: Task<UIImage?, Never>] = [:]
    private let diskDirectory: URL

    private init() {
        memoryCache.countLimit = 220
        memoryCache.totalCostLimit = 48 * 1024 * 1024

        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let folder = caches.appendingPathComponent("AuroraArtworkCache", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        self.diskDirectory = folder
    }

    func image(for url: URL, maxPixelSize: CGFloat = 320) async -> UIImage? {
        let cacheKey = "\(url.absoluteString)_\(Int(maxPixelSize))"
        if let cached = memoryCache.object(forKey: cacheKey as NSString) {
            return cached
        }
        if let existingTask = inFlight[cacheKey] {
            return await existingTask.value
        }

        let diskPath = diskFileURL(for: url)
        let task = Task.detached(priority: .userInitiated) { () -> UIImage? in
            let rawData: Data
            if let diskData = try? Data(contentsOf: diskPath) {
                rawData = diskData
            } else {
                var req = URLRequest(url: url)
                req.cachePolicy = .returnCacheDataElseLoad
                req.timeoutInterval = 14
                guard let (fetched, _) = try? await URLSession.shared.data(for: req) else {
                    return nil
                }
                rawData = fetched
                try? fetched.write(to: diskPath, options: .atomic)
            }

            guard let decoded = UIImage(data: rawData) else { return nil }
            let cropped = Self.trimLetterboxIfNeeded(decoded, url: url)
            let target = CGSize(width: maxPixelSize, height: maxPixelSize)
            if let thumb = await cropped.byPreparingThumbnail(ofSize: target) {
                return thumb
            }
            return cropped
        }

        inFlight[cacheKey] = task
        let result = await task.value
        inFlight[cacheKey] = nil

        if let result {
            memoryCache.setObject(result, forKey: cacheKey as NSString)
        }
        return result
    }

    func clearDiskCache() {
        memoryCache.removeAllObjects()
        if let files = try? FileManager.default.contentsOfDirectory(at: diskDirectory, includingPropertiesForKeys: nil) {
            for file in files {
                try? FileManager.default.removeItem(at: file)
            }
        }
    }

    func diskCacheFormattedSize() -> String {
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: diskDirectory,
            includingPropertiesForKeys: [.fileSizeKey]
        ) else {
            return "0 KB"
        }
        var total: Int64 = 0
        for file in files {
            if let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize {
                total += Int64(size)
            }
        }
        return ByteCountFormatter.string(fromByteCount: total, countStyle: .file)
    }

    private func diskFileURL(for url: URL) -> URL {
        let digest = SHA256.hash(data: Data(url.absoluteString.utf8))
        let name = digest.prefix(12).map { String(format: "%02x", $0) }.joined()
        return diskDirectory.appendingPathComponent("\(name).img")
    }

    /// Trims standard 4:3 YouTube `hqdefault.jpg` top/bottom black letterbox bars into a clean full-bleed square.
    private static func trimLetterboxIfNeeded(_ image: UIImage, url: URL) -> UIImage {
        guard url.absoluteString.contains("ytimg.com"),
              url.absoluteString.contains("hqdefault"),
              let cg = image.cgImage else {
            return image
        }
        let w = CGFloat(cg.width)
        let h = CGFloat(cg.height)
        guard w > h, h > 0 else { return image }
        // YouTube 480x360 hqdefault embeds 16:9 content (480x270) centered vertically -> 45px black top & bottom
        let innerH = h * 0.74
        let side = min(w, innerH)
        let cropRect = CGRect(
            x: (w - side) * 0.5,
            y: (h - side) * 0.5,
            width: side,
            height: side
        ).integral
        guard let cut = cg.cropping(to: cropRect) else { return image }
        return UIImage(cgImage: cut, scale: image.scale, orientation: image.imageOrientation)
    }
}

/// Strictly bounded artwork image view:
/// Uses `Color.clear.overlay { Image.scaledToFill() }.clipped()` so non-square 16:9 / 4:3 YouTube thumbnails
/// NEVER overflow layout bounds and always crop cleanly edge-to-edge.
struct CachedArtworkView: View {
    let url: URL?
    let cornerRadius: CGFloat
    var fallbackIcon: String = "music.note"
    var maxPixelSize: CGFloat = 320
    var showPlayBadge: Bool = false

    @State private var loadedImage: UIImage?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        Color.clear
            .overlay {
                ZStack {
                    AuralysTheme.cardSurface

                    if let loadedImage {
                        Image(uiImage: loadedImage)
                            .resizable()
                            .scaledToFill()
                    } else {
                        Image(systemName: fallbackIcon)
                            .font(.title3.weight(.medium))
                            .foregroundStyle(AuralysTheme.textTertiary)
                    }
                }
            }
            .clipped()
            .clipShape(shape)
            .overlay(
                shape.strokeBorder(Color.white.opacity(0.08), lineWidth: 0.5)
            )
            .overlay(alignment: .bottomTrailing) {
                if showPlayBadge {
                    Circle()
                        .fill(Color.white)
                        .frame(width: 34, height: 34)
                        .overlay {
                            Image(systemName: "play.fill")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(.black)
                                .offset(x: 1)
                        }
                        .shadow(color: .black.opacity(0.35), radius: 6, y: 3)
                        .padding(10)
                }
            }
            .task(id: url) {
                guard let url else {
                    loadedImage = nil
                    return
                }
                loadedImage = await ImageCacheStore.shared.image(for: url, maxPixelSize: maxPixelSize)
            }
    }
}
