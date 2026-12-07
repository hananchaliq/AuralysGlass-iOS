import SwiftUI

@main
struct AuroraApp: App {
    @State private var authManager = YTMusicAuthManager()
    @State private var downloadManager = OfflineDownloadManager()
    @State private var statsManager = ListeningStatsManager()
    @State private var playerEngine = AudioPlayerEngine()

    var body: some Scene {
        WindowGroup {
            RootTabContainerView()
                .environment(authManager)
                .environment(downloadManager)
                .environment(statsManager)
                .environment(playerEngine)
                .onAppear {
                    playerEngine.attach(
                        authManager: authManager,
                        downloadManager: downloadManager,
                        statsManager: statsManager
                    )
                    statsManager.loadDemoPreviewStatsIfRequested()
                    playerEngine.loadDemoPreviewStateIfRequested()
                    if authManager.isSignedIn {
                        Task {
                            await authManager.refreshProfile()
                        }
                    }
                }
        }
    }
}
