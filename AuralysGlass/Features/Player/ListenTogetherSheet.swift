import SwiftUI
import UIKit

/// Cross-OS *Dengar Bersama (Listen Together)* Room Control Sheet:
/// - Mode 1 (Default): Internet Room (`aurora.naan.my.id/api/listen`) with 1-tap `AUR-XXXX`, Share Sheet & zero-gap NTP nudge
/// - Mode 2: Unified LAN WebSocket (`ws://<ip>:41729`) compatible with Windows & Android LAN hosts
struct ListenTogetherSheet: View {
    @Environment(ListenTogetherManager.self) private var listenManager
    @Environment(AudioPlayerEngine.self) private var player
    @Environment(YTMusicAuthManager.self) private var authManager
    @Environment(\.dismiss) private var dismiss

    @State private var selectedMode: ListenTogetherMode = .internet
    @State private var joinInput = ""
    @State private var lanHostInput = ""
    @State private var lanRoomInput = ""
    @State private var copiedNotice = false

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    // Live Room Status Banner
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 12) {
                            Image(systemName: listenManager.isActive ? "dot.radiowaves.left.and.right" : "person.2.wave.2.fill")
                                .font(.title2.weight(.bold))
                                .foregroundStyle(listenManager.isActive ? AuralysTheme.accentMint : AuralysTheme.accentCyan)
                                .frame(width: 48, height: 48)
                                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 8) {
                                    Text(listenManager.isActive && !listenManager.roomCode.isEmpty
                                        ? "Ruang \(listenManager.roomCode)"
                                        : "Dengar Bersama Lintas OS")
                                        .font(.headline.weight(.bold))
                                        .foregroundStyle(.white)
                                    if listenManager.isConnecting {
                                        ProgressView()
                                            .tint(AuralysTheme.accentCyan)
                                            .scaleEffect(0.75)
                                    }
                                }
                                Text(listenManager.statusText)
                                    .font(.caption)
                                    .foregroundStyle(AuralysTheme.textSecondary)
                            }
                        }

                        if listenManager.isActive {
                            HStack(spacing: 12) {
                                Label("\(max(1, listenManager.peersCount)) pendengar", systemImage: "person.2.fill")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(AuralysTheme.accentMint)

                                if listenManager.mode == .internet {
                                    Label(String(format: "NTP %+.0f ms", listenManager.clockOffsetMs), systemImage: "clock.badge.checkmark")
                                        .font(.caption2.monospacedDigit().weight(.semibold))
                                        .foregroundStyle(AuralysTheme.textSecondary)
                                }
                            }
                        }

                        if let notice = listenManager.lastSyncNotice {
                            Text(notice)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(AuralysTheme.accentCyan)
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(AuralysTheme.cardSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(
                                listenManager.isActive ? AuralysTheme.accentMint.opacity(0.35) : AuralysTheme.hairlineBorder,
                                lineWidth: 0.8
                            )
                    )

                    // Mode Picker (Internet Default | LAN WebSocket)
                    if !listenManager.isActive {
                        HStack(spacing: 4) {
                            ForEach(ListenTogetherMode.allCases) { m in
                                let active = selectedMode == m
                                Button {
                                    Haptics.selection()
                                    withAnimation(AuralysTheme.navLensSpring) {
                                        selectedMode = m
                                    }
                                } label: {
                                    Text(m.rawValue)
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(active ? .white : AuralysTheme.textSecondary)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 9)
                                        .background {
                                            if active {
                                                Capsule().fill(AuralysTheme.cardSurfaceElevated)
                                            }
                                        }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(3)
                        .background(AuralysTheme.cardSurface, in: Capsule())
                    }

                    // Active Room Controls + Shareable Link
                    if listenManager.isActive {
                        if let webURLStr = listenManager.shareableWebURLString,
                           let webURL = URL(string: webURLStr) {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("UNDANG TEMAN (ANDROID • IOS • WINDOWS)")
                                    .font(.caption2.weight(.bold))
                                    .tracking(0.8)
                                    .foregroundStyle(AuralysTheme.textSecondary)

                                Text(webURLStr)
                                    .font(.caption.monospaced())
                                    .foregroundStyle(AuralysTheme.accentCyan)
                                    .lineLimit(1)
                                    .truncationMode(.middle)

                                HStack(spacing: 10) {
                                    Button {
                                        UIPasteboard.general.string = webURLStr
                                        copiedNotice = true
                                        Haptics.light()
                                    } label: {
                                        Label(
                                            copiedNotice ? "Link Disalin!" : "Salin Link",
                                            systemImage: copiedNotice ? "checkmark.circle.fill" : "doc.on.doc"
                                        )
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(copiedNotice ? AuralysTheme.accentMint : .white)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 11)
                                        .background(AuralysTheme.cardSurfaceElevated, in: Capsule())
                                    }
                                    .buttonStyle(.plain)

                                    ShareLink(
                                        item: webURL,
                                        subject: Text("Dengar Bersama di Aurora Music"),
                                        message: Text("Gabung ruang Dengar Bersama Aurora (\(listenManager.roomCode)): \(webURLStr)")
                                    ) {
                                        Label("Bagikan", systemImage: "square.and.arrow.up")
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(.black)
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 11)
                                            .background(Color.white, in: Capsule())
                                    }
                                }
                            }
                            .padding(14)
                            .background(AuralysTheme.cardSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }

                        HStack(spacing: 10) {
                            if listenManager.role == .host {
                                Button {
                                    Haptics.medium()
                                    listenManager.broadcastCurrentState()
                                } label: {
                                    Label("Sinkron Sekarang", systemImage: "arrow.triangle.2.circlepath")
                                        .font(.subheadline.weight(.bold))
                                        .foregroundStyle(.black)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 13)
                                        .background(Color.white, in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }

                            Button(role: .destructive) {
                                Haptics.light()
                                listenManager.stopRoom()
                            } label: {
                                Text("Keluar Ruang")
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(.white)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 13)
                                    .background(AuralysTheme.accentRose, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    } else if selectedMode == .internet {
                        internetControlsSection
                    } else {
                        lanWebSocketControlsSection
                    }
                }
                .padding(16)
            }
            .background(AuralysTheme.obsidianBase.ignoresSafeArea())
            .navigationTitle("Dengar Bersama")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Selesai") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    @ViewBuilder
    private var internetControlsSection: some View {
        Button {
            Haptics.medium()
            copiedNotice = false
            listenManager.startHosting(displayName: authManager.displayName)
        } label: {
            Label("Buat Ruang (Internet 4G/5G/Wi-Fi)", systemImage: "antenna.radiowaves.left.and.right")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(.black)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(Color.white, in: Capsule())
        }
        .buttonStyle(.plain)

        VStack(alignment: .leading, spacing: 10) {
            Text("GABUNG RUANG / TEMPEL LINK UNDANGAN")
                .font(.caption2.weight(.bold))
                .tracking(0.8)
                .foregroundStyle(AuralysTheme.textSecondary)

            HStack(spacing: 8) {
                TextField("AUR-1234 atau link aurora.naan.my.id/listen/...", text: $joinInput)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .foregroundStyle(.white)
                    .tint(AuralysTheme.accentCyan)

                Button {
                    Haptics.medium()
                    let trimmed = joinInput.trimmingCharacters(in: .whitespacesAndNewlines)
                    if listenManager.joinFromSyncLink(trimmed, displayName: authManager.displayName) {
                        if trimmed.lowercased().hasPrefix("aurora-sync://join") {
                            dismiss()
                        }
                    } else {
                        listenManager.joinRoom(code: trimmed, displayName: authManager.displayName)
                    }
                } label: {
                    Text("Gabung")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(AuralysTheme.accentCyan, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(joinInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(AuralysTheme.cardSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }

        if player.currentTrack != nil {
            Button {
                if let link = listenManager.shareableInviteCode() {
                    UIPasteboard.general.string = link
                    copiedNotice = true
                    Haptics.light()
                }
            } label: {
                Label(
                    copiedNotice ? "Link Lagu & Detik Disalin!" : "Salin Snapshot Lagu & Detik Saat Ini",
                    systemImage: copiedNotice ? "checkmark.circle.fill" : "link"
                )
                .font(.caption.weight(.semibold))
                .foregroundStyle(copiedNotice ? AuralysTheme.accentMint : AuralysTheme.textSecondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 11)
                .background(AuralysTheme.cardSurface, in: Capsule())
                .overlay(Capsule().strokeBorder(AuralysTheme.hairlineBorder, lineWidth: 0.8))
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private var lanWebSocketControlsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("GABUNG HOST LAN WEBSOCKET (PORT 41729)")
                .font(.caption2.weight(.bold))
                .tracking(0.8)
                .foregroundStyle(AuralysTheme.textSecondary)

            Text("Sambungkan langsung ke host Aurora di Windows atau Android dalam satu jaringan Wi-Fi tanpa internet relay.")
                .font(.caption)
                .foregroundStyle(AuralysTheme.textSecondary)

            TextField("IP Host LAN (contoh: 192.168.1.5)", text: $lanHostInput)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
                .foregroundStyle(.white)
                .tint(AuralysTheme.accentCyan)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(AuralysTheme.cardSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

            TextField("Kode Ruang Opsional (contoh: AUR-1234)", text: $lanRoomInput)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .foregroundStyle(.white)
                .tint(AuralysTheme.accentCyan)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(AuralysTheme.cardSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

            Button {
                Haptics.medium()
                listenManager.joinLANWebSocket(hostInput: lanHostInput, roomCode: lanRoomInput)
            } label: {
                Label("Hubungkan ke Host LAN", systemImage: "wifi")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(AuralysTheme.accentCyan, in: Capsule())
            }
            .buttonStyle(.plain)
            .disabled(lanHostInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }
}
