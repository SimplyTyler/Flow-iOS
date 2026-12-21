import SwiftUI
import UIKit
import WebKit

struct YouTubePlayer: View {
    let videoID: String
    let suspended: Bool
    let start: Double
    let music: Bool
    let segments: [Community.Segment]
    let controls: SponsorControls
    let onProgress: (Double, Double) -> Void
    let onEnded: () -> Void
    let onError: (String?) -> Void

    var body: some View {
        // Recreate the document only when switching videos. Saving progress can change start.
        PlayerWebView(player: self)
            .id(videoID)
            .frame(minWidth: 200, minHeight: 200)
    }
}

private struct PlayerWebView: UIViewRepresentable {
    @Environment(\.scenePhase) private var phase
    let player: YouTubePlayer

    func makeCoordinator() -> Coordinator {
        Coordinator(player: player)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.allowsInlineMediaPlayback = true
        // Opening this screen is an explicit selection in native UI. The
        // gesture itself isn't delivered to the newly created web view.
        config.mediaTypesRequiringUserActionForPlayback = []
        config.preferences.isElementFullscreenEnabled = true
        config.userContentController.add(context.coordinator, name: "playerEvent")

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.isOpaque = false
        webView.backgroundColor = .black
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never

        // A local HTML document needs the installed app's HTTPS identity for the Referer.
        guard let bundleID = Bundle.main.bundleIdentifier?.lowercased(),
              let baseURL = URL(string: "https://\(bundleID)"), baseURL.host == bundleID,
              player.videoID.utf8.count == 11,
              player.videoID.range(of: "^[A-Za-z0-9_-]{11}$", options: .regularExpression) != nil
        else {
            DispatchQueue.main.async { [weak coordinator = context.coordinator] in
                coordinator?.player?.onError("This video link couldn’t be loaded.")
            }
            return webView
        }
        webView.loadHTMLString(document(origin: baseURL.absoluteString), baseURL: baseURL)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.player = player
        context.coordinator.setActive(phase == .active && !player.suspended, in: webView)
        context.coordinator.updateSegments(in: webView)
    }

    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        coordinator.player = nil
        webView.navigationDelegate = nil
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "playerEvent")
        webView.pauseAllMediaPlayback(completionHandler: nil)
        webView.stopLoading()
        webView.loadHTMLString("", baseURL: nil)
    }

    private func document(origin: String) -> String {
        let start = player.start.isFinite ? Int(min(max(0, player.start), Double(Int32.max))) : 0
        let speed = NativePolicy.playbackRate(music: player.music)
        return """
        <!doctype html>
        <html lang="en">
        <head>
          <meta name="viewport" content="width=device-width, initial-scale=1">
          <meta name="referrer" content="strict-origin-when-cross-origin">
          <style>
            html, body, iframe { display:block; margin:0; border:0; width:100%; height:100%; background:black }
          </style>
        </head>
        <body>
          <iframe id="player" title="YouTube video player"
            src="https://www.youtube-nocookie.com/embed/\(player.videoID)?enablejsapi=1&amp;origin=\(origin)&amp;playsinline=1&amp;controls=1&amp;fs=1&amp;start=\(start)"
            allow="autoplay; encrypted-media; picture-in-picture; fullscreen" allowfullscreen></iframe>
          <script>
            const send = (type, data = {}) =>
              window.webkit.messageHandlers.playerEvent.postMessage({type, ...data});
            let timer;
            let started = false;
            let selection;
            function playSelection() {
              const target = selection;
              selection = null;
              if (!target || document.hidden || started) return;
              target.playVideo();
            }
            let segmentTimer, playing, autoMuted = false, monitor = false;
            function releaseMute() {
              if (autoMuted && playing) playing.unMute();
              autoMuted = false;
            }
            function enableSegments(enabled) {
              clearInterval(segmentTimer);
              monitor = enabled;
              if (!enabled) releaseMute();
              if (!enabled || !playing) return;
              const tick = () => send('position', {seconds: playing.getCurrentTime()});
              tick();
              segmentTimer = setInterval(tick, 250);
            }
            function applyDecision(from, target, mute) {
              if (!monitor || !playing || playing.getPlayerState() !== YT.PlayerState.PLAYING) return;
              if (Math.abs(playing.getCurrentTime() - from) > 0.9) return;
              if (!mute) releaseMute();
              else if (!playing.isMuted()) { playing.mute(); autoMuted = true; }
              if (target > from && target <= playing.getDuration()) playing.seekTo(target, true);
            }
            function skipManually(target) {
              if (monitor && playing) applyDecision(playing.getCurrentTime(), target, false);
            }
            const deadline = setTimeout(() => fail(0), 20000);
            function fail(code) {
              selection = null;
              clearTimeout(deadline);
              clearInterval(timer);
              clearInterval(segmentTimer);
              releaseMute();
              playing = null;
              if (monitor) send('clearOffer');
              send('error', {code});
            }
            function onYouTubeIframeAPIReady() {
              new YT.Player('player', {events: {
                onReady(event) {
                  clearTimeout(deadline);
                  selection = event?.target;
                  const rate = \(speed);
                  if (rate !== 1 && selection?.getAvailablePlaybackRates?.().includes(rate)) {
                    selection.setPlaybackRate(rate);
                  }
                  send('ready', {initial: true});
                },
                onAutoplayBlocked() { send('blocked'); },
                onError(event) { fail(event.data); },
                onStateChange({target, data}) {
                  if (data === YT.PlayerState.PLAYING || data === YT.PlayerState.PAUSED) selection = null;
                  clearInterval(timer);
                  clearInterval(segmentTimer);
                  releaseMute();
                  playing = null;
                  if (monitor) send('clearOffer');
                  // Following a suggestion in the iframe must not overwrite the original video.
                  const current = new URL(target.getVideoUrl(), document.baseURI).searchParams.get('v');
                  if (current && current !== '\(player.videoID)') return;
                  const report = () => send('progress', {
                    seconds: target.getCurrentTime(), duration: target.getDuration()
                  });
                  if (data === YT.PlayerState.PLAYING) {
                    clearTimeout(deadline);
                    playing = target;
                    started = true;
                    send('ready');
                    enableSegments(monitor);
                    report();
                    timer = setInterval(report, 3000);
                  } else if (data === YT.PlayerState.PAUSED && started) {
                    report();
                  } else if (data === YT.PlayerState.ENDED && started) {
                    started = false;
                    send('ended');
                  }
                }
              }});
            }
          </script>
          <script async src="https://www.youtube.com/iframe_api" onerror="fail(0)"></script>
        </body>
        </html>
        """
    }

    @MainActor
    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        var player: YouTubePlayer?
        private var acceptedDocument = false
        private var ready = false
        private var active = false
        private var consumedSelection = false
        private var monitoring = false
        private var previous = 0.0
        private var handled: [String] = []
        private var once: [String] = []
        private let overrides = SponsorOptions.stored
        private var offering = false
        private var muted = false

        init(player: YouTubePlayer) {
            self.player = player
        }

        func setActive(_ active: Bool, in webView: WKWebView) {
            guard self.active != active else { return }
            self.active = active
            if !active {
                consumedSelection = true
                webView.pauseAllMediaPlayback(completionHandler: nil)
            }
        }

        // Only the initial ready event may start playback. Progress updates,
        // manual pauses and foregrounding must never restart it.
        private func playSelection(in webView: WKWebView) {
            guard !consumedSelection else { return }
            consumedSelection = true
            guard active, let window = webView.window,
                  window.windowScene?.activationState == .foregroundActive else { return }
            let frame = webView.convert(webView.bounds, to: window)
            var visible = frame.intersection(window.bounds)
            var ancestor: UIView? = webView
            while let view = ancestor {
                if view.isHidden || view.alpha <= 0.01 { return }
                if view.clipsToBounds {
                    visible = visible.intersection(view.convert(view.bounds, to: window))
                }
                ancestor = view.superview
            }
            guard visible.width * visible.height > frame.width * frame.height / 2 else { return }
            webView.evaluateJavaScript("playSelection()", completionHandler: nil)
        }

        func updateSegments(in webView: WKWebView) {
            let enabled = player?.segments.isEmpty == false
            guard ready, enabled != monitoring else { return }
            monitoring = enabled
            handled.removeAll()
            previous = 0
            muted = false
            webView.evaluateJavaScript("enableSegments(\(enabled))", completionHandler: nil)
        }

        private func check(_ time: Double, in webView: WKWebView) {
            guard monitoring, let player, time.isFinite, time >= 0 else { return }
            let rewound = time + 0.5 < previous
            previous = time
            guard muted || offering || (rewound && !handled.isEmpty) || player.segments.contains(where: {
                $0.segment.count == 2 && $0.segment[0] <= time && time < $0.segment[1]
            }) else { return }
            let position = Community.Position(segments: player.segments, position: time, handled: handled,
                                              once: once, overrides: overrides, rewound: rewound)
            guard let decision = Community.decide(position) else { return }
            handled = decision.handled
            once = decision.once
            offering = decision.manual != nil
            player.controls.update(decision.manual, in: webView)
            guard decision.target != nil || decision.mute != muted else { return }
            muted = decision.mute
            let target = decision.target ?? 0
            webView.evaluateJavaScript("applyDecision(\(time), \(target), \(muted))", completionHandler: nil)
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.frameInfo.isMainFrame, let player,
                  let data = message.body as? [String: Any], let type = data["type"] as? String else { return }
            switch type {
            case "ready":
                ready = true
                muted = false
                if let webView = message.webView {
                    updateSegments(in: webView)
                    if !active { webView.pauseAllMediaPlayback(completionHandler: nil) }
                    else if data["initial"] as? Bool == true { playSelection(in: webView) }
                }
                player.onError(nil)
            case "blocked":
                player.onError("Tap Play in the YouTube player to start this video.")
            case "position":
                if let seconds = data["seconds"] as? Double, let webView = message.webView {
                    check(seconds, in: webView)
                }
            case "clearOffer":
                offering = false
                if let webView = message.webView { player.controls.update(nil, in: webView) }
            case "progress":
                guard let seconds = data["seconds"] as? Double, seconds.isFinite, seconds >= 0,
                      let duration = data["duration"] as? Double, duration.isFinite, duration >= 0 else { return }
                player.onProgress(seconds, duration)
            case "ended":
                player.onEnded()
            case "error":
                switch data["code"] as? Int {
                case 0: player.onError("YouTube couldn’t load. Check your connection and try again.")
                case 2: player.onError("This video link is invalid.")
                case 5: player.onError("YouTube couldn’t load this video in the player. Try again or open it in YouTube.")
                case 100: player.onError("This video is private or unavailable.")
                case 101, 150: player.onError("YouTube restricted this player. Open the watch page to check for a sign-in prompt.")
                case 153: player.onError("YouTube couldn’t verify the app’s identity.")
                default: player.onError("YouTube couldn’t play this video here.")
                }
            default:
                break
            }
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            // Keep the script bridge on our own document. Leave iframe navigation to YouTube.
            if action.targetFrame?.isMainFrame == false { return .allow }
            guard let url = action.request.url else { return .cancel }
            if action.targetFrame != nil, !acceptedDocument, action.navigationType == .other {
                acceptedDocument = true
                return .allow
            }
            if url.scheme == "https", action.navigationType == .linkActivated || action.targetFrame == nil {
                UIApplication.shared.open(url, options: [:], completionHandler: nil)
            }
            return .cancel
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            reportLoadFailure(error)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            reportLoadFailure(error)
        }

        private func reportLoadFailure(_ error: Error) {
            guard (error as? URLError)?.code != .cancelled else { return }
            player?.onError("The video player couldn’t load. Check your connection and try again.")
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            player?.onError("The video player stopped. Retry to reload it.")
        }
    }
}
