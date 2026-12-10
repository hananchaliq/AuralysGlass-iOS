import Foundation

/// Zero-cost real-time lyrics translator (Auvalys-style Translate toggle: Asli / Indonesia / English).
/// Uses batched requests with in-memory caching so translating a full song takes ~0.4s and zero API keys.
actor LyricsTranslationService {
    static let shared = LyricsTranslationService()

    private static let maxCacheEntries = 120
    private var cache: [String: [Int: String]] = [:]
    private var cacheOrder: [String] = []

    private init() {}

    func translate(
        trackID: String,
        lines: [LyricLine],
        targetLanguage: LyricsTranslationLanguage
    ) async -> [Int: String] {
        guard let targetCode = targetLanguage.targetCode else { return [:] }
        let cacheKey = "\(trackID)_\(targetCode)"
        if let cached = cache[cacheKey] {
            touchCacheKey(cacheKey)
            return cached
        }

        let translatable = lines.filter { line in
            let t = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
            return !t.isEmpty && t != "•••" && t != "♪"
        }
        guard !translatable.isEmpty else { return [:] }

        var output: [Int: String] = [:]
        let chunkSize = 14

        for start in stride(from: 0, to: translatable.count, by: chunkSize) {
            if Task.isCancelled { return [:] }
            let chunk = Array(translatable[start..<min(start + chunkSize, translatable.count)])
            let joined = chunk.map(\.text).joined(separator: "\n")
            if let translatedLines = await translateBatch(joined, targetCode: targetCode) {
                for (offset, line) in chunk.enumerated() where offset < translatedLines.count {
                    let translated = translatedLines[offset].trimmingCharacters(in: .whitespacesAndNewlines)
                    if !translated.isEmpty && translated.lowercased() != line.text.lowercased() {
                        output[line.id] = translated
                    }
                }
            }
        }

        if !Task.isCancelled && !output.isEmpty {
            storeInCache(output, forKey: cacheKey)
        }
        return output
    }

    private func touchCacheKey(_ key: String) {
        if let idx = cacheOrder.firstIndex(of: key) {
            cacheOrder.remove(at: idx)
            cacheOrder.append(key)
        }
    }

    private func storeInCache(_ translations: [Int: String], forKey key: String) {
        if let idx = cacheOrder.firstIndex(of: key) {
            cacheOrder.remove(at: idx)
        }
        cache[key] = translations
        cacheOrder.append(key)
        while cacheOrder.count > Self.maxCacheEntries {
            let oldest = cacheOrder.removeFirst()
            cache.removeValue(forKey: oldest)
        }
    }

    private func translateBatch(_ text: String, targetCode: String) async -> [String]? {
        var components = URLComponents(string: "https://translate.googleapis.com/translate_a/single")
        components?.queryItems = [
            URLQueryItem(name: "client", value: "gtx"),
            URLQueryItem(name: "sl", value: "auto"),
            URLQueryItem(name: "tl", value: targetCode),
            URLQueryItem(name: "dt", value: "t"),
            URLQueryItem(name: "q", value: text)
        ]
        guard let url = components?.url else { return nil }

        var request = URLRequest(url: url)
        request.timeoutInterval = 12
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X)", forHTTPHeaderField: "User-Agent")

        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse,
              (200...299).contains(http.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data) as? [Any],
              let sentences = json.first as? [[Any]] else {
            return nil
        }

        let merged = sentences.compactMap { $0.first as? String }.joined()
        return merged.components(separatedBy: .newlines)
    }
}
