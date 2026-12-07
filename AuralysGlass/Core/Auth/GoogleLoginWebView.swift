import SwiftUI
import WebKit

struct GoogleLoginSheetView: View {
    @Environment(YTMusicAuthManager.self) private var authManager
    @Environment(\.dismiss) private var dismiss

    @State private var currentURLString = "https://accounts.google.com"
    @State private var isLoading = true
    @State private var capturedSuccess = false

    var body: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                GoogleAuthWebViewRepresentable(
                    currentURLString: $currentURLString,
                    isLoading: $isLoading,
                    onCookiesCaptured: { cookies in
                        guard !capturedSuccess else { return }
                        capturedSuccess = true
                        Task {
                            await authManager.completeLogin(cookies: cookies)
                            dismiss()
                        }
                    }
                )
                .ignoresSafeArea(edges: .bottom)

                if isLoading {
                    ProgressView()
                        .progressViewStyle(.linear)
                        .tint(AuralysTheme.accentCyan)
                }
            }
            .navigationTitle("Sign in to YouTube Music")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sync Now") {
                        extractCurrentCookiesManually()
                    }
                    .fontWeight(.semibold)
                }
            }
            .safeAreaInset(edge: .bottom) {
                HStack(spacing: 10) {
                    Image(systemName: "lock.shield.fill")
                        .foregroundStyle(AuralysTheme.accentCyan)
                    Text("Login langsung ke Google resmi. Sesi hanya disimpan aman di Keychain iPhone kamu.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.ultraThinMaterial)
            }
        }
    }

    private func extractCurrentCookiesManually() {
        WKWebsiteDataStore.default().httpCookieStore.getAllCookies { cookies in
            let dict = Self.filterYouTubeCookies(cookies)
            guard dict["SAPISID"] != nil || dict["__Secure-3PAPISID"] != nil else { return }
            Task { @MainActor in
                await authManager.completeLogin(cookies: dict)
                dismiss()
            }
        }
    }

    static func filterYouTubeCookies(_ cookies: [HTTPCookie]) -> [String: String] {
        var result: [String: String] = [:]
        for cookie in cookies {
            let domain = cookie.domain.lowercased()
            if domain.contains("youtube.com") || domain.contains("google.com") {
                result[cookie.name] = cookie.value
            }
        }
        return result
    }
}

private struct GoogleAuthWebViewRepresentable: UIViewRepresentable {
    @Binding var currentURLString: String
    @Binding var isLoading: Bool
    let onCookiesCaptured: ([String: String]) -> Void

    private static var loginURL: URL? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "accounts.google.com"
        components.path = "/ServiceLogin"
        components.queryItems = [
            URLQueryItem(name: "ltmpl", value: "music"),
            URLQueryItem(name: "service", value: "youtube"),
            URLQueryItem(name: "passive", value: "true"),
            URLQueryItem(name: "continue", value: "https://music.youtube.com/")
        ]
        return components.url
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.defaultWebpagePreferences.allowsContentJavaScript = true

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        // Standard Safari iOS user agent so Google sign-in permits OAuth flow cleanly
        webView.customUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_3 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.3 Mobile/15E148 Safari/604.1"
        webView.allowsBackForwardNavigationGestures = true
        if let url = Self.loginURL {
            webView.load(URLRequest(url: url))
        }
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        let parent: GoogleAuthWebViewRepresentable

        init(parent: GoogleAuthWebViewRepresentable) {
            self.parent = parent
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            parent.isLoading = true
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            parent.isLoading = false
            let urlStr = webView.url?.absoluteString ?? ""
            parent.currentURLString = urlStr

            guard urlStr.contains("music.youtube.com") else { return }
            webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { [weak self] cookies in
                let filtered = GoogleLoginSheetView.filterYouTubeCookies(cookies)
                let hasAuth = (filtered["SAPISID"] != nil || filtered["__Secure-3PAPISID"] != nil)
                    && (filtered["SID"] != nil || filtered["__Secure-3PSID"] != nil)
                if hasAuth {
                    Task { @MainActor in
                        self?.parent.onCookiesCaptured(filtered)
                    }
                }
            }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            parent.isLoading = false
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            parent.isLoading = false
        }
    }
}
