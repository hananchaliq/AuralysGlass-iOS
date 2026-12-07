import SwiftUI

struct RootTabContainerView: View {
    @Environment(AudioPlayerEngine.self) private var player
    @Environment(YTMusicAuthManager.self) private var authManager

    @State private var selectedTab: AppTab = {
        let args = ProcessInfo.processInfo.arguments
        if let idx = args.firstIndex(of: "--preview-tab"), idx + 1 < args.count,
           let tab = AppTab(rawValue: args[idx + 1]) {
            return tab
        }
        return .beranda
    }()
    @State private var navigationPath = NavigationPath()
    @State private var pendingMoodQuery = ""

    var body: some View {
        @Bindable var bindablePlayer = player
        @Bindable var bindableAuth = authManager

        ZStack(alignment: .bottom) {
            AuralysTheme.obsidianBase.ignoresSafeArea()

            NavigationStack(path: $navigationPath) {
                tabContent
                    .toolbar(.hidden, for: .navigationBar)
                    .navigationDestination(for: AppRoute.self) { route in
                        switch route {
                        case .collection(let item):
                            PlaylistDetailView(collection: item)
                        case .localPlaylist(let playlist):
                            LocalPlaylistDetailView(playlist: playlist)
                        case .history:
                            ListeningHistoryView()
                        case .stats:
                            StatsRecapView()
                        case .audioFX:
                            AudioFXControlView()
                        case .settings:
                            SettingsView()
                        }
                    }
            }
            .tint(AuralysTheme.accentCyan)

            // Pixel-matched Interactive Drag-Scrubbing Liquid Glass Bottom Dock + Marquee Mini-Player
            FloatingLiquidGlassBottomDock(
                selectedTab: $selectedTab,
                onExpandPlayer: {
                    player.isPlayerExpanded = true
                }
            )
            .onChange(of: selectedTab) { _, _ in
                if !navigationPath.isEmpty {
                    navigationPath = NavigationPath()
                }
            }
        }
        .fullScreenCover(isPresented: $bindablePlayer.isPlayerExpanded) {
            FullPlayerView()
        }
        .sheet(isPresented: $bindableAuth.showLoginSheet) {
            GoogleLoginSheetView()
        }
        .preferredColorScheme(.dark)
    }

    @ViewBuilder
    private var tabContent: some View {
        switch selectedTab {
        case .beranda:
            HomeView(
                onSelectCollection: { item in
                    navigationPath.append(AppRoute.collection(item))
                },
                onQuickSearchMood: { mood in
                    pendingMoodQuery = mood
                    withAnimation(AuralysTheme.navLensSpring) {
                        selectedTab = .cari
                    }
                },
                onOpenStats: {
                    navigationPath.append(AppRoute.stats)
                }
            )
        case .cari:
            SearchView(
                initialQuery: $pendingMoodQuery,
                onSelectCollection: { item in
                    navigationPath.append(AppRoute.collection(item))
                }
            )
        case .pustaka:
            LibraryView(
                onSelectCollection: { item in
                    navigationPath.append(AppRoute.collection(item))
                },
                onSelectLocalPlaylist: { playlist in
                    navigationPath.append(AppRoute.localPlaylist(playlist))
                }
            )
        case .kamu:
            ProfileHubView(
                onOpenHistory: {
                    navigationPath.append(AppRoute.history)
                },
                onOpenStats: {
                    navigationPath.append(AppRoute.stats)
                },
                onOpenAudioFX: {
                    navigationPath.append(AppRoute.audioFX)
                },
                onOpenSettings: {
                    navigationPath.append(AppRoute.settings)
                }
            )
        }
    }
}
