import Foundation
import MultipeerConnectivity
import Observation
import UIKit

enum ListenTogetherRole: String, Sendable {
    case idle
    case host
    case guest
}

struct ListenSyncPacket: Codable, Sendable {
    let track: Track
    let positionSeconds: Double
    let isPlaying: Bool
    let sentAtEpoch: Double
}

/// Auvalys-style *Dengar Bersama (Listen Together)* real-time sync engine:
/// - 100% Free & Serverless using Apple `MultipeerConnectivity` (local Wi-Fi / Peer-to-Peer Bluetooth)
/// - Host broadcasts track changes, play/pause, and timestamp sync (`AUR-XXXX` room code)
/// - Also generates shareable sync codes (`aurora-sync://...`) so remote friends can jump to the exact song & second!
@Observable
@MainActor
final class ListenTogetherManager: NSObject {
    private static let serviceType = "aurora-sync"

    private(set) var role: ListenTogetherRole = .idle
    private(set) var roomCode: String = ""
    private(set) var connectedPeerNames: [String] = []
    private(set) var statusText: String = "Siap membuat atau bergabung ke ruang dengar bersama"
    private(set) var lastSyncNotice: String?

    @ObservationIgnored private var myPeerID: MCPeerID?
    @ObservationIgnored private var mcSession: MCSession?
    @ObservationIgnored private var advertiser: MCNearbyServiceAdvertiser?
    @ObservationIgnored private var browser: MCNearbyServiceBrowser?
    @ObservationIgnored private var targetRoomCodeToJoin: String = ""
    @ObservationIgnored private weak var player: AudioPlayerEngine?
    @ObservationIgnored private var heartbeatTask: Task<Void, Never>?
    @ObservationIgnored private var pendingSyncLink: String?

    var isActive: Bool {
        role != .idle
    }

    func attach(player: AudioPlayerEngine) {
        self.player = player
        if let pending = pendingSyncLink {
            pendingSyncLink = nil
            _ = joinFromSyncLink(pending)
        }
    }

    func startHosting(displayName: String) {
        stopRoom()

        let code = Self.generateRoomCode()
        self.roomCode = code
        self.role = .host
        self.statusText = "Ruang aktif (\(code)) — menunggu teman di Wi-Fi / Bluetooth sekitar..."

        let peer = MCPeerID(displayName: sanitizePeerName(displayName))
        let session = MCSession(peer: peer, securityIdentity: nil, encryptionPreference: .required)
        session.delegate = self

        let adv = MCNearbyServiceAdvertiser(
            peer: peer,
            discoveryInfo: ["room": code],
            serviceType: Self.serviceType
        )
        adv.delegate = self
        adv.startAdvertisingPeer()

        self.myPeerID = peer
        self.mcSession = session
        self.advertiser = adv

        startHostHeartbeat()
    }

    func joinRoom(code rawCode: String, displayName: String) {
        let cleaned = rawCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard cleaned.count >= 4 else {
            statusText = "Masukkan kode ruang (contoh: AUR-7421)"
            return
        }

        stopRoom()
        self.roomCode = cleaned
        self.targetRoomCodeToJoin = cleaned
        self.role = .guest
        self.statusText = "Mencari ruang \(cleaned) di sekitar..."

        let peer = MCPeerID(displayName: sanitizePeerName(displayName))
        let session = MCSession(peer: peer, securityIdentity: nil, encryptionPreference: .required)
        session.delegate = self

        let br = MCNearbyServiceBrowser(peer: peer, serviceType: Self.serviceType)
        br.delegate = self
        br.startBrowsingForPeers()

        self.myPeerID = peer
        self.mcSession = session
        self.browser = br
    }

    func stopRoom() {
        heartbeatTask?.cancel()
        heartbeatTask = nil
        advertiser?.stopAdvertisingPeer()
        advertiser?.delegate = nil
        advertiser = nil
        browser?.stopBrowsingForPeers()
        browser?.delegate = nil
        browser = nil
        mcSession?.disconnect()
        mcSession?.delegate = nil
        mcSession = nil
        myPeerID = nil
        connectedPeerNames = []
        role = .idle
        roomCode = ""
        targetRoomCodeToJoin = ""
        statusText = "Ruang Dengar Bersama nonaktif"
    }

    func broadcastCurrentState() {
        guard role == .host,
              let session = mcSession,
              !session.connectedPeers.isEmpty,
              let player,
              let track = player.currentTrack else { return }

        let packet = ListenSyncPacket(
            track: track,
            positionSeconds: player.currentTime,
            isPlaying: player.isPlaying,
            sentAtEpoch: Date().timeIntervalSince1970
        )
        if let data = try? JSONEncoder().encode(packet) {
            try? session.send(data, toPeers: session.connectedPeers, with: .reliable)
        }
    }

    /// Generates a portable sync invite string using URLComponents so `&`, `=`, and `+` in titles are safely encoded.
    func shareableInviteCode() -> String? {
        guard let player, let track = player.currentTrack else { return nil }
        let sec = Int(player.currentTime.rounded())
        let activeRoom = roomCode.isEmpty ? Self.generateRoomCode() : roomCode
        var comps = URLComponents()
        comps.scheme = "aurora-sync"
        comps.host = "join"
        comps.queryItems = [
            URLQueryItem(name: "room", value: activeRoom),
            URLQueryItem(name: "v", value: track.id),
            URLQueryItem(name: "t", value: String(sec)),
            URLQueryItem(name: "title", value: track.title),
            URLQueryItem(name: "artist", value: track.artist)
        ]
        return comps.url?.absoluteString
    }

