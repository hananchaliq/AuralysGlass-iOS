import SwiftUI
import UIKit

actor ImageCacheStore {
    static let shared = ImageCacheStore()

    private let memoryCache = NSCache<NSURL, UIImage>()
    private var inFlight: [URL: Task<UIImage?, Never>] = [:]

    private init() {
        memoryCache.countLimit = 180
        memoryCache.totalCostLimit = 64 * 1024 * 1024
    }

    func image(for url: URL) async -> UIImage? {
        if let cached = memoryCache.object(forKey: url as NSURL) {
            return cached
        }
        if let existingTask = inFlight[url] {
            return await existingTask.value
        }

        let task = Task<UIImage?, Never> {
            var req = URLRequest(url: url)
            req.cachePolicy = .returnCacheDataElseLoad
            req.timeoutInterval = 15
            guard let (data, _) = try? await URLSession.shared.data(for: req),
                  let image = UIImage(data: data) else {
                return nil
            }
            return image
        }
        inFlight[url] = task
        let img = await task.value
        inFlight[url] = nil
        if let img {
            memoryCache.setObject(img, forKey: url as NSURL)
        }
        return img
    }
}

struct CachedArtworkView: View {
    let url: URL?
    let cornerRadius: CGFloat
    var fallbackIcon: String = "music.note"

    @State private var loadedImage: UIImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            AuralysTheme.deepSurface,
                            AuralysTheme.obsidianBase.opacity(0.95)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            if let loadedImage {
                Image(uiImage: loadedImage)
                    .resizable()
                    .scaledToFill()
                    .transition(.opacity.animation(.easeOut(duration: 0.22)))
            } else {
                Image(systemName: fallbackIcon)
                    .font(.title2.weight(.medium))
                    .foregroundStyle(AuralysTheme.textTertiary)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.6)
        )
        .task(id: url) {
            guard let url else {
                loadedImage = nil
                return
            }
            loadedImage = await ImageCacheStore.shared.image(for: url)
        }
    }
}
