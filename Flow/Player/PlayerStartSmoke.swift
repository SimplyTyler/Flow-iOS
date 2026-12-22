// SPDX-License-Identifier: GPL-3.0-only
#if DEBUG && targetEnvironment(simulator)
import Foundation
import UIKit
import WebKit

/// Drive the production coordinator through an actual iPhone WKWebView. This
/// local document counts requests without contacting a streaming service.
@MainActor
enum PlayerStartSmoke {
    private struct Failure: LocalizedError {
        let reason: String
        var errorDescription: String? { reason }
    }

    static func run() async throws {
        let end = Date().addingTimeInterval(25)
        while Date() < end {
            if let window = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
                .first(where: { $0.activationState == .foregroundActive })?.windows.first(where: { $0.isKeyWindow }) {
                try await check(window, suspend: false)
                try await check(window, suspend: true)
                return
            }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        throw Failure(reason: "No foreground test window")
    }

    private static func check(_ window: UIWindow, suspend: Bool) async throws {
        let player = YouTubePlayer(videoID: "FlowTest001", suspended: false, start: 0, music: false,
                                   segments: [], controls: SponsorControls(), onProgress: { _, _ in },
                                   onEnded: {}, onError: { _ in })
        let coordinator = PlayerWebView.Coordinator(player: player)
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.userContentController.add(coordinator, name: "playerEvent")
        let web = WKWebView(frame: CGRect(x: -160, y: 100, width: 240, height: 200), configuration: config)
        window.addSubview(web)
        defer {
            PlayerWebView.dismantleUIView(web, coordinator: coordinator)
            web.removeFromSuperview()
        }
        coordinator.setActive(true, in: web)
        web.loadHTMLString("""
        <!doctype html><body>Player lifecycle test</body>
        <script>
        var probes = 0, starts = 0;
        function playSelection() {
            if (++probes === 1) return 'hidden';
            starts++;
            return 'sent';
        }
        function initial() {
            window.webkit.messageHandlers.playerEvent.postMessage({type:'ready', initial:true});
        }
        initial();
        </script>
        """, baseURL: nil)
        let limit = Date().addingTimeInterval(25)
        while !coordinator.ready && Date() < limit { try await Task.sleep(nanoseconds: 50_000_000) }
        guard coordinator.ready else { throw Failure(reason: "Local player never became ready") }
        try await Task.sleep(nanoseconds: 140_000_000)
        let early = try await web.evaluateJavaScript("probes") as? Int
        guard early == 0 else { throw Failure(reason: "Selection issued before visible") }
        if suspend { coordinator.setActive(false, in: web) }
        web.frame.origin.x = 12
        if suspend { coordinator.setActive(true, in: web) }
        if !suspend {
            let until = Date().addingTimeInterval(5)
            while Date() < until {
                if (try await web.evaluateJavaScript("starts") as? Int) == 1 { break }
                try await Task.sleep(nanoseconds: 80_000_000)
            }
        }
        _ = try await web.evaluateJavaScript("initial(); true")
        try await Task.sleep(nanoseconds: 240_000_000)
        let counts = try await web.evaluateJavaScript("[probes, starts]") as? [Int]
        guard counts == (suspend ? [0, 0] : [2, 1]) else {
            throw Failure(reason: "Unexpected checks/starts \(String(describing: counts)), suspended \(suspend)")
        }
    }
}
#endif
