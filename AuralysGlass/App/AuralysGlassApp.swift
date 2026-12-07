import SwiftUI

@main
struct AuroraApp: App {
    @State private var authManager = YTMusicAuthManager()
    @State private var downloadManager = OfflineDownloadManager()
    @State private var statsManager = ListeningStatsManager()
    @State private var playerEngine = AudioPlayerEngine()
    @State private var glassConfig = LiquidGlassConfig()
    @State private var listenTogether = ListenTogetherManager()

    var body: some Scene {
        WindowGroup {
            RootTabContainerView()
                .environment(authManager)
                .environment(downloadManager)
                .environment(statsManager)
                .environment(playerEngine)
                .environment(glassConfig)
                .environment(listenTogether)
                .onOpenURL { url in
                    _ = listenTogether.joinFromSyncLink(url.absoluteString)
                }
                .onAppear {
                    playerEngine.attach(
                        authManager: authManager,
                        downloadManager: downloadManager,
                        statsManager: statsManager
                    )
                    listenTogether.attach(player: playerEngine)
                    statsManager.loadDemoPreviewStatsIfRequested()
                    playerEngine.loadDemoPreviewStateIfRequested()

                    // Pre-warm watch-config visitorData so first song tap plays instantly
                    Task {
                        _ = await VisitorDataStore.shared.ensureVisitorData()
                    }
                    if authManager.isSignedIn {
                        Task {
                            await authManager.refreshProfile()
                            await playerEngine.syncYTMusicAccountData()
                        }
                    }
                }
                .onChange(of: authManager.session?.updatedAt) { _, newValue in
                    if newValue != nil && authManager.isSignedIn {
                        Task {
                            await playerEngine.syncYTMusicAccountData()
                        }
                    } else if newValue == nil {
                        playerEngine.clearSyncedAccountData()
                    }
                }
        }
    }
}
