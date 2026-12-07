import CryptoKit
import Foundation

/// Privacy-preserving SponsorBlock client ported from Metrolist (`SponsorBlock.kt`).
/// Queries only the 4-character SHA-256 hash prefix of the YouTube video ID so the full ID is never sent.
actor SponsorBlockService {
    static let shared = SponsorBlockService()

    private static let allowedCategories: Set<String> = [
        "sponsor",
        "selfpromo",
        "interaction",
        "music_offtopic",
        "intro",
        "outro"
    ]

    private var cache: [String: [SponsorBlockSegment]] = [:]

    private init() {}

    func segments(for videoId: String) async -> [SponsorBlockSegment] {
        if let cached = cache[videoId] {
            return cached
        }

        let digest = SHA256.hash(data: Data(videoId.utf8))
        let hexPrefix = digest.prefix(2).map { String(format: "%02x", $0) }.joined()

        var components = URLComponents(string: "https://sponsor.ajay.app/api/skipSegments/\(hexPrefix)")
        components?.queryItems = [
            URLQueryItem(
                name: "categories",
                value: "[\"sponsor\",\"selfpromo\",\"interaction\",\"music_offtopic\"]"
            )
        ]

        guard let url = components?.url else { return [] }

        var request = URLRequest(url: url)
        request.timeoutInterval = 8
        request.setValue("Aurora/2.0 (iOS)", forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                cache[videoId] = []
                return []
            }
            let parsed = Self.parseSegments(from: data, videoId: videoId)
            cache[videoId] = parsed
            return parsed
        } catch {
            return []
        }
    }

    static func parseSegments(from data: Data, videoId: String) -> [SponsorBlockSegment] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
              let videoEntry = root.first(where: { ($0["videoID"] as? String) == videoId }),
              let rawSegments = videoEntry["segments"] as? [[String: Any]] else {
            return []
        }

        var result: [SponsorBlockSegment] = []
        for seg in rawSegments {
            guard let category = seg["category"] as? String,
                  allowedCategories.contains(category),
                  let times = seg["segment"] as? [Double],
                  times.count == 2,
                  times[1] - times[0] >= 1.0 else {
                continue
            }
            result.append(SponsorBlockSegment(
                startSeconds: times[0],
                endSeconds: times[1],
                category: category
            ))
        }
        return result.sorted { $0.startSeconds < $1.startSeconds }
    }
}
