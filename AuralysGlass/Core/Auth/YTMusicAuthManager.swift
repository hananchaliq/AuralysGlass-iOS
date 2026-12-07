import CryptoKit
import Foundation
import Observation
import WebKit

/// Generates Google InnerTube `SAPISIDHASH` authorization header values.
enum SAPISIDHasher {
    static func authorizationHeader(
        sapisid: String,
        origin: String = "https://music.youtube.com",
        timestamp: Int = Int(Date().timeIntervalSince1970)
    ) -> String {
        let raw = "\(timestamp) \(sapisid) \(origin)"
        let digest = Insecure.SHA1.hash(data: Data(raw.utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return "SAPISIDHASH \(timestamp)_\(hex)"
    }
}

@Observable
@MainActor
final class YTMusicAuthManager {
    private(set) var session: YTMusicSession?
    private(set) var isSyncingProfile = false
    var showLoginSheet = false
    var lastAuthError: String?

    var isSignedIn: Bool {
        session?.isValid == true
    }

    var displayName: String {
        session?.profile?.displayName ?? (isSignedIn ? "YouTube Music Account" : "Guest Mode")
    }

    var accountHandle: String {
        if let handle = session?.profile?.handle, !handle.isEmpty {
            return handle
        }
        return isSignedIn ? "Synced with YouTube Music" : "Sign in to sync library & playlists"
    }

    var avatarURL: URL? {
        session?.profile?.avatarURL
    }

    init() {
        self.session = KeychainStore.shared.loadSession()
    }

    func completeLogin(cookies: [String: String]) async {
        guard cookies["SAPISID"] != nil || cookies["__Secure-3PAPISID"] != nil else {
            lastAuthError = "Sesi Google belum lengkap. Silakan selesaikan login hingga halaman YouTube Music terbuka."
            return
        }

        let newSession = YTMusicSession(
            cookies: cookies,
            updatedAt: Date(),
            profile: session?.profile
        )

        do {
            try KeychainStore.shared.saveSession(newSession)
            self.session = newSession
            self.lastAuthError = nil
            self.showLoginSheet = false
            await refreshProfile()
        } catch {
            self.lastAuthError = error.localizedDescription
        }
    }

    func refreshProfile() async {
        guard var current = session, current.isValid else { return }
        isSyncingProfile = true
        defer { isSyncingProfile = false }

        if let profile = await YTMusicClient.shared.fetchAccountProfile(session: current) {
            current.profile = profile
            self.session = current
            try? KeychainStore.shared.saveSession(current)
        }
    }

    func signOut() async {
        KeychainStore.shared.clearSession()
        self.session = nil
        self.lastAuthError = nil

        let dataStore = WKWebsiteDataStore.default()
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        await dataStore.removeData(ofTypes: types, modifiedSince: .distantPast)
    }

    func signedHeaders(origin: String = "https://music.youtube.com") -> [String: String] {
        guard let session, let sapisid = session.sapisid else {
            return [:]
        }
        return [
            "Authorization": SAPISIDHasher.authorizationHeader(sapisid: sapisid, origin: origin),
            "Cookie": session.cookieHeaderValue,
            "X-Goog-AuthUser": "0",
            "X-Origin": origin
        ]
    }
}
