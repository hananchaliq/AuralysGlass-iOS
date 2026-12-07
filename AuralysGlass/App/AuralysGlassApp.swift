import SwiftUI

@main
struct AuralysGlassApp: App {
    @State private var authManager = YTMusicAuthManager()
    @State private var downloadManager = OfflineDownloadManager()
    @State private var playerEngine = AudioPlayerEngine()

    var body: some Scene {
        WindowGroup {
            RootTabContainerView()
                .environment(authManager)
                .environment(downloadManager)
                .environment(playerEngine)
                .onAppear {
                    playerEngine.attach(
                        authManager: authManager,
                        downloadManager: downloadManager
                    )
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
