import CoreImage
import SwiftUI
import UIKit

struct AmbientPalette: Equatable, Sendable {
    let primary: Color
    let secondary: Color
    let tertiary: Color

    static let defaultAurora = AmbientPalette(
        primary: Color(red: 0.16, green: 0.24, blue: 0.62),
        secondary: Color(red: 0.08, green: 0.42, blue: 0.56),
        tertiary: Color(red: 0.34, green: 0.14, blue: 0.50)
    )
}

/// Extracts dominant vibrant multi-zone colors from album artwork via CoreImage `CIAreaAverage`.
actor ArtworkColorExtractor {
    static let shared = ArtworkColorExtractor()

    private static let maxCacheEntries = 120
    private let context = CIContext(options: [.workingColorSpace: NSNull()])
    private var cache: [URL: AmbientPalette] = [:]
    private var cacheOrder: [URL] = []

    private init() {}

    func palette(for url: URL?) async -> AmbientPalette {
        guard let url else { return .defaultAurora }
        if let cached = cache[url] {
            touchCacheKey(url)
            return cached
        }
        guard let image = await ImageCacheStore.shared.image(for: url),
              let ciImage = CIImage(image: image) else {
            return .defaultAurora
        }

        let extent = ciImage.extent
        guard extent.width > 4, extent.height > 4 else { return .defaultAurora }

        let topRect = CGRect(x: extent.minX, y: extent.midY, width: extent.width * 0.6, height: extent.height * 0.5)
        let midRect = CGRect(x: extent.width * 0.2, y: extent.height * 0.2, width: extent.width * 0.6, height: extent.height * 0.6)
        let bottomRect = CGRect(x: extent.width * 0.4, y: extent.minY, width: extent.width * 0.6, height: extent.height * 0.5)

        let c1 = boostVibrancy(averageColor(in: ciImage, rect: topRect))
        let c2 = boostVibrancy(averageColor(in: ciImage, rect: midRect))
        let c3 = boostVibrancy(averageColor(in: ciImage, rect: bottomRect))

        let extracted = AmbientPalette(primary: c1, secondary: c2, tertiary: c3)
        storeInCache(extracted, forKey: url)
        return extracted
    }

    private func touchCacheKey(_ key: URL) {
        if let idx = cacheOrder.firstIndex(of: key) {
            cacheOrder.remove(at: idx)
            cacheOrder.append(key)
        }
    }

    private func storeInCache(_ palette: AmbientPalette, forKey key: URL) {
        if let idx = cacheOrder.firstIndex(of: key) {
            cacheOrder.remove(at: idx)
        }
        cache[key] = palette
        cacheOrder.append(key)
        while cacheOrder.count > Self.maxCacheEntries {
            let oldest = cacheOrder.removeFirst()
            cache.removeValue(forKey: oldest)
        }
    }

    private func averageColor(in image: CIImage, rect: CGRect) -> UIColor {
        let extentVector = CIVector(
            x: rect.origin.x,
            y: rect.origin.y,
            z: rect.size.width,
            w: rect.size.height
        )
        guard let filter = CIFilter(
            name: "CIAreaAverage",
            parameters: [
                kCIInputImageKey: image,
                kCIInputExtentKey: extentVector
            ]
        ),
        let output = filter.outputImage else {
            return UIColor(red: 0.16, green: 0.24, blue: 0.62, alpha: 1)
        }

        var bitmap = [UInt8](repeating: 0, count: 4)
        context.render(
            output,
            toBitmap: &bitmap,
            rowBytes: 4,
            bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
            format: .RGBA8,
            colorSpace: CGColorSpaceCreateDeviceRGB()
        )
        return UIColor(
            red: CGFloat(bitmap[0]) / 255.0,
            green: CGFloat(bitmap[1]) / 255.0,
            blue: CGFloat(bitmap[2]) / 255.0,
            alpha: 1.0
        )
    }

    private func boostVibrancy(_ color: UIColor) -> Color {
        var h: CGFloat = 0
        var s: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        color.getHue(&h, saturation: &s, brightness: &b, alpha: &a)

        // Keep dark-mode legibility high while letting artwork hues bleed richly through Liquid Glass
        let tunedSaturation = min(max(s * 1.28, 0.35), 0.85)
        let tunedBrightness = min(max(b * 0.85, 0.22), 0.62)
        return Color(hue: Double(h), saturation: Double(tunedSaturation), brightness: Double(tunedBrightness))
    }
}