    /// Joins a pasted `aurora-sync://join?...` invite link (or queues it if called on cold launch before `attach(player:)`).
    func joinFromSyncLink(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let comps = URLComponents(string: trimmed),
              comps.scheme?.lowercased() == "aurora-sync",
              let items = comps.queryItems,
              let videoId = items.first(where: { $0.name == "v" })?.value,
              !videoId.isEmpty else {
            return false
        }
        guard let player else {
            pendingSyncLink = trimmed
            return true
        }
        let sec = Double(items.first(where: { $0.name == "t" })?.value ?? "0") ?? 0
        let title = items.first(where: { $0.name == "title" })?.value ?? "Lagu Bersama"
        let artist = items.first(where: { $0.name == "artist" })?.value ?? "YouTube Music"
        let track = Track(
            id: videoId,
            title: title,
            artist: artist,
            thumbnailURL: URL(string: "https://i.ytimg.com/vi/\(videoId)/hqdefault.jpg")
        )
        player.play(track: track, inQueue: [track])
        if sec > 1 {
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 1_200_000_000)
                self?.player?.seek(to: sec)
            }
        }
        lastSyncNotice = "Tersinkron ke \"\(title)\" pada detik \(Int(sec))s"
        return true
    }

    private func startHostHeartbeat() {
        heartbeatTask?.cancel()
        heartbeatTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                guard !Task.isCancelled, let self, self.role == .host else { return }
                self.broadcastCurrentState()
            }
        }
    }

    private func applyIncomingPacket(_ packet: ListenSyncPacket) {
        guard role == .guest, let player else { return }
        let latency = max(0, Date().timeIntervalSince1970 - packet.sentAtEpoch)
        let targetPos = packet.isPlaying ? (packet.positionSeconds + min(latency, 1.5)) : packet.positionSeconds

        if player.currentTrack?.id != packet.track.id {
            player.play(track: packet.track, inQueue: [packet.track])
            if targetPos > 1.5 {
                Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    self?.player?.seek(to: targetPos)
                }
            }
        } else {
            if abs(player.currentTime - targetPos) > 1.8 {
                player.seek(to: targetPos)
            }
            if player.isPlaying != packet.isPlaying {
                player.togglePlayPause()
            }
        }
        lastSyncNotice = "Sinkron: \(packet.track.title)"
    }

    private func sanitizePeerName(_ name: String) -> String {
        let cleaned = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? UIDevice.current.name : String(cleaned.prefix(36))
    }

    private static func generateRoomCode() -> String {
        let digits = Int.random(in: 1000...9999)
        return "AUR-\(digits)"
    }
}

extension ListenTogetherManager: MCSessionDelegate {
    nonisolated func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {
        let peerName = peerID.displayName
        let connectedNames = session.connectedPeers.map(\.displayName)
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.connectedPeerNames = connectedNames
            switch state {
            case .connected:
                self.statusText = "Terhubung dengan \(connectedNames.joined(separator: ", "))"
                if self.role == .host {
                    self.broadcastCurrentState()
                }
            case .connecting:
                self.statusText = "Menghubungkan ke \(peerName)..."
            case .notConnected:
                self.statusText = connectedNames.isEmpty
                    ? (self.role == .host ? "Menunggu teman di ruang \(self.roomCode)..." : "Terputus dari host")
                    : "Terhubung dengan \(connectedNames.joined(separator: ", "))"
            @unknown default:
                break
            }
        }
    }

    nonisolated func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {
        guard let packet = try? JSONDecoder().decode(ListenSyncPacket.self, from: data) else { return }
        Task { @MainActor [weak self] in
            self?.applyIncomingPacket(packet)
        }
    }

    nonisolated func session(_ session: MCSession, didReceive stream: InputStream, withName streamName: String, fromPeer peerID: MCPeerID) {}
    nonisolated func session(_ session: MCSession, didStartReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, with progress: Progress) {}
    nonisolated func session(_ session: MCSession, didFinishReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, at localURL: URL?, withError error: Error?) {}
}

extension ListenTogetherManager: MCNearbyServiceAdvertiserDelegate {
    nonisolated func advertiser(
        _ advertiser: MCNearbyServiceAdvertiser,
        didReceiveInvitationFromPeer peerID: MCPeerID,
        withContext context: Data?,
        invitationHandler: @escaping (Bool, MCSession?) -> Void
    ) {
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.role == .host, let session = self.mcSession else {
                    invitationHandler(false, nil)
                    return
                }
                invitationHandler(true, session)
            }
        }
    }
}

extension ListenTogetherManager: MCNearbyServiceBrowserDelegate {
    nonisolated func browser(_ browser: MCNearbyServiceBrowser, foundPeer peerID: MCPeerID, withDiscoveryInfo info: [String: String]?) {
        let advertisedRoom = info?["room"]?.uppercased() ?? ""
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.role == .guest, let session = self.mcSession else { return }
                guard !session.connectedPeers.contains(peerID) else { return }
                if advertisedRoom == self.targetRoomCodeToJoin || self.targetRoomCodeToJoin == "AUTO" {
                    browser.invitePeer(peerID, to: session, withContext: nil, timeout: 15)
                }
            }
        }
    }

    nonisolated func browser(_ browser: MCNearbyServiceBrowser, lostPeer peerID: MCPeerID) {}
}
