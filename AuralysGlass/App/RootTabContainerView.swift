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
        return .home
    }()
    @State private var navigationPath = NavigationPath()
    @State private var pendingMoodQuery = ""

    var body: some View {
        @Bindable var bindablePlayer = player
        @Bindable var bindableAuth = authManager

        ZStack(alignment: .bottom) {
            AmbientMeshBackground(
                artworkURL: player.currentTrack?.highResArtworkURL,
                intensity: 0.65
            )

            NavigationStack(path: $navigationPath) {
                tabContent
                    .toolbar(.hidden, for: .navigationBar)
                    .navigationDestination(for: AppRoute.self) { route in
                        switch route {
                        case .collection(let item):
                            PlaylistDetailView(collection: item)
                        case .settings:
                            SettingsView()
                        }
                    }
            }
            .tint(AuralysTheme.accentCyan)

            // Signature iOS 27 Liquid Glass Floating Bottom Navbar & Mini-Player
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
        case .home:
            HomeView(
                onSelectCollection: { item in
                    navigationPath.append(AppRoute.collection(item))
                },
                onOpenSettings: {
                    navigationPath.append(AppRoute.settings)
                }
            )
        case .explore:
            ExploreView(
                onSelectCollection: { item in
                    navigationPath.append(AppRoute.collection(item))
                },
                onQuickSearchMood: { mood in
                    pendingMoodQuery = mood
                    withAnimation(AuralysTheme.glassSpring) {
                        selectedTab = .search
                    }
                }
            )
        case .library:
            LibraryView(
                onSelectCollection: { item in
                    navigationPath.append(AppRoute.collection(item))
                },
                onOpenSettings: {
                    navigationPath.append(AppRoute.settings)
                }
            )
        case .search:
            SearchView(
                initialQuery: $pendingMoodQuery,
                onSelectCollection: { item in
                    navigationPath.append(AppRoute.collection(item))
                }
            )
        }
    }
}
