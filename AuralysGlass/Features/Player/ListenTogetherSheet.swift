import SwiftUI
import UIKit

/// Auvalys-style *Dengar Bersama (Listen Together)* Room Control Sheet
struct ListenTogetherSheet: View {
    @Environment(ListenTogetherManager.self) private var listenManager
    @Environment(AudioPlayerEngine.self) private var player
    @Environment(YTMusicAuthManager.self) private var authManager
    @Environment(\.dismiss) private var dismiss

    @State private var joinInput = ""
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
                                Text(listenManager.isActive ? "Ruang \(listenManager.roomCode)" : "Dengar Bersama (Gratis)")
                                    .font(.headline.weight(.bold))
                                    .foregroundStyle(.white)
                                Text(listenManager.statusText)
                                    .font(.caption)
                                    .foregroundStyle(AuralysTheme.textSecondary)
                            }
                        }

                        if !listenManager.connectedPeerNames.isEmpty {
                            HStack(spacing: 6) {
                                Image(systemName: "person.2.fill")
                                    .font(.caption2)
                                Text("Anggota: \(listenManager.connectedPeerNames.joined(separator: ", "))")
                                    .font(.caption.weight(.semibold))
                            }
                            .foregroundStyle(AuralysTheme.accentMint)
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

                    // Host / Leave Controls
                    if listenManager.isActive {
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
                    } else {
                        Button {
                            Haptics.medium()
                            listenManager.startHosting(displayName: authManager.displayName)
                        } label: {
                            Label("Buat Ruang Dengar Bersama", systemImage: "antenna.radiowaves.left.and.right")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(.black)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .background(Color.white, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }

                    // Copy Shareable Sync Invite Link
                    if player.currentTrack != nil {
                        Button {
                            if let link = listenManager.shareableInviteCode() {
                                UIPasteboard.general.string = link
                                copiedNotice = true
                                Haptics.light()
                            }
                        } label: {
                            Label(
                                copiedNotice ? "Link Sinkronisasi Disalin!" : "Salin Link Sinkron Lagu & Detik Saat Ini",
                                systemImage: copiedNotice ? "checkmark.circle.fill" : "link"
                            )
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(copiedNotice ? AuralysTheme.accentMint : .white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                            .background(AuralysTheme.cardSurface, in: Capsule())
                            .overlay(Capsule().strokeBorder(AuralysTheme.hairlineBorder, lineWidth: 0.8))
                        }
                        .buttonStyle(.plain)
                    }

                    // Join by Room Code OR Sync Link
                    VStack(alignment: .leading, spacing: 10) {
                        Text("GABUNG RUANG / TEMPEL LINK SINKRON")
                            .font(.caption2.weight(.bold))
                            .tracking(0.8)
                            .foregroundStyle(AuralysTheme.textSecondary)

                        HStack(spacing: 8) {
                            TextField("Kode AUR-1234 atau aurora-sync://...", text: $joinInput)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .foregroundStyle(.white)
                                .tint(AuralysTheme.accentCyan)

                            Button {
                                Haptics.medium()
                                let trimmed = joinInput.trimmingCharacters(in: .whitespacesAndNewlines)
                                if trimmed.lowercased().hasPrefix("aurora-sync://") {
                                    if listenManager.joinFromSyncLink(trimmed) {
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
}
