import SwiftUI

struct RootTabContainerView: View {
    @Environment(AudioPlayerEngine.self) private var player
    @Environment(YTMusicAuthManager.self) private var authManager
    @Environment(LiquidGlassConfig.self) private var glassConfig

    @State private var selectedTab: AppTab
    @State private var navigationPath = NavigationPath()
    @State private var pendingMoodQuery = ""
    @State private var dockPhysics: LiquidLoupePhysics

    init() {
        let args = ProcessInfo.processInfo.arguments
        let initialTab: AppTab
        if let idx = args.firstIndex(of: "--preview-tab"), idx + 1 < args.count,
           let tab = AppTab(rawValue: args[idx + 1]) {
            initialTab = tab
        } else {
            initialTab = .beranda
        }
        let initialIdx = AppTab.allCases.firstIndex(of: initialTab) ?? 0
        _selectedTab = State(initialValue: initialTab)
        _dockPhysics = State(initialValue: LiquidLoupePhysics(initialTabIndex: initialIdx))
    }

    var body: some View {
        @Bindable var bindablePlayer = player
        @Bindable var bindableAuth = authManager

        ZStack(alignment: .bottom) {
            AuralysTheme.obsidianBase.ignoresSafeArea()

            // Native iOS NavigationStack — completely OUTSIDE any .layerEffect (zero platform-view artifacts!)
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
                            SettingsView(onOpenLiquidGlassSettings: {
                                navigationPath.append(AppRoute.liquidGlassSettings)
                            })
                        case .liquidGlassSettings:
                            LiquidGlassSettingsView()
                        }
                    }
            }
            .tint(AuralysTheme.accentCyan)

            // 3-Layer Optical Liquid Glass Bottom Dock (Hardware Blur + Pure-SwiftUI Metal Snell's Law Loupe)
            FloatingLiquidGlassBottomDock(
                selectedTab: $selectedTab,
                physics: dockPhysics,
                onExpandPlayer: {
                    player.isPlayerExpanded = true
                }
            )
            .onChange(of: selectedTab) { _, newTab in
                if let idx = AppTab.allCases.firstIndex(of: newTab) {
                    dockPhysics.syncExternalTabSelection(idx)
                }
                if !navigationPath.isEmpty {
                    navigationPath = NavigationPath()
                }
            }
        }
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .onAppear {
            let initialIdx = AppTab.allCases.firstIndex(of: selectedTab) ?? 0
            dockPhysics.bind(config: glassConfig, initialTabIndex: initialIdx)
            if ProcessInfo.processInfo.arguments.contains("--preview-liquid-settings") {
                navigationPath.append(AppRoute.liquidGlassSettings)
            }
        }
        .onChange(of: glassConfig.alwaysShowLens) { _, _ in
            dockPhysics.refreshConfigChange()
        }
        .onChange(of: glassConfig.loupePop) { _, _ in
            dockPhysics.refreshConfigChange()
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
                },
                onOpenLiquidGlassSettings: {
                    navigationPath.append(AppRoute.liquidGlassSettings)
                }
            )
        }
    }
}
