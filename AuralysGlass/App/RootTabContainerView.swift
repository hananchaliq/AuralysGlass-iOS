import SwiftUI

struct RootTabContainerView: View {
    @Environment(AudioPlayerEngine.self) private var player
    @Environment(YTMusicAuthManager.self) private var authManager
    @Environment(LiquidGlassConfig.self) private var glassConfig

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
    @State private var dockPhysics = LiquidLoupePhysics()

    private var navRectFloat4: (Float, Float, Float, Float) {
        let r = dockPhysics.navBarFrame
        return (Float(r.midX), Float(r.midY), Float(r.width * 0.5), Float(r.height * 0.5))
    }

    private var miniRectFloat4: (Float, Float, Float, Float) {
        let r = dockPhysics.miniPlayerFrame
        guard player.currentTrack != nil, r.width > 10, r.height > 10 else {
            return (0, 0, 0, 0)
        }
        return (Float(r.midX), Float(r.midY), Float(r.width * 0.5), Float(r.height * 0.5))
    }

    var body: some View {
        @Bindable var bindablePlayer = player
        @Bindable var bindableAuth = authManager

        let nav = navRectFloat4
        let mini = miniRectFloat4

        GeometryReader { outerGeo in
            let safeBottom = outerGeo.safeAreaInsets.bottom

            ZStack(alignment: .bottom) {
                // Content + Layer 1 GPU Frosted Glass Backdrop (exact blur 7px, tint 38%, saturation 220%, 152deg 1px rim)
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
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(AuralysTheme.obsidianBase)
                .layerEffect(
                    ShaderLibrary.auroraGlassDockBackdrop(
                        .float4(nav.0, nav.1, nav.2, nav.3),
                        .float4(mini.0, mini.1, mini.2, mini.3),
                        .float(Float(glassConfig.barBlur)),
                        .float(Float(glassConfig.tintOpacity / 100.0)),
                        .float(Float(glassConfig.saturation / 100.0)),
                        .float(glassConfig.overLight ? 1.0 : 0.0)
                    ),
                    maxSampleOffset: CGSize(width: 44, height: 44),
                    isEnabled: dockPhysics.hasValidGeometry
                )

                // Layer 2: Crisp 4-Tab Track, Borderless Resting Pill & Mini-Player Controls
                FloatingLiquidGlassBottomDock(
                    selectedTab: $selectedTab,
                    physics: dockPhysics,
                    onExpandPlayer: {
                        player.isPlayerExpanded = true
                    }
                )
                .padding(.bottom, max(12, safeBottom - 10))
                .onChange(of: selectedTab) { _, newTab in
                    if let idx = AppTab.allCases.firstIndex(of: newTab) {
                        dockPhysics.syncExternalTabSelection(idx)
                    }
                    if !navigationPath.isEmpty {
                        navigationPath = NavigationPath()
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .ignoresSafeArea(edges: .bottom)
            .coordinateSpace(.named("AuroraRootSpace"))
            // Layer 3: Crystal-Clear Overflowing 114x80 Snell's Law Liquid Glass Loupe ON TOP of everything!
            // Refracts icons, labels, navbar rim, AND live album covers behind it with RGB Chromatic Aberration!
            .layerEffect(
                ShaderLibrary.auroraLiquidLoupe(
                    .float2(Float(dockPhysics.loupeCenterInRoot.x), Float(dockPhysics.loupeCenterInRoot.y)),
                    .float2(Float(dockPhysics.loupeScale.width), Float(dockPhysics.loupeScale.height)),
                    .float(Float(glassConfig.bezelWidth)),
                    .float(Float(glassConfig.refraction)),
                    .float(Float(glassConfig.chromatic)),
                    .float(Float(dockPhysics.clampedMorph)),
                    .float(glassConfig.overLight ? 1.0 : 0.0)
                ),
                maxSampleOffset: CGSize(width: 80, height: 80),
                isEnabled: dockPhysics.clampedMorph > 0.003 && dockPhysics.hasValidGeometry
            )
        }
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .background(AuralysTheme.obsidianBase.ignoresSafeArea())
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
