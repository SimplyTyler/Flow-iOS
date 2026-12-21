import Foundation
import SafariServices
import SwiftUI
import WebKit

struct YouTubeSearch: View {
    let query: String
    let music: Bool
    let onSelect: (String, Bool) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var showSafari = false
    @State private var failed = false
    @State private var loading = true

    private var searchURL: URL {
        var url = URLComponents()
        url.scheme = "https"
        url.host = music ? "music.youtube.com" : "m.youtube.com"
        url.path = music ? "/search" : "/results"
        url.queryItems = [URLQueryItem(name: music ? "q" : "search_query", value: query)]
        // A literal plus in a title must survive form-style query decoding.
        url.percentEncodedQuery = url.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return url.url!
    }

    var body: some View {
        NavigationStack {
            Group {
                if failed {
                    VStack(spacing: 16) {
                        Text("Search couldn’t load").font(.headline)
                        Text("Try again or copy a video link from Safari and paste it into Flow.")
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Button("Open in Safari") { showSafari = true }
                            .buttonStyle(.borderedProminent)
                        Button("Try Again") {
                            loading = true
                            failed = false
                        }
                    }
                    .padding()
                } else {
                    SearchResults(url: searchURL, onSelect: onSelect, loading: $loading, failed: $failed)
                        .id(searchURL)
                }
            }
            .navigationTitle(music ? "YouTube Music" : "YouTube")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .navigationBarLeading) {
                    Button { showSafari = true } label: {
                        Label("Open in Safari", systemImage: "safari")
                    }
                    if loading && !failed { ProgressView() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .fullScreenCover(isPresented: $showSafari) {
                SearchSafari(url: searchURL).ignoresSafeArea()
            }
        }
    }
}

private struct SearchSafari: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController { SFSafariViewController(url: url) }
    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}

private struct SearchResults: UIViewRepresentable {
    let url: URL
    let onSelect: (String, Bool) -> Void
    @Binding var loading: Bool
    @Binding var failed: Bool

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.mediaTypesRequiringUserActionForPlayback = .all
        config.allowsInlineMediaPlayback = true
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.allowsBackForwardNavigationGestures = true
        webView.navigationDelegate = context.coordinator
        // YouTube also changes the top-level URL via the History API without navigating.
        let coordinator = context.coordinator
        coordinator.observation = webView.observe(\.url, options: .new) { [weak coordinator] view, change in
            guard let url = change.newValue ?? nil else { return }
            DispatchQueue.main.async { [weak coordinator, weak view] in
                if let view { _ = coordinator?.selectVideo(url, in: view) }
            }
        }
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.results = self
    }

    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        coordinator.stop(webView)
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        var results: SearchResults
        var observation: NSKeyValueObservation?

        init(_ results: SearchResults) { self.results = results }

        func stop(_ webView: WKWebView) {
            observation?.invalidate()
            observation = nil
            webView.navigationDelegate = nil
            webView.stopLoading()
            webView.pauseAllMediaPlayback(completionHandler: nil)
        }

        func selectVideo(_ url: URL, in webView: WKWebView) -> Bool {
            guard observation != nil, let id = YouTube.videoID(url.absoluteString) else { return false }
            stop(webView)
            results.onSelect(id, YouTube.shortID(url.absoluteString) == id)
            return true
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            guard observation != nil, let url = action.request.url else { return .cancel }
            if action.targetFrame?.isMainFrame == false { return .allow }
            if selectVideo(url, in: webView) { return .cancel }
            let hosts = ["m.youtube.com", "music.youtube.com", "youtube.com", "www.youtube.com",
                         "consent.youtube.com", "consent.google.com"]
            guard url.scheme == "https", let host = url.host?.lowercased(), hosts.contains(host),
                  url.path != "/signin", action.targetFrame != nil else {
                results.failed = true
                return .cancel
            }
            return .allow
        }

        func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse) async -> WKNavigationResponsePolicy {
            if response.isForMainFrame, let http = response.response as? HTTPURLResponse, http.statusCode >= 400 {
                results.failed = true
                return .cancel
            }
            return .allow
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { results.loading = false }
        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { results.failed = true }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            if (error as? URLError)?.code != .cancelled { results.failed = true }
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            if (error as? URLError)?.code != .cancelled { results.failed = true }
        }
    }
}
